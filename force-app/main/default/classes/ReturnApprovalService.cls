/**
 * @description         : SS2-4. Approval rules for returns on the shared ReturnOrder lifecycle:
 *                        - evaluate(): full order total (OrderSummary.GrandTotalAmount) strictly over the
 *                          threshold, or any line with the Fee Required reason, needs approval and is submitted
 *                          to the Return_Approval process (Return Approvers queue). Anything else is set
 *                          straight to Status = Approved, which releases it to the ERP (SS2-3).
 *                        - enforceDecisionReason(): approve and reject both need a reason (approval comment
 *                          or Approval_Decision_Reason__c). Needs a query, so Apex, not a validation rule.
 *                          // S1-STANDARD-EXCEPTION apex.validation-rule-before-guard: reads ProcessInstanceStep.
 *                        - notifyDecisions(): emails the buyer the outcome.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public without sharing class ReturnApprovalService {
    public static final String APPROVAL_PROCESS = 'Return_Approval';
    public static final String PENDING = 'Pending';
    public static final String APPROVED = 'Approved';
    public static final String REJECTED = 'Rejected';

    /**
     * @description Result of evaluating one ReturnOrder.
     */
    public class Evaluation {
        public Id returnOrderId;
        public Boolean requiresApproval = false;
        public String triggerReason;
        public String errorMessage;
    }

    /**
     * @description Decides whether each return needs approval, then submits it or approves it outright.
     * @param returnOrderIds ReturnOrders registered by RMA_Return
     * @return evaluations keyed by ReturnOrder Id
     */
    public static Map<Id, Evaluation> evaluate(Set<Id> returnOrderIds) {
        Decimal threshold = threshold();
        String feeReason = feeRequiredReason();
        Map<Id, Evaluation> results = new Map<Id, Evaluation>();
        List<ReturnOrder> updates = new List<ReturnOrder>();
        List<Id> toSubmit = new List<Id>();

        for (ReturnOrder record : [
                SELECT Id, Status, OrderSummaryId, OrderSummary.GrandTotalAmount, Approval_Status__c,
                        (SELECT ReasonForReturn FROM ReturnOrderLineItems)
                FROM ReturnOrder
                WHERE Id IN :returnOrderIds
        ]) {
            Evaluation evaluation = new Evaluation();
            evaluation.returnOrderId = record.Id;
            results.put(record.Id, evaluation);
            if (record.Approval_Status__c != null || record.Status == 'Canceled') {
                // Already evaluated or canceled (e.g. a repeated submit): leave it alone.
                evaluation.requiresApproval = record.Approval_Status__c != null;
                continue;
            }

            // "Full order total, including all components" = OrderSummary.GrandTotalAmount
            // (products, delivery, fees and tax). OPEN with Pinewick: confirm this is the agreed basis.
            Decimal orderTotal = record.OrderSummary == null || record.OrderSummary.GrandTotalAmount == null
                    ? 0 : record.OrderSummary.GrandTotalAmount;
            List<String> reasons = new List<String>();
            if (orderTotal > threshold) {
                reasons.add('Order total ' + orderTotal.setScale(2).format() + ' is over ' + threshold.setScale(2).format());
            }
            for (ReturnOrderLineItem line : record.ReturnOrderLineItems) {
                if (String.isNotBlank(feeReason) && line.ReasonForReturn == feeReason) {
                    reasons.add('Fee Required reason');
                    break;
                }
            }

            ReturnOrder change = new ReturnOrder(Id = record.Id, Order_Total_For_Approval__c = orderTotal);
            if (reasons.isEmpty()) {
                change.Requires_Approval__c = false;
                change.Status = APPROVED;
            } else {
                evaluation.requiresApproval = true;
                evaluation.triggerReason = String.join(reasons, '; ');
                change.Requires_Approval__c = true;
                change.Approval_Status__c = PENDING;
                change.Approval_Trigger_Reason__c = evaluation.triggerReason.left(255);
                toSubmit.add(record.Id);
            }
            updates.add(change);
        }
        update updates;

        if (!toSubmit.isEmpty()) {
            List<Approval.ProcessSubmitRequest> requests = new List<Approval.ProcessSubmitRequest>();
            for (Id recordId : toSubmit) {
                Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
                request.setObjectId(recordId);
                request.setProcessDefinitionNameOrId(APPROVAL_PROCESS);
                request.setComments('Submitted automatically: ' + results.get(recordId).triggerReason);
                requests.add(request);
            }
            List<Approval.ProcessResult> submitted = Approval.process(requests, false);
            for (Integer i = 0; i < submitted.size(); i++) {
                if (!submitted[i].isSuccess()) {
                    results.get(toSubmit[i]).errorMessage = 'Could not submit for approval: '
                            + submitted[i].getErrors()[0].getMessage();
                }
            }
        }
        return results;
    }

    /**
     * @description Before update: an approve or reject decision must carry a reason. Copies the approver's
     *              comment into Approval_Decision_Reason__c so the buyer can see it.
     * @param records Trigger.new
     * @param oldMap Trigger.oldMap
     */
    public static void enforceDecisionReason(List<ReturnOrder> records, Map<Id, ReturnOrder> oldMap) {
        Map<Id, ReturnOrder> decided = new Map<Id, ReturnOrder>();
        for (ReturnOrder record : records) {
            ReturnOrder old = oldMap.get(record.Id);
            Boolean isDecision = (record.Approval_Status__c == APPROVED || record.Approval_Status__c == REJECTED)
                    && old.Approval_Status__c != record.Approval_Status__c;
            if (!isDecision) {
                continue;
            }
            Boolean reasonTypedOnRecord = String.isNotBlank(record.Approval_Decision_Reason__c)
                    && record.Approval_Decision_Reason__c != old.Approval_Decision_Reason__c;
            if (!reasonTypedOnRecord) {
                decided.put(record.Id, record);
            }
        }
        if (decided.isEmpty()) {
            return;
        }

        // The approve/reject step is written before the approval's field updates run, so its comment is here.
        Map<Id, String> commentByTarget = new Map<Id, String>();
        for (ProcessInstance instance : [
                SELECT TargetObjectId,
                        (SELECT Comments FROM Steps WHERE StepStatus IN ('Approved', 'Rejected') ORDER BY CreatedDate DESC, Id DESC LIMIT 1)
                FROM ProcessInstance
                WHERE TargetObjectId IN :decided.keySet()
                ORDER BY CreatedDate DESC
        ]) {
            if (!commentByTarget.containsKey(instance.TargetObjectId) && !instance.Steps.isEmpty()) {
                commentByTarget.put(instance.TargetObjectId, instance.Steps[0].Comments);
            }
        }
        for (ReturnOrder record : decided.values()) {
            String comment = commentByTarget.get(record.Id);
            if (String.isBlank(comment)) {
                record.addError('Enter a reason in the comments to approve or reject this return.');
            } else {
                record.Approval_Decision_Reason__c = comment;
            }
        }
    }

    /**
     * @description After update: email the buyer when the approver decides.
     * @param records Trigger.new
     * @param oldMap Trigger.oldMap
     */
    public static void notifyDecisions(List<ReturnOrder> records, Map<Id, ReturnOrder> oldMap) {
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        for (ReturnOrder record : records) {
            ReturnOrder old = oldMap.get(record.Id);
            Boolean decided = (record.Approval_Status__c == APPROVED || record.Approval_Status__c == REJECTED)
                    && old.Approval_Status__c != record.Approval_Status__c;
            if (!decided || record.ContactId == null) {
                continue;
            }
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTargetObjectId(record.ContactId);
            email.setWhatId(record.Id);
            email.setSaveAsActivity(true);
            if (record.Approval_Status__c == APPROVED) {
                email.setSubject('Your return ' + record.ReturnOrderNumber + ' is approved');
                email.setPlainTextBody('Your return ' + record.ReturnOrderNumber + ' has been approved.\n'
                        + 'Reason: ' + record.Approval_Decision_Reason__c + '\n\n'
                        + 'We are requesting your RMA number now and will email it with your return instructions today.');
            } else {
                email.setSubject('Your return ' + record.ReturnOrderNumber + ' was not approved');
                email.setPlainTextBody('Your return ' + record.ReturnOrderNumber + ' was not approved.\n'
                        + 'Reason: ' + record.Approval_Decision_Reason__c + '\n\n'
                        + 'Please contact your branch if you have questions.');
            }
            emails.add(email);
        }
        if (emails.isEmpty()) {
            return;
        }
        try {
            Messaging.sendEmail(emails, false);
        } catch (Exception e) {
            // e.g. deliverability off. The buyer still sees the outcome on the storefront.
            System.debug(LoggingLevel.WARN, 'Return decision email failed: ' + e.getMessage());
        }
    }

    private static Decimal threshold() {
        Decimal configured = RmaSettings.get().Approval_Threshold__c;
        return configured == null ? 2000 : configured;
    }

    private static String feeRequiredReason() {
        String configured = RmaSettings.get().Fee_Required_Reason__c;
        return String.isBlank(configured) ? 'Fee Required' : configured;
    }
}
