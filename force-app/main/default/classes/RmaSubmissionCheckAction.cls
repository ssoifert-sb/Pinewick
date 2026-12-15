/**
 * @description         : SS2-3. Flow action for RMA_Return, called BEFORE createReturnOrder. Computes the
 *                        submission key and reports whether a live request already exists for it, so a
 *                        repeated submit returns the existing request instead of creating a duplicate.
 *                        A Failed request with the same key is reset to Requested so it is retried in place.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class RmaSubmissionCheckAction {
    /**
     * @description Flow input. Lines are passed as three parallel lists in the same order.
     */
    public class RmaSubmissionCheckActionRequest {
        @InvocableVariable(Label='Order Summary Id (String)' Description='OrderSummary the return is against' Required=true)
        public String orderSummaryId;
        @InvocableVariable(Label='Order Item Summary Ids (Text Collection)' Description='OrderItemSummary Ids being returned' Required=true)
        public List<String> orderItemSummaryIds;
        @InvocableVariable(Label='Quantities (Number Collection)' Description='Quantity per line, same order as the Ids' Required=true)
        public List<Decimal> quantities;
        @InvocableVariable(Label='Reasons (Text Collection)' Description='Return reason per line, same order as the Ids' Required=true)
        public List<String> reasons;
    }

    /**
     * @description Flow output.
     */
    public class RmaSubmissionCheckActionResponse {
        @InvocableVariable(Label='Submission Key (String)' Description='Pass to Register RMA Submission after createReturnOrder')
        public String submissionKey;
        @InvocableVariable(Label='Is Duplicate (Boolean)' Description='True when a request already exists: skip createReturnOrder')
        public Boolean isDuplicate = false;
        @InvocableVariable(Label='Existing Return Order Id (String)' Description='The existing request, when Is Duplicate is true')
        public String existingReturnOrderId;
        @InvocableVariable(Label='Existing Submission Status (String)' Description='RMA_Submission_Status__c of the existing request')
        public String existingStatus;
    }

    /**
     * @description Checks each request for an existing ReturnOrder with the same key. Bulkified.
     * @param requests one per flow interview
     * @return one response per request, in order
     */
    @InvocableMethod(Label='Check RMA Submission' Description='Computes the RMA submission key and finds an existing request with the same key, to block duplicate RMA requests.' Category='Pinewick Returns')
    public static List<RmaSubmissionCheckActionResponse> execute(List<RmaSubmissionCheckActionRequest> requests) {
        List<RmaSubmissionCheckActionResponse> responses = new List<RmaSubmissionCheckActionResponse>();
        Set<String> keys = new Set<String>();
        for (RmaSubmissionCheckActionRequest request : requests) {
            RmaSubmissionCheckActionResponse response = new RmaSubmissionCheckActionResponse();
            response.submissionKey = RmaSubmissionKey.compute(request.orderSummaryId, toLines(request));
            keys.add(response.submissionKey);
            responses.add(response);
        }

        Map<String, ReturnOrder> existingByKey = new Map<String, ReturnOrder>();
        Map<String, Object> queryBinds = new Map<String, Object>{ 'submissionKeys' => keys };
        List<ReturnOrder> existingRecords = (List<ReturnOrder>) Database.queryWithBinds(
                'SELECT Id, Submission_Key__c, RMA_Submission_Status__c '
                + 'FROM ReturnOrder WHERE Submission_Key__c IN :submissionKeys AND Status != \'Canceled\'',
                queryBinds,
                AccessLevel.USER_MODE);
        for (ReturnOrder existing : existingRecords) {
            existingByKey.put(existing.Submission_Key__c, existing);
        }

        List<ReturnOrder> retries = new List<ReturnOrder>();
        for (RmaSubmissionCheckActionResponse response : responses) {
            ReturnOrder existing = existingByKey.get(response.submissionKey);
            if (existing == null) {
                continue;
            }
            response.isDuplicate = true;
            response.existingReturnOrderId = existing.Id;
            response.existingStatus = existing.RMA_Submission_Status__c;
            if (existing.RMA_Submission_Status__c == RmaConstants.STATUS_FAILED) {
                // Retry in place: the trigger moves it to Pending again once it is approved.
                retries.add(new ReturnOrder(Id = existing.Id, RMA_Submission_Status__c = RmaConstants.STATUS_REQUESTED,
                        RMA_Submission_Error__c = null));
                response.existingStatus = RmaConstants.STATUS_REQUESTED;
            }
        }
        if (!retries.isEmpty()) {
            update retries;
        }
        return responses;
    }

    private static List<RmaSubmissionKey.Line> toLines(RmaSubmissionCheckActionRequest request) {
        Integer size = request.orderItemSummaryIds == null ? 0 : request.orderItemSummaryIds.size();
        if (size == 0 || request.quantities == null || request.quantities.size() != size
                || request.reasons == null || request.reasons.size() != size) {
            throw new IllegalArgumentException('Order item summary Ids, quantities and reasons must be non-empty lists of the same length.');
        }
        List<RmaSubmissionKey.Line> lines = new List<RmaSubmissionKey.Line>();
        for (Integer i = 0; i < size; i++) {
            lines.add(new RmaSubmissionKey.Line(request.orderItemSummaryIds[i], request.quantities[i], request.reasons[i]));
        }
        return lines;
    }
}
