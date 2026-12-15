/**
 * @description         : SS2-5. Flow action for RMA_Return, called after the returnLineSelector screen.
 *                        Re-validates the buyer's selection on the server and turns it into the parallel
 *                        collections the rest of the flow uses (Check RMA Submission, createReturnOrder input,
 *                        Stamp Return Line Details).
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnSelectionValidateAction {
    /**
     * @description Flow input.
     */
    public class ReturnSelectionValidateActionRequest {
        @InvocableVariable(Label='Order Summary Id (String)' Description='OrderSummary being returned against' Required=true)
        public String orderSummaryId;
        @InvocableVariable(Label='Selection JSON (String)' Description='Output of the returnLineSelector screen component' Required=true)
        public String selectionJson;
    }

    /**
     * @description Flow output. Collections are parallel, one entry per selected shipped line.
     */
    public class ReturnSelectionValidateActionResponse {
        @InvocableVariable(Label='Is Valid (Boolean)' Description='False when any line failed server-side checks')
        public Boolean isValid = false;
        @InvocableVariable(Label='Error Message (String)' Description='Why the selection was rejected, to show the buyer')
        public String errorMessage;
        @InvocableVariable(Label='Order Item Summary Ids (Text Collection)' Description='For Check RMA Submission and createReturnOrder')
        public List<String> orderItemSummaryIds = new List<String>();
        @InvocableVariable(Label='Fulfillment Order Line Item Ids (Text Collection)' Description='For Stamp Return Line Details')
        public List<String> fulfillmentOrderLineItemIds = new List<String>();
        @InvocableVariable(Label='Quantities (Number Collection)' Description='Quantity per line')
        public List<Decimal> quantities = new List<Decimal>();
        @InvocableVariable(Label='Reasons (Text Collection)' Description='ReasonForReturn API value per line (Wrong Item, Damaged, FEE_REQUIRED)')
        public List<String> reasons = new List<String>();
        @InvocableVariable(Label='Conditions (Text Collection)' Description='Declared condition per line (blank when not asked)')
        public List<String> conditions = new List<String>();
    }

    /**
     * @description Validates each request. Bulkified.
     * @param requests one per flow interview
     * @return one response per request, in order
     */
    @InvocableMethod(Label='Validate Return Selection' Description='Re-checks eligibility, quantity, reason and condition for the buyer\'s selected lines and returns parallel collections for the RMA flow.' Category='Pinewick Returns')
    public static List<ReturnSelectionValidateActionResponse> execute(List<ReturnSelectionValidateActionRequest> requests) {
        List<ReturnSelectionValidateActionResponse> responses = new List<ReturnSelectionValidateActionResponse>();
        for (ReturnSelectionValidateActionRequest request : requests) {
            responses.add(validateOne(request));
        }
        return responses;
    }

    private static ReturnSelectionValidateActionResponse validateOne(ReturnSelectionValidateActionRequest request) {
        ReturnSelectionValidateActionResponse response = new ReturnSelectionValidateActionResponse();
        List<ReturnEligibilityService.Selection> selections;
        try {
            // e.g. [{"fulfillmentOrderLineItemId":"0a4...","quantity":8,"reasonCode":"WRONG_ITEM_SHIPPED","condition":null}]
            selections = (List<ReturnEligibilityService.Selection>) JSON.deserialize(
                    request.selectionJson, List<ReturnEligibilityService.Selection>.class);
        } catch (Exception e) {
            response.errorMessage = 'We couldn\'t read your selection. Please try again.';
            return response;
        }
        if (selections == null || selections.isEmpty()) {
            response.errorMessage = 'Select at least one item to return.';
            return response;
        }

        Map<Id, String> errors = ReturnEligibilityService.validate(request.orderSummaryId, selections, Date.today());
        if (!errors.isEmpty()) {
            response.errorMessage = String.join(new List<String>(new Set<String>(errors.values())), ' ');
            return response;
        }

        Map<Id, Id> orderLineByShipment = new Map<Id, Id>();
        for (FulfillmentOrderLineItem line : [
                SELECT Id, OrderItemSummaryId FROM FulfillmentOrderLineItem
                WHERE Id IN :selectionsById(selections).keySet()
        ]) {
            orderLineByShipment.put(line.Id, line.OrderItemSummaryId);
        }
        for (ReturnEligibilityService.Selection selection : selections) {
            response.fulfillmentOrderLineItemIds.add(selection.fulfillmentOrderLineItemId);
            response.orderItemSummaryIds.add(orderLineByShipment.get(selection.fulfillmentOrderLineItemId));
            response.quantities.add(selection.quantity);
            response.reasons.add(ReturnEligibilityRules.REASON_TO_PICKLIST.get(selection.reasonCode));
            response.conditions.add(selection.condition == null ? '' : selection.condition);
        }
        response.isValid = true;
        return response;
    }

    private static Map<Id, ReturnEligibilityService.Selection> selectionsById(List<ReturnEligibilityService.Selection> selections) {
        Map<Id, ReturnEligibilityService.Selection> byId = new Map<Id, ReturnEligibilityService.Selection>();
        for (ReturnEligibilityService.Selection selection : selections) {
            byId.put(selection.fulfillmentOrderLineItemId, selection);
        }
        return byId;
    }
}
