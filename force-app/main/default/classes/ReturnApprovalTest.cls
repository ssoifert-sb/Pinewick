/**
 * @description         : SS2-4. Tests threshold and Fee Required routing, approve/reject with a required
 *                        reason, the hand-off to SS2-3, and the branch-staff guards.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class ReturnApprovalTest {
    private static void assignPermissionSet(String permissionSetName) {
        List<SObject> matches = Database.query(
                'SELECT Id FROM PermissionSet WHERE Name = \'' + String.escapeSingleQuotes(permissionSetName) + '\'',
                AccessLevel.SYSTEM_MODE);
        System.assertEquals(1, matches.size(), 'Expected permission set: ' + permissionSetName);
        Database.insert(new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(),
                PermissionSetId = (Id) matches[0].get('Id')), AccessLevel.SYSTEM_MODE);
    }

    @TestSetup
    static void setup() {
        assignPermissionSet('Pinewick_Returns_Buyer');
        Account acct = new Account(Name = 'Brightline');
        Database.insert(acct, AccessLevel.SYSTEM_MODE);
        Database.insert(new Contact(LastName = 'Carla', Email = 'carla@example.com', AccountId = acct.Id), AccessLevel.SYSTEM_MODE);
        Database.insert(new Product2(Name = 'Fittings', ProductCode = 'F-1', IsActive = true), AccessLevel.SYSTEM_MODE);
    }

    private static ReturnOrder newRegisteredReturn(String reason) {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        Contact buyer = [SELECT Id FROM Contact LIMIT 1];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, ContactId = buyer.Id, Status = 'Draft',
                Submission_Key__c = 'KEY-' + reason + '-' + Crypto.getRandomInteger(),
                RMA_Submission_Status__c = RmaConstants.STATUS_REQUESTED, Return_Method__c = RmaConstants.METHOD_CARRIER);
        insert record;
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = [SELECT Id FROM Product2 LIMIT 1].Id,
                QuantityReturned = 8, ReasonForReturn = reason, Type = 'Order Product');
        return record;
    }

    private static void useThreshold(Decimal threshold) {
        RmaSettings.testOverride = new Pinewick_RMA_Setting__mdt(Approval_Threshold__c = threshold,
                Fee_Required_Reason__c = 'Fee Required', Submit_On_Status__c = 'Approved');
    }

    private static ReturnOrder reload(Id recordId) {
        return [SELECT Status, Requires_Approval__c, Approval_Status__c, Approval_Decision_Reason__c,
                Approval_Trigger_Reason__c, RMA_Submission_Status__c FROM ReturnOrder WHERE Id = :recordId];
    }

    private static Approval.ProcessResult decide(Id recordId, String action, String comment) {
        ProcessInstanceWorkitem item = [SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :recordId LIMIT 1];
        Approval.ProcessWorkitemRequest request = new Approval.ProcessWorkitemRequest();
        request.setWorkitemId(item.Id);
        request.setAction(action);
        request.setComments(comment);
        return Approval.process(request, false);
    }

    @IsTest
    static void atOrBelowThresholdIsApprovedAndReleasedToErp() {
        useThreshold(0); // order total 0 is not strictly greater than 0
        ReturnOrderTriggerHandler.bypassEnqueue = true;
        ReturnOrder record = newRegisteredReturn('Not Satisfied');

        List<ReturnApprovalEvaluateAction.ReturnApprovalEvaluateActionResponse> responses =
                ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id });

        System.assertEquals(false, responses[0].requiresApproval);
        ReturnOrder result = reload(record.Id);
        System.assertEquals('Approved', result.Status);
        System.assertEquals(null, result.Approval_Status__c);
        System.assertEquals(RmaConstants.STATUS_PENDING, result.RMA_Submission_Status__c, 'SS2-3 picks it up');
    }

    @IsTest
    static void overThresholdIsRoutedToApprover() {
        useThreshold(-1); // order total 0 is strictly greater than -1
        ReturnOrder record = newRegisteredReturn('Not Satisfied');

        ReturnApprovalEvaluateAction.ReturnApprovalEvaluateActionResponse response =
                ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id })[0];

        System.assertEquals(true, response.requiresApproval);
        System.assertEquals(null, response.errorMessage);
        ReturnOrder result = reload(record.Id);
        System.assertEquals('Pending', result.Approval_Status__c, 'Buyer sees approval pending');
        System.assertEquals(RmaConstants.STATUS_REQUESTED, result.RMA_Submission_Status__c, 'No ERP call before approval');
        System.assertEquals(1, [SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :record.Id]);
    }

    @IsTest
    static void feeRequiredIsRoutedRegardlessOfTotal() {
        useThreshold(1000000);
        ReturnOrder record = newRegisteredReturn('Fee Required');
        ReturnApprovalEvaluateAction.ReturnApprovalEvaluateActionResponse response =
                ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id })[0];
        System.assertEquals(true, response.requiresApproval);
        System.assert(reload(record.Id).Approval_Trigger_Reason__c.contains('Fee Required'));
    }

    @IsTest
    static void approveWithReasonReleasesToErp() {
        useThreshold(-1);
        ReturnOrderTriggerHandler.bypassEnqueue = true;
        ReturnOrder record = newRegisteredReturn('Not Satisfied');
        ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id });

        assignPermissionSet('Pinewick_Returns_Approver');
        Approval.ProcessResult result = decide(record.Id, 'Approve', 'Long-standing customer, stock is resaleable.');

        System.assert(result.isSuccess(), String.valueOf(result.getErrors()));
        ReturnOrder approved = reload(record.Id);
        System.assertEquals('Approved', approved.Approval_Status__c);
        System.assertEquals('Approved', approved.Status);
        System.assertEquals('Long-standing customer, stock is resaleable.', approved.Approval_Decision_Reason__c);
        System.assertEquals(RmaConstants.STATUS_PENDING, approved.RMA_Submission_Status__c);
    }

    @IsTest
    static void decisionWithoutReasonIsBlocked() {
        useThreshold(-1);
        ReturnOrder record = newRegisteredReturn('Not Satisfied');
        ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id });

        Boolean blocked = false;
        assignPermissionSet('Pinewick_Returns_Approver');
        try {
            Approval.ProcessResult result = decide(record.Id, 'Approve', null);
            blocked = !result.isSuccess();
        } catch (Exception e) {
            blocked = e.getMessage().contains('reason');
        }
        System.assert(blocked, 'Approving without a reason must fail');
        System.assertEquals('Pending', reload(record.Id).Approval_Status__c);
    }

    @IsTest
    static void rejectWithReasonCancelsReturn() {
        useThreshold(-1);
        ReturnOrder record = newRegisteredReturn('Not Satisfied');
        ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id });

        assignPermissionSet('Pinewick_Returns_Approver');
        Approval.ProcessResult result = decide(record.Id, 'Reject', 'Items were special order.');

        System.assert(result.isSuccess(), String.valueOf(result.getErrors()));
        ReturnOrder rejected = reload(record.Id);
        System.assertEquals('Rejected', rejected.Approval_Status__c);
        System.assertEquals('Canceled', rejected.Status);
        System.assertEquals('Items were special order.', rejected.Approval_Decision_Reason__c);
        System.assertEquals(RmaConstants.STATUS_REQUESTED, rejected.RMA_Submission_Status__c, 'Never sent to the ERP');
    }

    @IsTest
    static void staffWithoutPermissionCannotDecideOrSkipApproval() {
        useThreshold(1000000);
        ReturnOrder record = newRegisteredReturn('Fee Required');
        ReturnApprovalEvaluateAction.execute(new List<Id>{ record.Id });

        Database.SaveResult clearEligibility = Database.update(new ReturnOrder(Id = record.Id,
                Requires_Approval__c = false), false);
        System.assertEquals(false, clearEligibility.isSuccess(), 'Buyer cannot clear the evaluator-owned approval flag');

        Database.SaveResult decideDirectly = Database.update(new ReturnOrder(Id = record.Id,
                Approval_Status__c = 'Approved'), false);
        System.assertEquals(false, decideDirectly.isSuccess(), 'Needs the Approve Returns permission');

        Database.SaveResult skipApproval = Database.update(new ReturnOrder(Id = record.Id, Status = 'Approved'), false);
        System.assertEquals(false, skipApproval.isSuccess(), 'Cannot set Approved while approval is pending');
    }

    @IsTest
    static void feeLineNeedsOverridePermission() {
        ReturnOrder record = newRegisteredReturn('Not Satisfied');
        ReturnOrderLineItem fee = new ReturnOrderLineItem(ReturnOrderId = record.Id, QuantityReturned = 1,
                Type = 'Fee', UnitPrice = 165, TotalLineAmount = 165);
        insert fee;

        Database.SaveResult blocked = Database.update(new ReturnOrderLineItem(Id = fee.Id, UnitPrice = 0, TotalLineAmount = 0), false);
        System.assertEquals(false, blocked.isSuccess(), 'Branch staff cannot override the fee');

        assignPermissionSet('Pinewick_Returns_Approver');
        Database.SaveResult allowed = Database.update(new ReturnOrderLineItem(Id = fee.Id, UnitPrice = 0, TotalLineAmount = 0), false);
        System.assert(allowed.isSuccess(), String.valueOf(allowed.getErrors()));
    }

    @IsTest
    static void feeLineDeleteNeedsOverridePermission() {
        ReturnOrder record = newRegisteredReturn('Not Satisfied');
        ReturnOrderLineItem fee = new ReturnOrderLineItem(ReturnOrderId = record.Id, QuantityReturned = 1,
                Type = 'Fee', UnitPrice = 165, TotalLineAmount = 165);
        insert fee;

        Database.DeleteResult blocked = Database.delete(fee.Id, false);
        System.assertEquals(false, blocked.isSuccess(), 'Branch staff cannot remove the fee');

        assignPermissionSet('Pinewick_Returns_Approver');
        Database.DeleteResult allowed = Database.delete(fee.Id, false);
        System.assert(allowed.isSuccess(), String.valueOf(allowed.getErrors()));
    }
}
