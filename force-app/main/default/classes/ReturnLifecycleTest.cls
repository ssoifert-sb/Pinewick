/**
 * @description         : SS2-7. Tests the lifecycle rules (forward-only, out-of-order, Credited needs a credit
 *                        memo), Requested / RMA Issued derivation, ERP ingestion by RMA number, the REST
 *                        endpoint, the poller, and one email per actual transition.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class ReturnLifecycleTest {
    private class FakeStatusClient extends ErpReturnStatusClient {
        public List<String> asked;
        public override List<ReturnLifecycle.StatusUpdate> query(List<String> rmaNumbers) {
            asked = rmaNumbers;
            return new List<ReturnLifecycle.StatusUpdate>{ event(rmaNumbers[0], 'RECEIVED', Datetime.now(), null, null) };
        }
    }

    private static ReturnLifecycle.StatusUpdate event(String rma, String code, Datetime at, String memo, Decimal amount) {
        ReturnLifecycle.StatusUpdate statusEvent = new ReturnLifecycle.StatusUpdate();
        statusEvent.rmaNumber = rma;
        statusEvent.statusCode = code;
        statusEvent.eventTime = at;
        statusEvent.creditMemoNumber = memo;
        statusEvent.creditMemoAmount = amount;
        return statusEvent;
    }

    private static ReturnOrder issuedReturn(String rma) {
        Account acct = new Account(Name = 'Brightline');
        insert acct;
        Contact carla = new Contact(LastName = 'Carla', Email = 'carla@example.com', AccountId = acct.Id);
        insert carla;
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, ContactId = carla.Id, Status = 'Draft',
                RMA_Submission_Status__c = RmaConstants.STATUS_SUCCEEDED, ERP_RMA_Number__c = rma);
        insert record;
        return record;
    }

    private static String statusOf(Id recordId) {
        return [SELECT Return_Receipt_Status__c FROM ReturnOrder WHERE Id = :recordId].Return_Receipt_Status__c;
    }

    @IsTest
    static void rulesMoveForwardOnly() {
        Datetime t0 = Datetime.newInstanceGmt(2026, 12, 15, 10, 0, 0);
        System.assertEquals('Received', ReturnLifecycle.decide('RMA Issued', null, event('R', 'RECEIVED', t0, null, null)).newStatus);
        System.assertEquals(false, ReturnLifecycle.decide('Received', null, event('R', 'IN_TRANSIT', t0, null, null)).applied, 'No moving back');
        System.assertEquals(false, ReturnLifecycle.decide('In Transit', t0, event('R', 'RECEIVED', t0.addMinutes(-5), null, null)).applied, 'Older event ignored');
        System.assertEquals(false, ReturnLifecycle.decide('RMA Issued', null, event('R', 'BOGUS', t0, null, null)).applied, 'Unknown codes ignored');
    }

    @IsTest
    static void creditedNeedsCreditMemoNumberAndAmount() {
        Datetime t0 = Datetime.now();
        ReturnLifecycle.Outcome missing = ReturnLifecycle.decide('Received', null, event('R', 'CREDITED', t0, 'CM-1', null));
        System.assertEquals(false, missing.applied, 'Stays Received while nightly credit posting is pending');
        System.assertEquals('Credited', ReturnLifecycle.decide('Received', null, event('R', 'CREDITED', t0, 'CM-1', 10)).newStatus);
    }

    @IsTest
    static void registeredAndIssuedAreDerived() {
        ReturnOrder record = issuedReturn('RMA-1');
        System.assertEquals('RMA Issued', statusOf(record.Id), 'RMA number stored means RMA Issued');

        ReturnOrder requested = new ReturnOrder(AccountId = record.AccountId, Status = 'Draft',
                RMA_Submission_Status__c = RmaConstants.STATUS_REQUESTED);
        insert requested;
        System.assertEquals('Requested', statusOf(requested.Id));
    }

    @IsTest
    static void erpEventsApplyInEventTimeOrderAndStoreCredit() {
        ReturnOrder record = issuedReturn('RMA-2');
        Datetime t0 = Datetime.newInstanceGmt(2026, 12, 15, 10, 0, 0);
        // Delivered out of order: the credit row arrives before the receipt row.
        List<ReturnLifecycleService.ApplyResult> results = ReturnLifecycleService.applyErpUpdates(new List<ReturnLifecycle.StatusUpdate>{
                event('RMA-2', 'CREDITED', t0.addHours(12), 'CM-778', 412.50),
                event('RMA-2', 'RECEIVED', t0, null, null),
                event('RMA-404', 'RECEIVED', t0, null, null)
        });
        System.assertEquals(true, results[0].applied);
        System.assertEquals(true, results[1].applied, 'Applied first because it is older');
        System.assertEquals(false, results[2].applied, 'Unknown RMA');

        ReturnOrder after = [SELECT Return_Receipt_Status__c, Credit_Memo_Number__c, Credit_Memo_Amount__c, Last_ERP_Status_At__c
                FROM ReturnOrder WHERE Id = :record.Id];
        System.assertEquals('Credited', after.Return_Receipt_Status__c);
        System.assertEquals('CM-778', after.Credit_Memo_Number__c);
        System.assertEquals(412.50, after.Credit_Memo_Amount__c);
        System.assertEquals(t0.addHours(12), after.Last_ERP_Status_At__c);
    }

    @IsTest
    static void creditedCannotBeSetWithoutMemo() {
        ReturnOrder record = issuedReturn('RMA-3');
        Database.SaveResult result = Database.update(new ReturnOrder(Id = record.Id, Return_Receipt_Status__c = 'Credited'), false);
        System.assertEquals(false, result.isSuccess(), 'Validation rule blocks Credited without credit memo data');
    }

    @IsTest
    static void oneEmailPerActualTransition() {
        ReturnOrder record = issuedReturn('RMA-4');
        Test.startTest();
        ReturnLifecycleService.applyErpUpdates(new List<ReturnLifecycle.StatusUpdate>{ event('RMA-4', 'IN_TRANSIT', Datetime.now(), null, null) });
        Integer afterTransit = Limits.getEmailInvocations();
        // Same status again: no transition, no email.
        ReturnLifecycleService.applyErpUpdates(new List<ReturnLifecycle.StatusUpdate>{ event('RMA-4', 'SHIPPED', Datetime.now().addMinutes(1), null, null) });
        System.assertEquals(afterTransit, Limits.getEmailInvocations());
        Test.stopTest();
        System.assertEquals(1, afterTransit, 'In Transit email sent once');
        System.assertEquals('In Transit', statusOf(record.Id));
    }

    @IsTest
    static void transitionMessagesCoverBuyerSteps() {
        ReturnOrder record = new ReturnOrder(Return_Receipt_Status__c = 'Credited', Credit_Memo_Number__c = 'CM-1', Credit_Memo_Amount__c = 25);
        System.assert(ReturnLifecycleService.transitionMessage(record).contains('CM-1'));
        record.Return_Receipt_Status__c = 'RMA Issued';
        System.assertEquals(null, ReturnLifecycleService.transitionMessage(record), 'SS2-3 already emails the RMA and instructions');
    }

    @IsTest
    static void restEndpointAppliesEvents() {
        issuedReturn('RMA-5');
        RestContext.request = new RestRequest();
        RestContext.response = new RestResponse();
        RestContext.request.requestBody = Blob.valueOf('[{"rmaNumber":"RMA-5","statusCode":"RECEIVED","eventTime":"2026-12-15T14:05:00Z"}]');
        ReturnStatusRestResource.post();
        System.assertEquals(200, RestContext.response.statusCode);
        System.assert(RestContext.response.responseBody.toString().contains('"applied":true'));

        RestContext.request.requestBody = Blob.valueOf('not json');
        ReturnStatusRestResource.post();
        System.assertEquals(400, RestContext.response.statusCode);
    }

    @IsTest
    static void pollerQueriesOpenReturns() {
        ReturnOrder record = issuedReturn('RMA-6');
        FakeStatusClient fake = new FakeStatusClient();
        ErpReturnStatusClient.instance = fake;
        Test.startTest();
        System.enqueueJob(new ReturnStatusPoller());
        Test.stopTest();
        System.assertEquals(new List<String>{ 'RMA-6' }, fake.asked);
        System.assertEquals('Received', statusOf(record.Id));
    }
}
