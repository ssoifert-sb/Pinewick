/**
 * @description         : SS2-3. Releases approved, Requested RMA submissions to the ERP asynchronously.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
trigger ReturnOrderTrigger on ReturnOrder (before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        ReturnOrderTriggerHandler.markPending(Trigger.new);
    } else {
        ReturnOrderTriggerHandler.enqueueSubmissions(Trigger.new, Trigger.oldMap);
    }
}
