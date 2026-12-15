/**
 * @description         : SS2-8. Tests manufacturer configuration fallback, CSV columns and escaping, missing-data
 *                        checks, CSV Email and Staff Managed sending, decision capture and its rules, and intake
 *                        carrying the manufacturer and Submitted status from SS2-6.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class WarrantySubmissionTest {
    private static Case newClaim(String manufacturer) {
        Account acct = new Account(Name = 'Brightline "North"');
        insert acct;
        Contact carla = new Contact(LastName = 'Carla', AccountId = acct.Id);
        insert carla;
        Case claim = new Case(Type = 'Warranty Claim', Origin = 'Web', Subject = 'Drill', AccountId = acct.Id, ContactId = carla.Id,
                Warranty_Serial_Number__c = 'SN-9', In_Service_Date__c = Date.today().addDays(-10),
                Failure_Description__c = 'Stops, then "clicks"', Product_Model__c = 'DX-20',
                Manufacturer_Submission_Status__c = 'Submitted', Warranty_Manufacturer__c = manufacturer);
        insert claim;
        return claim;
    }

    private static void useCsvManufacturer(Boolean evidenceRequired) {
        WarrantySubmissionService.testConfigs = new Map<String, Warranty_Manufacturer__mdt>{
                'Acme_Tools' => new Warranty_Manufacturer__mdt(
                        Submission_Method__c = 'CSV Email', Submission_Email__c = 'claims@acme.example',
                        CSV_Columns__c = 'Claim=CaseNumber,Serial=Warranty_Serial_Number__c,Issue=Failure_Description__c,Customer=Account.Name',
                        Required_Fields__c = 'Serial=Warranty_Serial_Number__c,In_Service_Date__c',
                        Evidence_Required__c = evidenceRequired, Active__c = true)
        };
    }

    private static void attachEvidence(Id caseId) {
        insert new ContentVersion(Title = 'photo', PathOnClient = 'photo.jpg', VersionData = Blob.valueOf('img'),
                FirstPublishLocationId = caseId);
    }

    @IsTest
    static void unknownOrInactiveManufacturerIsStaffManaged() {
        WarrantySubmissionService.testConfigs = new Map<String, Warranty_Manufacturer__mdt>{
                'Off' => new Warranty_Manufacturer__mdt(Submission_Method__c = 'CSV Email', Active__c = false)
        };
        System.assertEquals('Staff Managed', WarrantySubmissionService.configFor('Off').Submission_Method__c);
        System.assertEquals('Staff Managed', WarrantySubmissionService.configFor('Nobody').Submission_Method__c);
        System.assertEquals('Staff Managed', WarrantySubmissionService.configFor(null).Submission_Method__c);
    }

    @IsTest
    static void columnsMustBeFieldPaths() {
        System.assertEquals(2, WarrantySubmissionService.parseColumns('A=CaseNumber, Account.Name').size());
        try {
            WarrantySubmissionService.parseColumns('Bad=Id FROM Case');
            System.assert(false, 'Expected rejection');
        } catch (WarrantySubmissionService.SubmissionException e) {
            System.assert(e.getMessage().contains('Invalid'));
        }
    }

    @IsTest
    static void csvUsesClaimDataWithoutRetyping() {
        useCsvManufacturer(false);
        Case claim = newClaim('Acme_Tools');
        Warranty_Manufacturer__mdt config = WarrantySubmissionService.configFor('Acme_Tools');
        String csv = WarrantySubmissionService.buildCsv(WarrantySubmissionService.loadClaim(claim.Id, config),
                WarrantySubmissionService.parseColumns(config.CSV_Columns__c));
        List<String> rows = csv.split('\r\n');
        System.assertEquals('"Claim","Serial","Issue","Customer"', rows[0]);
        System.assert(rows[1].contains('"SN-9"'), rows[1]);
        System.assert(rows[1].contains('"Stops, then ""clicks"""'), 'Commas and quotes are escaped: ' + rows[1]);
        System.assert(rows[1].contains('"Brightline ""North"""'), rows[1]);
    }

    @IsTest
    static void missingEvidenceBlocksSending() {
        useCsvManufacturer(true);
        Case claim = newClaim('Acme_Tools');
        WarrantySubmissionService.SubmissionState state = WarrantySubmissionService.state(claim.Id);
        System.assertEquals(false, state.canSend);
        System.assert(state.missing.contains('Evidence file'));
        try {
            WarrantySubmissionService.send(claim.Id);
            System.assert(false, 'Expected a SubmissionException');
        } catch (WarrantySubmissionService.SubmissionException e) {
            System.assert(e.getMessage().contains('Evidence file'));
        }
    }

    @IsTest
    static void csvEmailSendsPackageAndMarksSent() {
        useCsvManufacturer(true);
        Case claim = newClaim('Acme_Tools');
        attachEvidence(claim.Id);

        Test.startTest();
        WarrantySubmissionService.SubmissionState state = WarrantySubmissionService.send(claim.Id);
        Integer emails = Limits.getEmailInvocations();
        Test.stopTest();

        System.assertEquals('Sent to Manufacturer', state.status);
        System.assertNotEquals(null, state.sentAt);
        System.assertEquals(1, emails);
        System.assertEquals(2, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :claim.Id], 'Evidence plus the saved CSV');
        System.assertEquals(false, WarrantySubmissionService.state(claim.Id).canSend, 'Cannot send twice');
    }

    @IsTest
    static void staffManagedOnlyMarksSent() {
        Case claim = newClaim('Some_Other_Maker');
        Test.startTest();
        WarrantySubmissionService.SubmissionState state = WarrantySubmissionService.send(claim.Id);
        System.assertEquals(0, Limits.getEmailInvocations(), 'No email for staff-managed manufacturers');
        Test.stopTest();
        System.assertEquals('Staff Managed', state.method);
        System.assertEquals('Sent to Manufacturer', state.status);
    }

    @IsTest
    static void decisionNeedsSendingAndNotes() {
        Case claim = newClaim('Some_Other_Maker');
        Database.SaveResult early = Database.update(new Case(Id = claim.Id, Manufacturer_Decision__c = 'Repair'), false);
        System.assertEquals(false, early.isSuccess(), 'Decision before sending is blocked');

        WarrantySubmissionService.send(claim.Id);
        try {
            WarrantySubmissionService.recordDecision(claim.Id, 'Replace', ' ');
            System.assert(false, 'Expected notes to be required');
        } catch (WarrantySubmissionService.SubmissionException e) {
            System.assert(e.getMessage().contains('notes'));
        }
        WarrantySubmissionService.SubmissionState state = WarrantySubmissionService.recordDecision(claim.Id, 'Replace', 'Unit under warranty; replacement shipping.');
        System.assertEquals('Decision Recorded', state.status);
        System.assertEquals('Replace', state.decision);

        List<WarrantyClaimService.ClaimSummary> buyerView = WarrantyClaimService.claimsFor(claim.ContactId);
        System.assertEquals('Decision Recorded', buyerView[0].status);
        System.assertEquals('Replace', buyerView[0].decision);
    }

    @IsTest
    static void intakeCarriesManufacturerAndSubmitted() {
        Product2 drill = new Product2(Name = 'Drill', IsActive = true, Warranty_Manufacturer__c = 'Acme_Tools');
        insert drill;
        WarrantyClaimService.ClaimInput input = new WarrantyClaimService.ClaimInput();
        input.productId = drill.Id;
        input.productModel = 'Drill';
        input.serialNumber = 'SN-1';
        input.inServiceDate = Date.today();
        input.failureDescription = 'Broken';
        WarrantyClaimService.ClaimResult result = WarrantyClaimService.submit(input, null, null);
        Case claim = [SELECT Warranty_Manufacturer__c, Manufacturer_Submission_Status__c FROM Case WHERE Id = :result.caseId];
        System.assertEquals('Acme_Tools', claim.Warranty_Manufacturer__c);
        System.assertEquals('Submitted', claim.Manufacturer_Submission_Status__c);
    }
}
