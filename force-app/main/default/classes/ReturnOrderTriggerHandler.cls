/**
 * @description         : SS2-3. A ReturnOrder registered by RMA_Return (RMA status Requested) is sent to the
 *                        ERP only once it reaches the approved Status (Pinewick_RMA_Setting__mdt, coordinate
 *                        with SS2-4). Before save it moves to Pending; after save one Queueable is enqueued.
 *                        ReturnOrders created any other way (Return_Item, Create_CO) are left alone.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnOrderTriggerHandler {
    @TestVisible
    private static Boolean bypassEnqueue = false;

    /**
     * @description Before insert/update: Requested + approved becomes Pending.
     * @param records Trigger.new
     */
    public static void markPending(List<ReturnOrder> records) {
        String approvedStatus = RmaSettings.submitOnStatus();
        for (ReturnOrder record : records) {
            if (record.RMA_Submission_Status__c == RmaConstants.STATUS_REQUESTED
                    && record.Status == approvedStatus
                    && String.isNotBlank(record.Submission_Key__c)) {
                record.RMA_Submission_Status__c = RmaConstants.STATUS_PENDING;
            }
        }
    }

    /**
     * @description After insert/update: enqueue ERP submission for records that just became Pending.
     * @param records Trigger.new
     * @param oldMap Trigger.oldMap (null on insert)
     */
    public static void enqueueSubmissions(List<ReturnOrder> records, Map<Id, ReturnOrder> oldMap) {
        List<Id> toSubmit = new List<Id>();
        for (ReturnOrder record : records) {
            ReturnOrder old = oldMap == null ? null : oldMap.get(record.Id);
            Boolean becamePending = record.RMA_Submission_Status__c == RmaConstants.STATUS_PENDING
                    && (old == null || old.RMA_Submission_Status__c != RmaConstants.STATUS_PENDING);
            if (becamePending) {
                toSubmit.add(record.Id);
            }
        }
        if (toSubmit.isEmpty() || bypassEnqueue) {
            return;
        }
        // One job per transaction; it chains itself for anything over its batch size.
        if (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new RmaSubmissionQueueable(toSubmit));
        }
    }
}
