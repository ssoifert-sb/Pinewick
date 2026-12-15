/**
 * @description         : SS2-5. Flow action for RMA_Return, called right after createReturnOrder. Records which
 *                        shipped line (FulfillmentOrderLineItem) and declared condition each new return line
 *                        belongs to, so later returns against the same shipment are capped correctly.
 *                        Lines are matched by order line and quantity, in the order they were selected.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnLineDetailsStampAction {
    /**
     * @description Flow input: the outputs of Validate Return Selection plus the new ReturnOrder.
     */
    public class ReturnLineDetailsStampActionRequest {
        @InvocableVariable(Label='Return Order Id (String)' Description='ReturnOrder created by createReturnOrder' Required=true)
        public String returnOrderId;
        @InvocableVariable(Label='Order Item Summary Ids (Text Collection)' Description='From Validate Return Selection' Required=true)
        public List<String> orderItemSummaryIds;
        @InvocableVariable(Label='Fulfillment Order Line Item Ids (Text Collection)' Description='From Validate Return Selection' Required=true)
        public List<String> fulfillmentOrderLineItemIds;
        @InvocableVariable(Label='Quantities (Number Collection)' Description='From Validate Return Selection' Required=true)
        public List<Decimal> quantities;
        @InvocableVariable(Label='Conditions (Text Collection)' Description='From Validate Return Selection')
        public List<String> conditions;
    }

    /**
     * @description Stamps the return lines. Bulkified: one query and one update for all requests.
     * @param requests one per flow interview
     */
    @InvocableMethod(Label='Stamp Return Line Details' Description='Links each new return line to the shipped line it came from and records the declared condition.' Category='Pinewick Returns')
    public static void execute(List<ReturnLineDetailsStampActionRequest> requests) {
        Set<Id> returnOrderIds = new Set<Id>();
        for (ReturnLineDetailsStampActionRequest request : requests) {
            returnOrderIds.add(request.returnOrderId);
        }
        Map<Id, List<ReturnOrderLineItem>> linesByReturn = new Map<Id, List<ReturnOrderLineItem>>();
        for (ReturnOrderLineItem line : [
                SELECT Id, ReturnOrderId, OrderItemSummaryId, QuantityReturned
                FROM ReturnOrderLineItem
                WHERE ReturnOrderId IN :returnOrderIds AND Type = 'Order Product' AND Fulfillment_Order_Line_Item__c = null
                ORDER BY CreatedDate, Id
        ]) {
            if (!linesByReturn.containsKey(line.ReturnOrderId)) {
                linesByReturn.put(line.ReturnOrderId, new List<ReturnOrderLineItem>());
            }
            linesByReturn.get(line.ReturnOrderId).add(line);
        }

        List<ReturnOrderLineItem> updates = new List<ReturnOrderLineItem>();
        for (ReturnLineDetailsStampActionRequest request : requests) {
            List<ReturnOrderLineItem> unmatched = linesByReturn.containsKey(request.returnOrderId)
                    ? linesByReturn.get(request.returnOrderId) : new List<ReturnOrderLineItem>();
            for (Integer i = 0; i < request.fulfillmentOrderLineItemIds.size(); i++) {
                Integer match = findLine(unmatched, request.orderItemSummaryIds[i], request.quantities[i]);
                if (match == null) {
                    continue;
                }
                ReturnOrderLineItem line = unmatched.remove(match);
                String condition = request.conditions == null || request.conditions.size() <= i ? null : request.conditions[i];
                updates.add(new ReturnOrderLineItem(
                        Id = line.Id,
                        Fulfillment_Order_Line_Item__c = request.fulfillmentOrderLineItemIds[i],
                        Return_Condition__c = String.isBlank(condition) ? null : condition
                ));
            }
        }
        if (!updates.isEmpty()) {
            update updates;
        }
    }

    private static Integer findLine(List<ReturnOrderLineItem> lines, String orderItemSummaryId, Decimal quantity) {
        Integer fallback;
        for (Integer i = 0; i < lines.size(); i++) {
            if (lines[i].OrderItemSummaryId != orderItemSummaryId) {
                continue;
            }
            if (quantity != null && lines[i].QuantityReturned == quantity) {
                return i;
            }
            if (fallback == null) {
                fallback = i;
            }
        }
        return fallback;
    }
}
