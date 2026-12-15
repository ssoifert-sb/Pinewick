/**
 * @description         : SS2-7. Keeps ReturnOrder.Return_Receipt_Status__c current and tells the buyer.
 *                        - deriveOnSave (before trigger): Requested once SS2-3 registers the return; RMA Issued once
 *                          the ERP RMA number is stored.
 *                        - applyErpUpdates: applies ERP status-query / nightly-file events by RMA number using
 *                          ReturnLifecycle rules, and stores the credit memo number and amount.
 *                        - notifyTransitions (after trigger): one email per actual transition to In Transit,
 *                          Received or Credited. The RMA Issued email is SS2-3's RMA + instructions email.
 *                        Runs without sharing: integration and system processes, not buyer actions.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public without sharing class ReturnLifecycleService {
    /**
     * @description Result for one ERP event, returned to the integration.
     */
    public class ApplyResult {
        public String rmaNumber;
        public Boolean applied = false;
        public String status;
        public String note;
    }

    /**
     * @description Before insert/update: sets Requested and RMA Issued from SS2-3's own fields.
     * @param records Trigger.new
     */
    public static void deriveOnSave(List<ReturnOrder> records) {
        for (ReturnOrder record : records) {
            String current = record.Return_Receipt_Status__c;
            if (String.isNotBlank(record.ERP_RMA_Number__c)
                    && ReturnLifecycle.rank(current) < ReturnLifecycle.rank(ReturnLifecycle.RMA_ISSUED)) {
                record.Return_Receipt_Status__c = ReturnLifecycle.RMA_ISSUED;
                // SS2-9: starts the 10-day no-receipt clock.
                if (record.RMA_Issued_At__c == null) {
                    record.RMA_Issued_At__c = Datetime.now();
                }
            } else if (current == null && record.RMA_Submission_Status__c != null) {
                record.Return_Receipt_Status__c = ReturnLifecycle.REQUESTED;
            }
        }
    }

    /**
     * @description Applies ERP status events, oldest first, matching returns by ERP RMA number.
     * @param events events from the status query or nightly file
     * @return one result per event, in the order given
     */
    public static List<ApplyResult> applyErpUpdates(List<ReturnLifecycle.StatusUpdate> events) {
        Set<String> rmaNumbers = new Set<String>();
        for (ReturnLifecycle.StatusUpdate event : events) {
            if (String.isNotBlank(event.rmaNumber)) {
                rmaNumbers.add(event.rmaNumber.trim());
            }
        }
        Map<String, ReturnOrder> byRma = new Map<String, ReturnOrder>();
        for (ReturnOrder record : [
                SELECT Id, ERP_RMA_Number__c, Return_Receipt_Status__c, Last_ERP_Status_At__c,
                        Credit_Memo_Number__c, Credit_Memo_Amount__c
                FROM ReturnOrder
                WHERE ERP_RMA_Number__c IN :rmaNumbers
        ]) {
            byRma.put(record.ERP_RMA_Number__c, record);
        }

        // Apply in event-time order so a late-arriving older event can't overwrite a newer one.
        List<Integer> order = sortedByEventTime(events);
        Map<Integer, ApplyResult> resultsByIndex = new Map<Integer, ApplyResult>();
        Map<Id, ReturnOrder> changes = new Map<Id, ReturnOrder>();
        for (Integer i : order) {
            ReturnLifecycle.StatusUpdate event = events[i];
            ApplyResult result = new ApplyResult();
            result.rmaNumber = event.rmaNumber;
            resultsByIndex.put(i, result);

            ReturnOrder record = event.rmaNumber == null ? null : byRma.get(event.rmaNumber.trim());
            if (record == null) {
                result.note = 'No return found for RMA ' + event.rmaNumber + '.';
                continue;
            }
            ReturnLifecycle.Outcome outcome = ReturnLifecycle.decide(record.Return_Receipt_Status__c,
                    record.Last_ERP_Status_At__c, event);
            result.applied = outcome.applied;
            result.note = outcome.note;
            if (outcome.applied) {
                record.Return_Receipt_Status__c = outcome.newStatus;
                if (outcome.newStatus == ReturnLifecycle.CREDITED) {
                    record.Credit_Memo_Number__c = event.creditMemoNumber.trim();
                    record.Credit_Memo_Amount__c = event.creditMemoAmount;
                }
            }
            if (event.eventTime != null && (record.Last_ERP_Status_At__c == null || event.eventTime > record.Last_ERP_Status_At__c)
                    && outcome.applied) {
                record.Last_ERP_Status_At__c = event.eventTime;
            }
            result.status = record.Return_Receipt_Status__c;
            if (outcome.applied) {
                changes.put(record.Id, new ReturnOrder(
                        Id = record.Id,
                        Return_Receipt_Status__c = record.Return_Receipt_Status__c,
                        Credit_Memo_Number__c = record.Credit_Memo_Number__c,
                        Credit_Memo_Amount__c = record.Credit_Memo_Amount__c,
                        Last_ERP_Status_At__c = record.Last_ERP_Status_At__c));
            }
        }
        if (!changes.isEmpty()) {
            update changes.values();
        }

        List<ApplyResult> results = new List<ApplyResult>();
        for (Integer i = 0; i < events.size(); i++) {
            results.add(resultsByIndex.get(i));
        }
        return results;
    }

    /**
     * @description After update: one buyer email per actual transition to In Transit, Received or Credited.
     * @param records Trigger.new
     * @param oldMap Trigger.oldMap
     */
    public static void notifyTransitions(List<ReturnOrder> records, Map<Id, ReturnOrder> oldMap) {
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        for (ReturnOrder record : records) {
            String status = record.Return_Receipt_Status__c;
            ReturnOrder old = oldMap.get(record.Id);
            if (status == old.Return_Receipt_Status__c || record.ContactId == null) {
                continue;
            }
            String body = transitionMessage(record);
            if (body == null) {
                continue;
            }
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTargetObjectId(record.ContactId);
            email.setWhatId(record.Id);
            email.setSaveAsActivity(true);
            email.setSubject('Return ' + record.ReturnOrderNumber + ': ' + status);
            email.setPlainTextBody(body);
            emails.add(email);
        }
        if (emails.isEmpty()) {
            return;
        }
        try {
            Messaging.sendEmail(emails, false);
        } catch (Exception e) {
            // e.g. deliverability off; the storefront timeline still shows the status.
            System.debug(LoggingLevel.WARN, 'Return status email failed: ' + e.getMessage());
        }
    }

    /**
     * @description Email text for a transition, or null when this transition sends no email here.
     * @param record the ReturnOrder after the change
     * @return body or null
     */
    @TestVisible
    private static String transitionMessage(ReturnOrder record) {
        String rma = record.ERP_RMA_Number__c == null ? '' : ' (RMA ' + record.ERP_RMA_Number__c + ')';
        switch on record.Return_Receipt_Status__c {
            when 'In Transit' {
                return 'Your return ' + record.ReturnOrderNumber + rma + ' is on its way to us.';
            }
            when 'Received' {
                return 'We received your return ' + record.ReturnOrderNumber + rma
                        + '. Your credit will be posted once processing is complete.';
            }
            when 'Credited' {
                return 'Your return ' + record.ReturnOrderNumber + rma + ' has been credited. Credit memo '
                        + record.Credit_Memo_Number__c + ' for ' + record.Credit_Memo_Amount__c.setScale(2).format() + '.';
            }
            when else {
                // Requested is shown on screen at submit; RMA Issued is SS2-3's RMA + instructions email.
                return null;
            }
        }
    }

    private static List<Integer> sortedByEventTime(List<ReturnLifecycle.StatusUpdate> events) {
        List<String> keys = new List<String>();
        for (Integer i = 0; i < events.size(); i++) {
            Datetime at = events[i].eventTime;
            // e.g. "20261215T101500|000007": events without a time keep their file order, after timed ones.
            String timeKey = at == null ? '99999999T999999' : at.formatGmt('yyyyMMdd\'T\'HHmmss');
            keys.add(timeKey + '|' + String.valueOf(i).leftPad(6, '0'));
        }
        keys.sort();
        List<Integer> order = new List<Integer>();
        for (String key : keys) {
            order.add(Integer.valueOf(key.substringAfter('|')));
        }
        return order;
    }
}
