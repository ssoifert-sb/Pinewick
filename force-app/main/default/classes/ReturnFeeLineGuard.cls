/**
 * @description         : SS2-4. Only users with the Override_Return_Fee custom permission (the returns
 *                        approver) may delete a Fee line on a return. Edits are covered by the
 *                        Fee_Line_Override_Requires_Permission validation rule.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public with sharing class ReturnFeeLineGuard {
    public static final String OVERRIDE_PERMISSION = 'Override_Return_Fee';

    /**
     * @description Before delete: blocks deleting Fee lines without the override permission.
     * @param lines Trigger.old
     */
    public static void blockFeeDeletes(List<ReturnOrderLineItem> lines) {
        if (FeatureManagement.checkPermission(OVERRIDE_PERMISSION)) {
            return;
        }
        for (ReturnOrderLineItem line : lines) {
            if (line.Type == 'Fee') {
                line.addError('Only the returns approver can remove a policy-calculated fee.');
            }
        }
    }
}
