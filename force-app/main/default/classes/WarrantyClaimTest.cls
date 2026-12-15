/**
 * @description         : SS2-6. Tests required fields, date rules, serial prefill gating, Case creation and
 *                        routing, the validation rule for other channels, and buyer-safe status.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class WarrantyClaimTest {
    private static WarrantyClaimService.ClaimInput validInput() {
        WarrantyClaimService.ClaimInput input = new WarrantyClaimService.ClaimInput();
        input.productModel = 'Cordless drill DX-20';
        input.serialNumber = ' SN-12345 ';
        input.purchaseDate = Date.today().addDays(-60);
        input.inServiceDate = Date.today().addDays(-55);
        input.failureDescription = 'Motor stops under load.';
        return input;
    }

    @IsTest
    static void serialAndInServiceDateAreRequired() {
        WarrantyClaimService.ClaimInput input = validInput();
        input.serialNumber = '';
        input.inServiceDate = null;
        String error = WarrantyClaimService.validate(input, Date.today());
        System.assert(error.contains('serial number') && error.contains('in-service date'), error);
        System.assertEquals(null, WarrantyClaimService.validate(validInput(), Date.today()));
    }

    @IsTest
    static void datesMustMakeSense() {
        WarrantyClaimService.ClaimInput future = validInput();
        future.inServiceDate = Date.today().addDays(1);
        System.assertNotEquals(null, WarrantyClaimService.validate(future, Date.today()));

        WarrantyClaimService.ClaimInput backwards = validInput();
        backwards.inServiceDate = backwards.purchaseDate.addDays(-1);
        System.assertNotEquals(null, WarrantyClaimService.validate(backwards, Date.today()));
    }

    @IsTest
    static void serialsAreOfferedOnlyWhenProven() {
        String shipped = 'SN-1, SN-2\nSN-3;SN-2';
        System.assertEquals(0, WarrantyClaimService.offeredSerials(false, true, shipped).size(), 'Master switch off');
        System.assertEquals(0, WarrantyClaimService.offeredSerials(true, false, shipped).size(), 'Product not proven');
        System.assertEquals(0, WarrantyClaimService.offeredSerials(true, true, null).size(), 'No shipment serials');
        System.assertEquals(new List<String>{ 'SN-1', 'SN-2', 'SN-3' }, WarrantyClaimService.offeredSerials(true, true, shipped));
    }

    @IsTest
    static void submitCreatesRoutedWarrantyCase() {
        Account acct = new Account(Name = 'Brightline');
        insert acct;
        Contact carla = new Contact(LastName = 'Carla', AccountId = acct.Id);
        insert carla;

        Test.startTest();
        WarrantyClaimService.ClaimResult result = WarrantyClaimService.submit(validInput(), carla.Id, acct.Id);
        Test.stopTest();

        Case claim = [SELECT Type, Origin, Status, Warranty_Serial_Number__c, Serial_Source__c, In_Service_Date__c,
                Failure_Description__c, ContactId, AccountId, Owner.Name, CaseNumber FROM Case WHERE Id = :result.caseId];
        System.assertEquals('Warranty Claim', claim.Type);
        System.assertEquals('Web', claim.Origin);
        System.assertEquals('SN-12345', claim.Warranty_Serial_Number__c, 'Trimmed');
        System.assertEquals('Buyer Entered', claim.Serial_Source__c);
        System.assertEquals(carla.Id, claim.ContactId);
        System.assertEquals('Warranty Claims', claim.Owner.Name, 'Routed to the warranty team queue');
        System.assertEquals(claim.CaseNumber, result.caseNumber, 'Confirmation shows the claim number');

        List<WarrantyClaimService.ClaimSummary> mine = WarrantyClaimService.claimsFor(carla.Id);
        System.assertEquals(1, mine.size());
        System.assertEquals('Submitted', mine[0].status);
    }

    @IsTest
    static void invalidClaimIsRejected() {
        WarrantyClaimService.ClaimInput input = validInput();
        input.serialNumber = null;
        try {
            WarrantyClaimService.submit(input, null, null);
            System.assert(false, 'Expected a ClaimException');
        } catch (WarrantyClaimService.ClaimException e) {
            System.assert(e.getMessage().contains('serial number'));
        }
    }

    @IsTest
    static void otherChannelsAlsoNeedSerialAndInServiceDate() {
        Database.SaveResult result = Database.insert(new Case(Type = 'Warranty Claim', Origin = 'Phone', Subject = 'Phone claim'), false);
        System.assertEquals(false, result.isSuccess(), 'Validation rule applies to every channel');
    }

    @IsTest
    static void buyerStatusHidesInternalStates() {
        System.assertEquals('Submitted', WarrantyClaimService.buyerStatus(null, 'New', false));
        System.assertEquals('In review', WarrantyClaimService.buyerStatus(null, 'Working', false));
        System.assertEquals('In review', WarrantyClaimService.buyerStatus(null, 'Escalated', false));
        System.assertEquals('Closed', WarrantyClaimService.buyerStatus(null, 'Closed', true));
        System.assertEquals('Sent to Manufacturer', WarrantyClaimService.buyerStatus('Sent to Manufacturer', 'Working', false), 'SS2-8 progress wins');
    }

    @IsTest
    static void controllerWithoutOrderReturnsEmptyContext() {
        System.assertEquals(0, WarrantyClaimController.getClaimContext(null).lines.size());
        System.assertEquals(0, WarrantyClaimController.getMyClaims().size(), 'Internal users have no buyer Contact');
    }
}
