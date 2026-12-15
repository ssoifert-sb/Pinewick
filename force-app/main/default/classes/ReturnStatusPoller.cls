/**
 * @description         : SS2-7. Scheduled ERP return-status query, the pull alternative to the nightly file.
 *                        Off until Pinewick_RMA_Setting__mdt.Status_Poll_Enabled__c is set. Never called from the
 *                        buyer's page. Schedule with e.g.
 *                        System.schedule('Return status poll', '0 0 * * * ?', new ReturnStatusPoller());
 *                        OPEN: cadence and retry policy.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public without sharing class ReturnStatusPoller implements Schedulable, Queueable, Database.AllowsCallouts {
    @TestVisible
    private static final Integer BATCH_SIZE = 200;

    /**
     * @description Schedulable entry point: starts the callout job when polling is enabled.
     * @param context the schedule context
     */
    public void execute(SchedulableContext context) {
        if (RmaSettings.get().Status_Poll_Enabled__c == true) {
            System.enqueueJob(new ReturnStatusPoller());
        }
    }

    /**
     * @description Queries the ERP for open returns (RMA issued, not yet credited) and applies the results.
     * @param context the Queueable context
     */
    public void execute(QueueableContext context) {
        List<String> openStatuses = new List<String>{
                ReturnLifecycle.RMA_ISSUED, ReturnLifecycle.IN_TRANSIT, ReturnLifecycle.RECEIVED
        };
        List<String> rmaNumbers = new List<String>();
        for (ReturnOrder record : [
                SELECT ERP_RMA_Number__c
                FROM ReturnOrder
                WHERE ERP_RMA_Number__c != null
                AND Return_Receipt_Status__c IN :openStatuses
                ORDER BY Last_ERP_Status_At__c ASC NULLS FIRST
                LIMIT :BATCH_SIZE
        ]) {
            rmaNumbers.add(record.ERP_RMA_Number__c);
        }
        if (rmaNumbers.isEmpty()) {
            return;
        }
        List<ReturnLifecycle.StatusUpdate> events = ErpReturnStatusClient.getInstance().query(rmaNumbers);
        if (!events.isEmpty()) {
            ReturnLifecycleService.applyErpUpdates(events);
        }
    }
}
