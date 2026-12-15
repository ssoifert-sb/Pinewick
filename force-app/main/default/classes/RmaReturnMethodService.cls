/**
 * @description         : SS2-3. Decides how the buyer returns the items. Any Hazmat line (Product2.Hazmat__c)
 *                        means the whole return is Branch Drop-off at the buyer's HOME branch only
 *                        (any-branch drop-off is out of scope this release). Otherwise Carrier Label.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class RmaReturnMethodService {
    /**
     * @description Result of the decision.
     */
    public class Decision {
        public String returnMethod;
        public Id dropoffLocationId;
        public String errorMessage;
    }

    /**
     * @description Loads ReturnOrders with the fields the decision and the ERP payload need.
     * @param returnOrderIds the ReturnOrders
     * @return map by Id
     */
    public static Map<Id, ReturnOrder> load(Set<Id> returnOrderIds) {
        return new Map<Id, ReturnOrder>([
                SELECT Id, ReturnOrderNumber, Status, AccountId, Account.Home_Branch__c, ContactId, Contact.Email,
                        OrderId, Order.OrderNumber, OrderSummaryId, OrderSummary.OrderNumber,
                        Submission_Key__c, RMA_Submission_Status__c, ERP_RMA_Number__c, Return_Method__c,
                        Dropoff_Location__c, Dropoff_Location__r.Name, Dropoff_Location__r.Email,
                        RMA_Instructions_Sent__c, Expected_Dropoff_Date__c,
                        (SELECT Id, Product2Id, Product2.Name, Product2.ProductCode, Product2.Hazmat__c, Product2.Return_Category__c,
                                QuantityReturned, ReasonForReturn, OrderItemId, OrderItem.OrderItemNumber,
                                OrderItemSummaryId, Type
                        FROM ReturnOrderLineItems)
                FROM ReturnOrder
                WHERE Id IN :returnOrderIds
        ]);
    }

    /**
     * @description True when any returned product is flagged Hazmat.
     * @param record a ReturnOrder loaded by load()
     * @return Boolean
     */
    public static Boolean hasHazmat(ReturnOrder record) {
        for (ReturnOrderLineItem line : record.ReturnOrderLineItems) {
            // SS2-5: Return_Category__c CHM (chemicals/aerosols) is Hazmat too.
            if (line.Product2 != null
                    && (line.Product2.Hazmat__c == true || line.Product2.Return_Category__c == 'CHM')) {
                return true;
            }
        }
        return false;
    }

    /**
     * @description Picks Carrier Label or Branch Drop-off and validates the drop-off branch.
     * @param record a ReturnOrder loaded by load()
     * @param selectedLocationId the branch the buyer picked, or null
     * @return Decision
     */
    public static Decision decide(ReturnOrder record, String selectedLocationId) {
        Decision decision = new Decision();
        if (!hasHazmat(record)) {
            decision.returnMethod = RmaConstants.METHOD_CARRIER;
            return decision;
        }
        decision.returnMethod = RmaConstants.METHOD_BRANCH;
        Id homeBranchId = record.Account == null ? null : record.Account.Home_Branch__c;
        Id selectedId = String.isBlank(selectedLocationId) ? null : Id.valueOf(selectedLocationId);

        if (selectedId != null && homeBranchId != null && selectedId != homeBranchId) {
            decision.errorMessage = 'Hazmat items can only be dropped off at your home branch.';
        } else if (selectedId == null && homeBranchId == null) {
            decision.errorMessage = 'Hazmat items need a home-branch drop-off, but no home branch is set for this account.';
        } else {
            decision.dropoffLocationId = selectedId != null ? selectedId : homeBranchId;
        }
        return decision;
    }
}
