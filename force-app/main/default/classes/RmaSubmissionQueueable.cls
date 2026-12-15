/**
 * @description         : SS2-3. Sends Pending RMA requests to the ERP off the buyer's transaction (the ERP
 *                        can take about 20 seconds), stores the RMA number, gets a carrier label for
 *                        non-Hazmat returns, then notifies the buyer and, for drop-offs, the home branch.
 *                        All callouts run before any DML. Chains itself past BATCH_SIZE records.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
// without sharing: runs as the buyer who submitted, but must read branch Locations and update the
// request as a system process.
public without sharing class RmaSubmissionQueueable implements Queueable, Database.AllowsCallouts {
    // Up to 2 callouts per record (ERP + carrier), well under the 100-callout limit.
    @TestVisible
    private static final Integer BATCH_SIZE = 40;

    private final List<Id> returnOrderIds;

    /**
     * @description Constructor.
     * @param returnOrderIds ReturnOrders to submit
     */
    public RmaSubmissionQueueable(List<Id> returnOrderIds) {
        this.returnOrderIds = returnOrderIds;
    }

    /**
     * @description Processes one batch and chains the rest.
     * @param context the Queueable context
     */
    public void execute(QueueableContext context) {
        List<Id> batch = new List<Id>();
        List<Id> remaining = new List<Id>();
        for (Id recordId : returnOrderIds) {
            if (batch.size() < BATCH_SIZE) {
                batch.add(recordId);
            } else {
                remaining.add(recordId);
            }
        }

        Map<Id, ReturnOrder> records = RmaReturnMethodService.load(new Set<Id>(batch));
        List<ReturnOrder> updates = new List<ReturnOrder>();
        List<ReturnOrder> toNotify = new List<ReturnOrder>();

        // 1. Callouts only. No DML in this loop.
        for (Id recordId : batch) {
            ReturnOrder record = records.get(recordId);
            // Skip anything that moved on since it was enqueued (e.g. canceled, already succeeded).
            if (record == null || record.RMA_Submission_Status__c != RmaConstants.STATUS_PENDING) {
                continue;
            }
            ReturnOrder change = new ReturnOrder(Id = record.Id);
            ErpRmaClient.Response erp = ErpRmaClient.getInstance().submit(ErpRmaClient.buildRequest(record));
            if (!erp.success) {
                change.RMA_Submission_Status__c = RmaConstants.STATUS_FAILED;
                change.RMA_Submission_Error__c = erp.errorMessage;
                updates.add(change);
                continue;
            }
            change.RMA_Submission_Status__c = RmaConstants.STATUS_SUCCEEDED;
            change.ERP_RMA_Number__c = erp.rmaNumber;
            change.RMA_Submission_Error__c = null;
            record.ERP_RMA_Number__c = erp.rmaNumber;

            if (record.Return_Method__c != RmaConstants.METHOD_BRANCH) {
                // Hazmat returns never get a label: the buyer cannot ship them.
                CarrierLabelClient.Response label = CarrierLabelClient.getInstance().requestLabel(erp.rmaNumber, record);
                if (label.success) {
                    change.Carrier_Label_URL__c = label.labelUrl;
                    change.Carrier_Tracking_Number__c = label.trackingNumber;
                    record.Carrier_Label_URL__c = label.labelUrl;
                    record.Carrier_Tracking_Number__c = label.trackingNumber;
                } else {
                    // The RMA still stands; support sends the label once the carrier recovers.
                    change.RMA_Submission_Error__c = 'Label not created: ' + label.errorMessage;
                }
            }
            if (record.RMA_Instructions_Sent__c != true) {
                change.RMA_Instructions_Sent__c = true;
                toNotify.add(record);
            }
            updates.add(change);
        }

        // 2. DML and notifications.
        if (!updates.isEmpty()) {
            update updates;
        }
        if (!toNotify.isEmpty()) {
            RmaNotificationService.notify(toNotify);
        }

        if (!remaining.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new RmaSubmissionQueueable(remaining));
        }
    }
}
