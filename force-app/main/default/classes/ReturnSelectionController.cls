/**
 * @description         : SS2-5. Apex for the returnLineSelector LWC on the LWR order-history return path.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnSelectionController {
    /**
     * @description What the selector needs to render.
     */
    public class ReturnOptions {
        @AuraEnabled public List<ReturnEligibilityService.ReturnableLine> lines;
        @AuraEnabled public List<Map<String, String>> reasons = new List<Map<String, String>>();
        @AuraEnabled public String warrantyClaimUrl;
    }

    /**
     * @description Loads the order summary's shipped lines with their eligibility. Not cacheable: quantities
     *              change as returns are submitted.
     * @param orderSummaryId the OrderSummary
     * @return ReturnOptions
     */
    @AuraEnabled
    public static ReturnOptions getReturnOptions(Id orderSummaryId) {
        ReturnOptions options = new ReturnOptions();
        options.lines = ReturnEligibilityService.getLines(orderSummaryId, Date.today());
        for (String code : ReturnEligibilityRules.REASON_LABELS.keySet()) {
            options.reasons.add(new Map<String, String>{
                    'value' => code, 'label' => ReturnEligibilityRules.REASON_LABELS.get(code)
            });
        }
        options.warrantyClaimUrl = RmaSettings.get().Warranty_Claim_URL__c;
        return options;
    }
}
