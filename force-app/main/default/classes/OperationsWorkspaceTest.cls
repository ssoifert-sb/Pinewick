/**
 * @description         : SS2-9. Tests the 10-day no-receipt flag and its clock, branch and age formulas, the
 *                        buyer-selected drop-off date, and the typed, linked branch drop-off queue Case.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class OperationsWorkspaceTest {
    @TestSetup
    static void setup() {
        Location home = new Location(Name = 'Branch 3', LocationType = 'Warehouse', Email = 'branch3@example.com');
        insert home;
        Account acct = new Account(Name = 'Brightline', Home_Branch__c = home.Id);
        insert acct;
        insert new Contact(LastName = 'Carla', Email = 'carla@example.com', AccountId = acct.Id);
        insert new Product2(Name = 'Aerosol', IsActive = true, Return_Category__c = 'CHM');
    }

    private static ReturnOrder issued(Datetime issuedAt) {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, Status = 'Draft',
                RMA_Submission_Status__c = RmaConstants.STATUS_SUCCEEDED, ERP_RMA_Number__c = 'RMA-' + Crypto.getRandomInteger(),
                RMA_Issued_At__c = issuedAt);
        insert record;
        return record;
    }

    private static ReturnOrder reload(Id recordId) {
        return [SELECT RMA_Issued_At__c, No_Receipt_Over_10_Days__c, Branch_Name__c, Age_Days__c, Return_Receipt_Status__c,
                Expected_Dropoff_Date__c FROM ReturnOrder WHERE Id = :recordId];
    }

    @IsTest
    static void rmaIssueStartsTheClock() {
        ReturnOrder record = issued(null);
        ReturnOrder after = reload(record.Id);
        System.assertEquals('RMA Issued', after.Return_Receipt_Status__c);
        System.assertNotEquals(null, after.RMA_Issued_At__c);
        System.assertEquals(false, after.No_Receipt_Over_10_Days__c);
        System.assertEquals('Branch 3', after.Branch_Name__c, 'Falls back to the account home branch');
        System.assertEquals(0, after.Age_Days__c);
    }

    @IsTest
    static void overdueOnlyWhileNotReceived() {
        ReturnOrder late = issued(Datetime.now().addDays(-11));
        ReturnOrder recent = issued(Datetime.now().addDays(-5));
        System.assertEquals(true, reload(late.Id).No_Receipt_Over_10_Days__c);
        System.assertEquals(false, reload(recent.Id).No_Receipt_Over_10_Days__c);

        ReturnLifecycle.StatusUpdate received = new ReturnLifecycle.StatusUpdate();
        received.rmaNumber = [SELECT ERP_RMA_Number__c FROM ReturnOrder WHERE Id = :late.Id].ERP_RMA_Number__c;
        received.statusCode = 'RECEIVED';
        received.eventTime = Datetime.now();
        ReturnLifecycleService.applyErpUpdates(new List<ReturnLifecycle.StatusUpdate>{ received });
        System.assertEquals(false, reload(late.Id).No_Receipt_Over_10_Days__c, 'Received clears the flag');
    }

    @IsTest
    static void buyerSelectedDropoffDateIsKeptWhenValid() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, Status = 'Draft');
        insert record;
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = [SELECT Id FROM Product2 LIMIT 1].Id,
                QuantityReturned = 3, ReasonForReturn = 'Wrong Item', Type = 'Order Product');

        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest request = new RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest();
        request.returnOrderId = record.Id;
        request.submissionKey = 'K-DATE';
        request.expectedDropoffDate = Date.today().addDays(3);
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionResponse response =
                RmaSubmissionRegisterAction.execute(new List<RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest>{ request })[0];
        System.assertEquals(null, response.errorMessage);
        System.assertEquals(RmaConstants.METHOD_BRANCH, response.returnMethod, 'CHM is Hazmat: home-branch drop-off');
        System.assertEquals(Date.today().addDays(3), reload(record.Id).Expected_Dropoff_Date__c);
    }

    @IsTest
    static void pastDropoffDateIsRejected() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, Status = 'Draft');
        insert record;
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = [SELECT Id FROM Product2 LIMIT 1].Id,
                QuantityReturned = 1, ReasonForReturn = 'Wrong Item', Type = 'Order Product');
        RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest request = new RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest();
        request.returnOrderId = record.Id;
        request.submissionKey = 'K-PAST';
        request.expectedDropoffDate = Date.today().addDays(-1);
        System.assertNotEquals(null, RmaSubmissionRegisterAction.execute(
                new List<RmaSubmissionRegisterAction.RmaSubmissionRegisterActionRequest>{ request })[0].errorMessage);
    }

    @IsTest
    static void dropoffCaseIsTypedAndLinkedForTheBranchQueue() {
        Account acct = [SELECT Id FROM Account LIMIT 1];
        Location branch = [SELECT Id FROM Location LIMIT 1];
        Contact buyer = [SELECT Id FROM Contact LIMIT 1];
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, ContactId = buyer.Id, Status = 'Draft',
                Return_Method__c = RmaConstants.METHOD_BRANCH, Dropoff_Location__c = branch.Id,
                ERP_RMA_Number__c = 'RMA-DROP', Expected_Dropoff_Date__c = Date.today().addDays(2));
        insert record;
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = [SELECT Id FROM Product2 LIMIT 1].Id,
                QuantityReturned = 3, ReasonForReturn = 'Wrong Item', Type = 'Order Product');

        RmaNotificationService.notify(RmaReturnMethodService.load(new Set<Id>{ record.Id }).values());

        Case dropoff = [SELECT Type, Return_Order__c, Branch_Location__c, Branch_Name__c, Description, Owner.Name FROM Case];
        System.assertEquals('Branch Drop-off', dropoff.Type);
        System.assertEquals(record.Id, dropoff.Return_Order__c);
        System.assertEquals(branch.Id, dropoff.Branch_Location__c);
        System.assertEquals('Branch 3', dropoff.Branch_Name__c);
        System.assertEquals('Branch Drop-off Returns', dropoff.Owner.Name);
        System.assert(dropoff.Description.contains('Aerosol x 3'), dropoff.Description);
        System.assert(dropoff.Description.contains(Date.today().addDays(2).format()), 'Buyer-selected date is the expected arrival');
    }
}
