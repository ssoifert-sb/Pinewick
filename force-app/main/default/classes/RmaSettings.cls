/**
 * @description         : SS2-3. Reads Pinewick_RMA_Setting__mdt (Default record) with safe fallbacks,
 *                        so values still open with the client (endpoints, queue, timing) stay out of code.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class RmaSettings {
    @TestVisible
    private static Pinewick_RMA_Setting__mdt testOverride;
    private static Pinewick_RMA_Setting__mdt cached;

    /**
     * @description Returns the Default settings record, or an in-memory record of fallbacks.
     * @return Pinewick_RMA_Setting__mdt
     */
    public static Pinewick_RMA_Setting__mdt get() {
        if (testOverride != null) {
            return testOverride;
        }
        if (cached == null) {
            cached = Pinewick_RMA_Setting__mdt.getInstance('Default');
            if (cached == null) {
                cached = new Pinewick_RMA_Setting__mdt(
                        ERP_Named_Credential__c = 'Pinewick_ERP',
                        ERP_RMA_Path__c = '/rma',
                        Carrier_Named_Credential__c = 'Pinewick_Carrier',
                        Carrier_Label_Path__c = '/labels/return',
                        Branch_Queue__c = 'Branch_Dropoff_Returns',
                        Submit_On_Status__c = 'Approved',
                        Dropoff_Window_Business_Days__c = 10,
                        Callout_Timeout_Ms__c = 30000,
                        Approval_Threshold__c = 2000,
                        Fee_Required_Reason__c = 'FEE_REQUIRED',
                        Standard_Window_Days__c = 30,
                        Blanket_Window_Days__c = 90,
                        Warranty_Claim_URL__c = '/warranty-claim',
                        Serial_Prefill_Enabled__c = false,
                        Warranty_Queue__c = 'Warranty_Claims',
                        Warranty_Case_Type__c = 'Warranty Claim',
                        Status_Poll_Enabled__c = false,
                        ERP_Status_Path__c = '/rma/status'
                );
            }
        }
        return cached;
    }

    /**
     * @description ReturnOrder.Status value that releases a request to the ERP. See SS2-4.
     * @return String
     */
    public static String submitOnStatus() {
        return String.isBlank(get().Submit_On_Status__c) ? 'Approved' : get().Submit_On_Status__c;
    }

    /**
     * @description HTTP timeout in milliseconds (Apex maximum is 120000).
     * @return Integer
     */
    public static Integer timeoutMs() {
        Decimal configured = get().Callout_Timeout_Ms__c;
        return configured == null ? 30000 : Math.min(configured.intValue(), 120000);
    }

    /**
     * @description Business days the buyer has to drop Hazmat items at the branch.
     * @return Integer
     */
    public static Integer dropoffWindowDays() {
        Decimal configured = get().Dropoff_Window_Business_Days__c;
        return configured == null ? 10 : configured.intValue();
    }
}
