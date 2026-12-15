/**
 * @description         : SS2-4. Flow action for RMA_Return, called right after Register RMA Submission.
 *                        Submits returns that need approval to the returns approver, and approves the rest
 *                        straight away so SS2-3 can request the RMA.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnApprovalEvaluateAction {
    /**
     * @description Flow output.
     */
    public class ReturnApprovalEvaluateActionResponse {
        @InvocableVariable(Label='Requires Approval (Boolean)' Description='True when the return was sent to the returns approver')
        public Boolean requiresApproval = false;
        @InvocableVariable(Label='Approval Reason (String)' Description='Why approval is needed, to show the buyer')
        public String approvalReason;
        @InvocableVariable(Label='Error Message (String)' Description='Set when the approval submission failed')
        public String errorMessage;
    }

    /**
     * @description Evaluates each ReturnOrder. Bulkified.
     * @param returnOrderIds ReturnOrders from Register RMA Submission (skip any with an error message)
     * @return one response per Id, in order
     */
    @InvocableMethod(Label='Evaluate Return Approval' Description='Routes returns over the approval threshold or with a Fee Required reason to the returns approver, and approves the rest.' Category='Pinewick Returns')
    public static List<ReturnApprovalEvaluateActionResponse> execute(List<Id> returnOrderIds) {
        Map<Id, ReturnApprovalService.Evaluation> evaluations;
        ReturnApprovalFieldGuard.beginEvaluationWrite();
        try {
            evaluations = ReturnApprovalService.evaluate(new Set<Id>(returnOrderIds));
        } finally {
            ReturnApprovalFieldGuard.endEvaluationWrite();
        }
        List<ReturnApprovalEvaluateActionResponse> responses = new List<ReturnApprovalEvaluateActionResponse>();
        for (Id returnOrderId : returnOrderIds) {
            ReturnApprovalService.Evaluation evaluation = evaluations.get(returnOrderId);
            ReturnApprovalEvaluateActionResponse response = new ReturnApprovalEvaluateActionResponse();
            if (evaluation != null) {
                response.requiresApproval = evaluation.requiresApproval;
                response.approvalReason = evaluation.triggerReason;
                response.errorMessage = evaluation.errorMessage;
            }
            responses.add(response);
        }
        return responses;
    }
}
