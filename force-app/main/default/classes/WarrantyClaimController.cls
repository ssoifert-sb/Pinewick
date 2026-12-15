/**
 * @description         : SS2-6. Apex for the warrantyClaimForm and warrantyClaimList LWCs on the LWR store.
 *                        The buyer's Contact and Account always come from the running user, never the client.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class WarrantyClaimController {
    /**
     * @description One shipped product the buyer can claim against.
     */
    public class ClaimableLine {
        @AuraEnabled public Id fulfillmentOrderLineItemId;
        @AuraEnabled public Id productId;
        @AuraEnabled public String productName;
        @AuraEnabled public String sku;
        @AuraEnabled public List<String> serialOptions;
    }

    /**
     * @description Order context for the form.
     */
    public class ClaimContext {
        @AuraEnabled public Date purchaseDate;
        @AuraEnabled public String orderNumber;
        @AuraEnabled public List<ClaimableLine> lines = new List<ClaimableLine>();
    }

    /**
     * @description Loads the order's shipped products and any proven shipment serials. With sharing, so a
     *              buyer only sees their own account's orders.
     * @param orderSummaryId the OrderSummary (optional: blank means a claim without order context)
     * @return ClaimContext
     */
    @AuraEnabled
    public static ClaimContext getClaimContext(Id orderSummaryId) {
        ClaimContext context = new ClaimContext();
        if (orderSummaryId == null) {
            return context;
        }
        List<OrderSummary> summaries = [SELECT OrderNumber, OrderedDate FROM OrderSummary WHERE Id = :orderSummaryId];
        if (summaries.isEmpty()) {
            throw new AuraHandledException('Order not found.');
        }
        context.orderNumber = summaries[0].OrderNumber;
        context.purchaseDate = summaries[0].OrderedDate == null ? null : summaries[0].OrderedDate.date();

        Boolean prefillEnabled = RmaSettings.get().Serial_Prefill_Enabled__c;
        for (FulfillmentOrderLineItem line : [
                SELECT Id, Product2Id, Product2.Name, Product2.ProductCode, Product2.Serial_Prefill_Proven__c,
                        Shipped_Serial_Numbers__c
                FROM FulfillmentOrderLineItem
                WHERE OrderItemSummary.OrderSummaryId = :orderSummaryId AND Type = 'Order Product'
                AND Ship_Date__c != null
                ORDER BY Product2.Name
        ]) {
            ClaimableLine claimable = new ClaimableLine();
            claimable.fulfillmentOrderLineItemId = line.Id;
            claimable.productId = line.Product2Id;
            claimable.productName = line.Product2 == null ? null : line.Product2.Name;
            claimable.sku = line.Product2 == null ? null : line.Product2.ProductCode;
            claimable.serialOptions = WarrantyClaimService.offeredSerials(prefillEnabled,
                    line.Product2 == null ? false : line.Product2.Serial_Prefill_Proven__c, line.Shipped_Serial_Numbers__c);
            context.lines.add(claimable);
        }
        return context;
    }

    /**
     * @description Creates the warranty claim Case for the running buyer.
     * @param input the claim
     * @return the Case Id and number, for the confirmation and file upload
     */
    @AuraEnabled
    public static WarrantyClaimService.ClaimResult submitClaim(WarrantyClaimService.ClaimInput input) {
        User buyer = currentBuyer();
        try {
            return WarrantyClaimService.submit(input, buyer.ContactId, buyer.Contact.AccountId);
        } catch (WarrantyClaimService.ClaimException e) {
            throw new AuraHandledException(e.getMessage());
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
    }

    /**
     * @description The running buyer's warranty claims for tracking.
     * @return claims, newest first
     */
    @AuraEnabled
    public static List<WarrantyClaimService.ClaimSummary> getMyClaims() {
        User buyer = currentBuyer();
        return buyer.ContactId == null ? new List<WarrantyClaimService.ClaimSummary>() : WarrantyClaimService.claimsFor(buyer.ContactId);
    }

    private static User currentBuyer() {
        return [SELECT Id, ContactId, Contact.AccountId FROM User WHERE Id = :UserInfo.getUserId()];
    }
}
