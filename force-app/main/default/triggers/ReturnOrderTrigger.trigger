/**
 * @description         : SS2-3 / SS2-4 / SS2-7. SS2-7: lifecycle status (Requested / RMA Issued) and transition emails.
 *                        SS2-3 / SS2-4. One trigger for ReturnOrder.
 *                        Before update: approval decisions need a reason (SS2-4).
 *                        Before save: approved, Requested RMA submissions become Pending (SS2-3).
 *                        After save: enqueue the ERP submission (SS2-3) and email approval outcomes (SS2-4).
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
trigger ReturnOrderTrigger on ReturnOrder (before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        ReturnApprovalFieldGuard.enforceManagedFields(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
        if (Trigger.isUpdate) {
            ReturnApprovalService.enforceDecisionReason(Trigger.new, Trigger.oldMap);
        }
        ReturnOrderTriggerHandler.markPending(Trigger.new);
        ReturnLifecycleService.deriveOnSave(Trigger.new);
    } else {
        ReturnOrderTriggerHandler.enqueueSubmissions(Trigger.new, Trigger.oldMap);
        if (Trigger.isUpdate) {
            ReturnApprovalService.notifyDecisions(Trigger.new, Trigger.oldMap);
            ReturnLifecycleService.notifyTransitions(Trigger.new, Trigger.oldMap);
        }
    }
}
