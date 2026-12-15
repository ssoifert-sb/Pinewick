/**
 * @description         : SS2-4. Branch staff cannot delete a policy-calculated fee line (a validation rule
 *                        cannot stop deletes, so this is Apex).
 *                        // S1-STANDARD-EXCEPTION apex.validation-rule-before-guard: validation rules do not run on delete.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
trigger ReturnOrderLineItemTrigger on ReturnOrderLineItem (before delete) {
    ReturnFeeLineGuard.blockFeeDeletes(Trigger.old);
}
