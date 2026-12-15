/**
 * @description         : SS2-8. Apex for the warrantyManufacturerSubmission LWC on the warranty Case record page.
 *                        Staff only (Pinewick_Warranty_Specialist permission set).
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class WarrantySubmissionController {
    /**
     * @description Current submission state.
     * @param caseId the warranty Case
     * @return state
     */
    @AuraEnabled
    public static WarrantySubmissionService.SubmissionState getState(Id caseId) {
        try {
            return WarrantySubmissionService.state(caseId);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    /**
     * @description Sends (CSV Email) or marks sent (Staff Managed).
     * @param caseId the warranty Case
     * @return state
     */
    @AuraEnabled
    public static WarrantySubmissionService.SubmissionState send(Id caseId) {
        try {
            return WarrantySubmissionService.send(caseId);
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    /**
     * @description Records Repair, Replace or Deny with notes.
     * @param caseId the warranty Case
     * @param decision the decision
     * @param notes the decision notes
     * @return state
     */
    @AuraEnabled
    public static WarrantySubmissionService.SubmissionState recordDecision(Id caseId, String decision, String notes) {
        try {
            return WarrantySubmissionService.recordDecision(caseId, decision, notes);
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}
