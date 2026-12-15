/**
 * @description Protects evaluator-owned approval state while keeping the evaluator's writes in user mode.
 */
public with sharing class ReturnApprovalFieldGuard {
    @TestVisible
    private static Boolean evaluationWriteInProgress = false;

    /**
     * @description Marks the trusted invocable evaluation call while it performs its user-mode update.
     */
    public static void beginEvaluationWrite() {
        evaluationWriteInProgress = true;
    }

    /**
     * @description Clears the evaluation write marker after the invocable call completes.
     */
    public static void endEvaluationWrite() {
        evaluationWriteInProgress = false;
    }

    /**
     * @description Prevents direct user changes to approval eligibility or release status.
     * @param records Trigger.new
     * @param oldMap Trigger.oldMap, or null on insert
     */
    public static void enforceManagedFields(List<ReturnOrder> records, Map<Id, ReturnOrder> oldMap) {
        if (evaluationWriteInProgress || FeatureManagement.checkPermission('Approve_Returns')) {
            return;
        }
        for (ReturnOrder record : records) {
            Boolean eligibilityChanged = oldMap == null
                    ? record.Requires_Approval__c == true
                    : record.Requires_Approval__c != oldMap.get(record.Id).Requires_Approval__c;
            Boolean isRmaSubmission = String.isNotBlank(record.Submission_Key__c)
                    || record.RMA_Submission_Status__c != null;
            Boolean directApproval = isRmaSubmission && record.Status == 'Approved'
                    && (oldMap == null || oldMap.get(record.Id).Status != 'Approved');
            Boolean decisionStatusChanged = oldMap == null
                    ? record.Approval_Status__c != null
                    : record.Approval_Status__c != oldMap.get(record.Id).Approval_Status__c;
            if (eligibilityChanged || directApproval || decisionStatusChanged) {
                record.addError(System.Label.ReturnApprovalManagedStateError);
            }
        }
    }
}
