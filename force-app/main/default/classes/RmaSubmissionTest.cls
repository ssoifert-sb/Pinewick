/**
 * @description         : SS2-3. Tests for idempotency, return method, async ERP submission, carrier label,
 *                        branch drop-off notification and the trigger guard.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class RmaSubmissionTest {
    private class FakeErp extends ErpRmaClient {
        public Boolean succeed = true;
        public Integer calls = 0;
        public override ErpRmaClient.Response submit(ErpRmaClient.Request request) {
            calls++;
            ErpRmaClient.Response response = new ErpRmaClient.Response();
            response.success = succeed;
            response.rmaNumber = succeed ? 'RMA-1001' : null;
            response.errorMessage = succeed ? null : 'ERP returned HTTP 503';
            return response;
        }
    }

    private class FakeCarrier extends CarrierLabelClient {
        public Integer calls = 0;
        public override CarrierLabelClient.Response requestLabel(String rmaNumber, ReturnOrder record) {
            calls++;
            CarrierLabelClient.Response response = new CarrierLabelClient.Response();
            response.success = true;
            response.labelUrl = 'https://labels.example.com/' + rmaNumber;
            response.trackingNumber = '1Z999';
            return response;
        }
    }

    private class ErpHttpMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            System.assertEquals('POST', request.getMethod());
            System.assertNotEquals(null, request.getHeader('Idempotency-Key'));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"rmaNumber":"RMA-2002","status":"ACCEPTED"}');
            return response;
        }
    }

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

        Schema.Location home = new Schema.Location(Name = 'Home Branch', LocationType = 'Warehouse', Email = 'branch@example.com');
        Schema.Location other = new Schema.Location(Name = 'Other Branch', LocationType = 'Warehouse');
        Database.insert(new List<Schema.Location>{ home, other }, AccessLevel.SYSTEM_MODE);

        Account withBranch = new Account(Name = 'Brightline', Home_Branch__c = home.Id);
        Account noBranch = new Account(Name = 'No Branch Co');
        Database.insert(new List<Account>{ withBranch, noBranch }, AccessLevel.SYSTEM_MODE);
        Database.insert(new Contact(LastName = 'Carla', Email = 'carla@example.com', AccountId = withBranch.Id), AccessLevel.SYSTEM_MODE);

        Database.insert(new List<Product2>{
                new Product2(Name = 'Widget', ProductCode = 'W-1', IsActive = true, Hazmat__c = false),
                new Product2(Name = 'Aerosol', ProductCode = 'A-1', IsActive = true, Hazmat__c = true)
        }, AccessLevel.SYSTEM_MODE);
    }

    private static ReturnOrder newReturn(String accountName, String productName) {
        Account acct = [SELECT Id FROM Account WHERE Name = :accountName];
        List<Contact> contacts = [SELECT Id FROM Contact WHERE AccountId = :acct.Id];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, Status = 'Draft',
                ContactId = contacts.isEmpty() ? null : contacts[0].Id);
        insert record;
        Product2 product = [SELECT Id FROM Product2 WHERE Name = :productName];
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = product.Id,
                QuantityReturned = 2, ReasonForReturn = 'Damaged', Type = 'Order Product');
        return record;
    }

    private static RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse register(Id returnOrderId, String key, Id dropoffId) {
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest request = new RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest();
        request.returnOrderId = returnOrderId;
        request.submissionKey = key;
        request.dropoffLocationId = dropoffId;
        return RmaSubmissionRegisterAction.execute(new List<RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest>{ request })[0];
    }

    private static RmaSubmissionCheckAction.RmaSubmissionCheckActionResponse check(String summaryId, List<String> lineIds, List<Decimal> qty) {
        RmaSubmissionCheckAction.RmaSubmissionCheckActionRequest request = new RmaSubmissionCheckAction.RmaSubmissionCheckActionRequest();
        request.orderSummaryId = summaryId;
        request.orderItemSummaryIds = lineIds;
        request.quantities = qty;
        request.reasons = new List<String>();
        for (String lineId : lineIds) {
            request.reasons.add('Damaged');
        }
        return RmaSubmissionCheckAction.execute(new List<RmaSubmissionCheckAction.RmaSubmissionCheckActionRequest>{ request })[0];
    }

    @IsTest
    static void keyIsStableAndOrderIndependent() {
        String a = RmaSubmissionKey.compute('OS1', new List<RmaSubmissionKey.Line>{
                new RmaSubmissionKey.Line('L1', 2, 'Damaged'), new RmaSubmissionKey.Line('L2', 1.0, 'Other') });
        String b = RmaSubmissionKey.compute('OS1', new List<RmaSubmissionKey.Line>{
                new RmaSubmissionKey.Line('L2', 1, 'Other'), new RmaSubmissionKey.Line('L1', 2.00, 'Damaged') });
        String c = RmaSubmissionKey.compute('OS1', new List<RmaSubmissionKey.Line>{
                new RmaSubmissionKey.Line('L1', 3, 'Damaged'), new RmaSubmissionKey.Line('L2', 1, 'Other') });
        System.assertEquals(64, a.length());
        System.assertEquals(a, b, 'Line order and number formatting must not change the key');
        System.assertNotEquals(a, c, 'A different quantity is a different request');
    }

    @IsTest
    static void repeatedSubmissionIsDetected() {
        ReturnOrder record = newReturn('Brightline', 'Widget');
        RmaSubmissionCheckAction.RmaSubmissionCheckActionResponse first = check('OS1', new List<String>{ 'L1' }, new List<Decimal>{ 2 });
        System.assertEquals(false, first.isDuplicate);
        register(record.Id, first.submissionKey, null);

        RmaSubmissionCheckAction.RmaSubmissionCheckActionResponse second = check('OS1', new List<String>{ 'L1' }, new List<Decimal>{ 2 });
        System.assertEquals(true, second.isDuplicate);
        System.assertEquals(record.Id, second.existingReturnOrderId);
        System.assertEquals(RmaConstants.STATUS_REQUESTED, second.existingStatus);
    }

    @IsTest
    static void failedRequestIsRetriedInPlace() {
        ReturnOrder record = newReturn('Brightline', 'Widget');
        String key = check('OS1', new List<String>{ 'L1' }, new List<Decimal>{ 2 }).submissionKey;
        register(record.Id, key, null);
        update new ReturnOrder(Id = record.Id, RMA_Submission_Status__c = RmaConstants.STATUS_FAILED);

        RmaSubmissionCheckAction.RmaSubmissionCheckActionResponse retry = check('OS1', new List<String>{ 'L1' }, new List<Decimal>{ 2 });
        System.assertEquals(true, retry.isDuplicate);
        System.assertEquals(RmaConstants.STATUS_REQUESTED,
                [SELECT RMA_Submission_Status__c FROM ReturnOrder WHERE Id = :record.Id].RMA_Submission_Status__c);
    }

    @IsTest
    static void raceLoserIsCanceledAndWinnerReturned() {
        ReturnOrder winner = newReturn('Brightline', 'Widget');
        ReturnOrder loser = newReturn('Brightline', 'Widget');
        register(winner.Id, 'SAME-KEY', null);
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse response = register(loser.Id, 'SAME-KEY', null);
        System.assertEquals(true, response.wasDuplicate);
        System.assertEquals(winner.Id, response.returnOrderId);
        System.assertEquals('Canceled', [SELECT Status FROM ReturnOrder WHERE Id = :loser.Id].Status);
    }

    @IsTest
    static void hazmatUsesHomeBranchOnly() {
        Schema.Location home = [SELECT Id FROM Location WHERE Name = 'Home Branch'];
        Schema.Location other = [SELECT Id FROM Location WHERE Name = 'Other Branch'];

        ReturnOrder defaulted = newReturn('Brightline', 'Aerosol');
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse ok = register(defaulted.Id, 'K1', null);
        System.assertEquals(RmaConstants.METHOD_BRANCH, ok.returnMethod);
        System.assertEquals(home.Id, [SELECT Dropoff_Location__c FROM ReturnOrder WHERE Id = :defaulted.Id].Dropoff_Location__c);

        ReturnOrder wrongBranch = newReturn('Brightline', 'Aerosol');
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse rejected = register(wrongBranch.Id, 'K2', other.Id);
        System.assertNotEquals(null, rejected.errorMessage, 'Any-branch drop-off is not offered');

        ReturnOrder noBranch = newReturn('No Branch Co', 'Aerosol');
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse missing = register(noBranch.Id, 'K3', null);
        System.assertNotEquals(null, missing.errorMessage);
        System.assertEquals(RmaConstants.STATUS_FAILED,
                [SELECT RMA_Submission_Status__c FROM ReturnOrder WHERE Id = :noBranch.Id].RMA_Submission_Status__c);
    }

    @IsTest
    static void approvedCarrierReturnGetsRmaAndLabel() {
        FakeErp erp = new FakeErp();
        FakeCarrier carrier = new FakeCarrier();
        ErpRmaClient.instance = erp;
        CarrierLabelClient.instance = carrier;
        ReturnOrder record = newReturn('Brightline', 'Widget');
        register(record.Id, 'K-CARRIER', null);

        Test.startTest();
        update new ReturnOrder(Id = record.Id, Status = 'Approved');
        System.assertEquals(RmaConstants.STATUS_PENDING,
                [SELECT RMA_Submission_Status__c FROM ReturnOrder WHERE Id = :record.Id].RMA_Submission_Status__c,
                'Buyer sees a pending request while the ERP call runs');
        Test.stopTest();

        ReturnOrder result = [SELECT RMA_Submission_Status__c, ERP_RMA_Number__c, Carrier_Label_URL__c, RMA_Instructions_Sent__c
                FROM ReturnOrder WHERE Id = :record.Id];
        System.assertEquals(RmaConstants.STATUS_SUCCEEDED, result.RMA_Submission_Status__c);
        System.assertEquals('RMA-1001', result.ERP_RMA_Number__c);
        System.assertEquals('https://labels.example.com/RMA-1001', result.Carrier_Label_URL__c);
        System.assertEquals(true, result.RMA_Instructions_Sent__c);
        System.assertEquals(1, erp.calls);
        System.assertEquals(1, carrier.calls);
    }

    @IsTest
    static void approvedHazmatReturnNotifiesBranchWithoutLabel() {
        ErpRmaClient.instance = new FakeErp();
        FakeCarrier carrier = new FakeCarrier();
        CarrierLabelClient.instance = carrier;
        ReturnOrder record = newReturn('Brightline', 'Aerosol');
        register(record.Id, 'K-HAZ', null);

        Test.startTest();
        update new ReturnOrder(Id = record.Id, Status = 'Approved');
        Test.stopTest();

        ReturnOrder result = [SELECT RMA_Submission_Status__c, Carrier_Label_URL__c FROM ReturnOrder WHERE Id = :record.Id];
        System.assertEquals(RmaConstants.STATUS_SUCCEEDED, result.RMA_Submission_Status__c);
        System.assertEquals(null, result.Carrier_Label_URL__c, 'Hazmat items are never shipped by the buyer');
        System.assertEquals(0, carrier.calls);
        List<Case> cases = [SELECT Subject, Description FROM Case];
        System.assertEquals(1, cases.size(), 'One branch queue entry');
        System.assert(cases[0].Description.contains('Aerosol x 2'), cases[0].Description);
    }

    @IsTest
    static void erpFailureMarksFailed() {
        FakeErp erp = new FakeErp();
        erp.succeed = false;
        ErpRmaClient.instance = erp;
        ReturnOrder record = newReturn('Brightline', 'Widget');
        register(record.Id, 'K-FAIL', null);

        Test.startTest();
        update new ReturnOrder(Id = record.Id, Status = 'Approved');
        Test.stopTest();

        ReturnOrder result = [SELECT RMA_Submission_Status__c, RMA_Submission_Error__c FROM ReturnOrder WHERE Id = :record.Id];
        System.assertEquals(RmaConstants.STATUS_FAILED, result.RMA_Submission_Status__c);
        System.assert(result.RMA_Submission_Error__c.contains('503'));
    }

    @IsTest
    static void unregisteredReturnsAreIgnored() {
        ReturnOrder record = newReturn('Brightline', 'Widget');
        Test.startTest();
        update new ReturnOrder(Id = record.Id, Status = 'Approved');
        Test.stopTest();
        System.assertEquals(null, [SELECT RMA_Submission_Status__c FROM ReturnOrder WHERE Id = :record.Id].RMA_Submission_Status__c,
                'Return_Item and staff-created returns are not sent to the ERP by this story');
    }

    @IsTest
    static void httpClientParsesRmaNumber() {
        Test.setMock(HttpCalloutMock.class, new ErpHttpMock());
        ErpRmaClient.Request request = new ErpRmaClient.Request();
        request.submissionKey = 'K';
        request.orderNumber = '00000100';
        Test.startTest();
        ErpRmaClient.Response response = new ErpRmaClient().submit(request);
        Test.stopTest();
        System.assertEquals(true, response.success);
        System.assertEquals('RMA-2002', response.rmaNumber);
    }

    @IsTest
    static void businessDaysSkipWeekends() {
        // 2026-12-18 is a Friday; 1 business day later is Monday 2026-12-21.
        System.assertEquals(Date.newInstance(2026, 12, 21), RmaNotificationService.addBusinessDays(Date.newInstance(2026, 12, 18), 1));
    }
}
