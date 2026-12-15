/**
 * @description         : SS2-3. Flow action for RMA_Return, called right AFTER createReturnOrder. Stamps the
 *                        submission key, sets the buyer-visible status to Requested and records the return
 *                        method and drop-off branch. If two submits raced past the check, the unique key
 *                        rejects the second: that ReturnOrder is canceled and the first one is returned.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class RmaSubmissionRegisterAction {
    /**
     * @description Flow input.
     */
    public class RmaSubmissionRegisterActionRequest {
        @InvocableVariable(Label='Return Order Id (String)' Description='ReturnOrder created by createReturnOrder' Required=true)
        public String returnOrderId;
        @InvocableVariable(Label='Submission Key (String)' Description='From Check RMA Submission' Required=true)
        public String submissionKey;
        @InvocableVariable(Label='Drop-off Location Id (String)' Description='Buyer-selected home branch. Defaults to Account.Home_Branch__c for Hazmat returns.')
        public String dropoffLocationId;
        @InvocableVariable(Label='Expected Drop-off Date (Date)' Description='SS2-9: buyer-selected Hazmat drop-off date, today or within the drop-off window')
        public Date expectedDropoffDate;
    }

    /**
     * @description Flow output.
     */
    public class RmaSubmissionRegisterActionResponse {
        @InvocableVariable(Label='Return Order Id (String)' Description='The request the buyer should see (the existing one if this was a duplicate)')
        public String returnOrderId;
        @InvocableVariable(Label='Was Duplicate (Boolean)' Description='True when a concurrent submit already registered this key')
        public Boolean wasDuplicate = false;
        @InvocableVariable(Label='Return Method (String)' Description='Carrier Label or Branch Drop-off')
        public String returnMethod;
        @InvocableVariable(Label='Error Message (String)' Description='Set when the request cannot be registered, e.g. a Hazmat return with no home branch')
        public String errorMessage;
    }

    /**
     * @description Registers each new ReturnOrder as a Requested RMA submission. Bulkified.
     * @param requests one per flow interview
     * @return one response per request, in order
     */
    @InvocableMethod(Label='Register RMA Submission' Description='Stamps the submission key on a new ReturnOrder, sets RMA status Requested and picks carrier label or branch drop-off.' Category='Pinewick Returns')
    public static List<RmaSubmissionRegisterActionResponse> execute(List<RmaSubmissionRegisterActionRequest> requests) {
        Set<Id> returnOrderIds = new Set<Id>();
        for (RmaSubmissionRegisterActionRequest request : requests) {
            returnOrderIds.add(request.returnOrderId);
        }
        Map<Id, ReturnOrder> returnOrders = RmaReturnMethodService.load(returnOrderIds);

        List<RmaSubmissionRegisterActionResponse> responses = new List<RmaSubmissionRegisterActionResponse>();
        List<ReturnOrder> updates = new List<ReturnOrder>();
        List<RmaSubmissionRegisterActionRequest> updateRequests = new List<RmaSubmissionRegisterActionRequest>();
        for (RmaSubmissionRegisterActionRequest request : requests) {
            RmaSubmissionRegisterActionResponse response = new RmaSubmissionRegisterActionResponse();
            response.returnOrderId = request.returnOrderId;
            responses.add(response);

            ReturnOrder record = returnOrders.get(request.returnOrderId);
            RmaReturnMethodService.Decision decision = RmaReturnMethodService.decide(record, request.dropoffLocationId);
            Date expectedDropoff = null;
            if (decision.errorMessage == null && decision.returnMethod == RmaConstants.METHOD_BRANCH
                    && request.expectedDropoffDate != null) {
                Date latest = Date.today().addDays(RmaSettings.dropoffWindowDays() * 2);
                if (request.expectedDropoffDate < Date.today() || request.expectedDropoffDate > latest) {
                    decision.errorMessage = 'Choose a drop-off date between today and ' + latest.format() + '.';
                } else {
                    expectedDropoff = request.expectedDropoffDate;
                }
            }
            response.returnMethod = decision.returnMethod;
            response.errorMessage = decision.errorMessage;

            ReturnOrder change = new ReturnOrder(
                    Id = record.Id,
                    Submission_Key__c = request.submissionKey,
                    Return_Method__c = decision.returnMethod,
                    Dropoff_Location__c = decision.dropoffLocationId,
                    Expected_Dropoff_Date__c = expectedDropoff,
                    RMA_Submission_Status__c = decision.errorMessage == null ? RmaConstants.STATUS_REQUESTED : RmaConstants.STATUS_FAILED,
                    RMA_Submission_Error__c = decision.errorMessage
            );
            updates.add(change);
            updateRequests.add(request);
        }

        // allOrNone=false so one duplicate key does not roll back the rest of the batch.
        List<Database.SaveResult> results = Database.update(updates, false);
        Map<String, RmaSubmissionRegisterActionResponse> duplicatesByKey = new Map<String, RmaSubmissionRegisterActionResponse>();
        List<ReturnOrder> toCancel = new List<ReturnOrder>();
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                continue;
            }
            Boolean isDuplicateKey = false;
            for (Database.Error error : results[i].getErrors()) {
                if (error.getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                    isDuplicateKey = true;
                }
            }
            if (!isDuplicateKey) {
                throw new DmlException('Could not register RMA submission: ' + results[i].getErrors()[0].getMessage());
            }
            duplicatesByKey.put(updateRequests[i].submissionKey, responses[i]);
            toCancel.add(new ReturnOrder(Id = updates[i].Id, Status = 'Canceled',
                    Description = 'Canceled automatically: duplicate RMA submission.'));
        }

        if (!duplicatesByKey.isEmpty()) {
            for (ReturnOrder winner : [
                    SELECT Id, Submission_Key__c, Return_Method__c
                    FROM ReturnOrder
                    WHERE Submission_Key__c IN :duplicatesByKey.keySet()
            ]) {
                RmaSubmissionRegisterActionResponse response = duplicatesByKey.get(winner.Submission_Key__c);
                response.returnOrderId = winner.Id;
                response.wasDuplicate = true;
                response.returnMethod = winner.Return_Method__c;
                response.errorMessage = null;
            }
            update toCancel;
        }
        return responses;
    }
}
