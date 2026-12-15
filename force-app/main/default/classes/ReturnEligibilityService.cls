/**
 * @description         : SS2-5. Loads the shipped lines of an order summary at fulfillment-line level, applies
 *                        ReturnEligibilityRules, and re-validates buyer selections on the server.
 *                        Runs with sharing: buyers only see order summaries shared to their account.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnEligibilityService {
    /**
     * @description One shipped line as the storefront shows it.
     */
    public class ReturnableLine {
        @AuraEnabled public Id fulfillmentOrderLineItemId;
        @AuraEnabled public Id orderItemSummaryId;
        @AuraEnabled public String productName;
        @AuraEnabled public String sku;
        @AuraEnabled public Date shipDate;
        @AuraEnabled public Decimal shippedQuantity;
        @AuraEnabled public Boolean isHazmat = false;
        @AuraEnabled public ReturnEligibilityRules.Verdict verdict;
    }

    /**
     * @description A buyer's selection for one shipped line.
     */
    public class Selection {
        public Id fulfillmentOrderLineItemId;
        public Decimal quantity;
        public String reasonCode;
        public String condition;
    }

    /**
     * @description Loads and evaluates every product line shipped on the order summary.
     * @param orderSummaryId the OrderSummary
     * @param today the evaluation date
     * @return lines, eligible and not
     */
    public static List<ReturnableLine> getLines(Id orderSummaryId, Date today) {
        List<OrderSummary> summaries = [SELECT Id, Blanket_Release__c FROM OrderSummary WHERE Id = :orderSummaryId];
        if (summaries.isEmpty()) {
            throw new AuraHandledException('Order not found.');
        }
        Boolean isBlanket = summaries[0].Blanket_Release__c == true;

        List<FulfillmentOrderLineItem> fulfillmentLines = [
                SELECT Id, OrderItemSummaryId, Quantity, Ship_Date__c,
                        Product2.Name, Product2.ProductCode, Product2.Return_Category__c, Product2.Hazmat__c,
                        OrderItemSummary.QuantityAvailableToReturn
                FROM FulfillmentOrderLineItem
                WHERE OrderItemSummary.OrderSummaryId = :orderSummaryId
                AND Type = 'Order Product'
                AND FulfillmentOrder.Status != 'Cancelled'
                ORDER BY Ship_Date__c DESC NULLS LAST, FulfillmentOrderLineItemNumber
        ];

        // Open (not canceled) return quantities already recorded against each shipped line.
        Map<Id, Decimal> openByLine = new Map<Id, Decimal>();
        for (AggregateResult row : [
                SELECT Fulfillment_Order_Line_Item__c lineId, SUM(QuantityReturned) qty
                FROM ReturnOrderLineItem
                WHERE Fulfillment_Order_Line_Item__c IN :fulfillmentLines
                AND ReturnOrder.Status != 'Canceled'
                GROUP BY Fulfillment_Order_Line_Item__c
        ]) {
            openByLine.put((Id) row.get('lineId'), (Decimal) row.get('qty'));
        }

        Integer standardDays = windowDays(RmaSettings.get().Standard_Window_Days__c, 30);
        Integer blanketDays = windowDays(RmaSettings.get().Blanket_Window_Days__c, 90);

        // QuantityAvailableToReturn is per order line; share it across that line's shipments.
        Map<Id, Decimal> availableByOrderLine = new Map<Id, Decimal>();
        List<ReturnableLine> results = new List<ReturnableLine>();
        for (FulfillmentOrderLineItem line : fulfillmentLines) {
            if (!availableByOrderLine.containsKey(line.OrderItemSummaryId)) {
                availableByOrderLine.put(line.OrderItemSummaryId, line.OrderItemSummary.QuantityAvailableToReturn);
            }
            ReturnEligibilityRules.LineFacts facts = new ReturnEligibilityRules.LineFacts();
            facts.shipDate = line.Ship_Date__c;
            facts.isBlanketRelease = isBlanket;
            facts.returnCategory = line.Product2 == null ? null : line.Product2.Return_Category__c;
            facts.shippedQuantity = line.Quantity;
            facts.openReturnQuantity = openByLine.containsKey(line.Id) ? openByLine.get(line.Id) : 0;
            facts.orderLineAvailableToReturn = availableByOrderLine.get(line.OrderItemSummaryId);

            ReturnableLine result = new ReturnableLine();
            result.fulfillmentOrderLineItemId = line.Id;
            result.orderItemSummaryId = line.OrderItemSummaryId;
            result.productName = line.Product2 == null ? null : line.Product2.Name;
            result.sku = line.Product2 == null ? null : line.Product2.ProductCode;
            result.shipDate = line.Ship_Date__c;
            result.shippedQuantity = line.Quantity;
            result.isHazmat = line.Product2 != null
                    && (line.Product2.Hazmat__c == true || line.Product2.Return_Category__c == ReturnEligibilityRules.CATEGORY_CHM);
            result.verdict = ReturnEligibilityRules.evaluate(facts, today, standardDays, blanketDays);
            results.add(result);

            Decimal shared = availableByOrderLine.get(line.OrderItemSummaryId);
            if (shared != null && result.verdict.eligible) {
                availableByOrderLine.put(line.OrderItemSummaryId, shared - result.verdict.maxQuantity);
            }
        }
        return results;
    }

    /**
     * @description Re-checks the buyer's selections against fresh data. Errors are keyed by line.
     * @param orderSummaryId the OrderSummary
     * @param selections the buyer's selections
     * @param today the evaluation date
     * @return error message per FulfillmentOrderLineItem Id (empty when all valid)
     */
    public static Map<Id, String> validate(Id orderSummaryId, List<Selection> selections, Date today) {
        Map<Id, ReturnableLine> linesById = new Map<Id, ReturnableLine>();
        for (ReturnableLine line : getLines(orderSummaryId, today)) {
            linesById.put(line.fulfillmentOrderLineItemId, line);
        }
        Map<Id, String> errors = new Map<Id, String>();
        Set<Id> seen = new Set<Id>();
        for (Selection selection : selections) {
            ReturnableLine line = linesById.get(selection.fulfillmentOrderLineItemId);
            if (line == null) {
                errors.put(selection.fulfillmentOrderLineItemId, 'This item isn\'t on the order.');
                continue;
            }
            if (!seen.add(selection.fulfillmentOrderLineItemId)) {
                errors.put(selection.fulfillmentOrderLineItemId, 'This item was selected twice.');
                continue;
            }
            String error = ReturnEligibilityRules.checkSelection(line.verdict, selection.quantity,
                    selection.reasonCode, selection.condition);
            if (error != null) {
                errors.put(selection.fulfillmentOrderLineItemId, error);
            }
        }
        return errors;
    }

    private static Integer windowDays(Decimal configured, Integer fallback) {
        return configured == null ? fallback : configured.intValue();
    }
}
