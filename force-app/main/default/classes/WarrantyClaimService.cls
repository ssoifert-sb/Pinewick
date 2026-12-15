/**
 * @description         : SS2-6. Warranty claim intake on standard Case.
 *                        - Serial prefill: shipped serials are offered ONLY when the master switch is on
 *                          (Pinewick_RMA_Setting__mdt.Serial_Prefill_Enabled__c), the product is marked proven
 *                          (Product2.Serial_Prefill_Proven__c) and the shipped line carries serials. Otherwise
 *                          the buyer types the serial.
 *                        - Serial number and in-service date are required (also enforced by the
 *                          Warranty_Claim_Required_Fields validation rule for every channel).
 *                        - The Case goes to the Warranty Claims queue; buyers track it by buyer-safe status.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class WarrantyClaimService {
    /**
     * @description What the buyer submits.
     */
    public class ClaimInput {
        @AuraEnabled public Id orderSummaryId;
        @AuraEnabled public Id fulfillmentOrderLineItemId;
        @AuraEnabled public Id productId;
        @AuraEnabled public String productModel;
        @AuraEnabled public String serialNumber;
        @AuraEnabled public Date purchaseDate;
        @AuraEnabled public Date inServiceDate;
        @AuraEnabled public String failureDescription;
    }

    /**
     * @description Result of a submission.
     */
    public class ClaimResult {
        @AuraEnabled public Id caseId;
        @AuraEnabled public String caseNumber;
    }

    /**
     * @description One claim as the buyer sees it.
     */
    public class ClaimSummary {
        @AuraEnabled public Id caseId;
        @AuraEnabled public String caseNumber;
        @AuraEnabled public String productModel;
        @AuraEnabled public String serialNumber;
        @AuraEnabled public Datetime submitted;
        @AuraEnabled public String status;
        @AuraEnabled public String decision;
    }

    /**
     * @description Serials that may be offered for a shipped line, or an empty list.
     * @param prefillEnabled the master switch
     * @param productProven Product2.Serial_Prefill_Proven__c
     * @param shippedSerials FulfillmentOrderLineItem.Shipped_Serial_Numbers__c
     * @return serials to offer
     */
    public static List<String> offeredSerials(Boolean prefillEnabled, Boolean productProven, String shippedSerials) {
        List<String> serials = new List<String>();
        if (prefillEnabled != true || productProven != true || String.isBlank(shippedSerials)) {
            return serials;
        }
        for (String part : shippedSerials.split('[,;\\n\\r]+')) {
            if (String.isNotBlank(part) && !serials.contains(part.trim())) {
                serials.add(part.trim());
            }
        }
        return serials;
    }

    /**
     * @description Checks the input. Returns null when valid, else the message for the buyer.
     * @param input the claim
     * @param today the current date
     * @return error or null
     */
    public static String validate(ClaimInput input, Date today) {
        List<String> missing = new List<String>();
        if (String.isBlank(input.productModel) && input.productId == null) {
            missing.add('product or model');
        }
        if (String.isBlank(input.serialNumber)) {
            missing.add('serial number');
        }
        if (input.inServiceDate == null) {
            missing.add('in-service date');
        }
        if (String.isBlank(input.failureDescription)) {
            missing.add('description of the issue');
        }
        if (!missing.isEmpty()) {
            return 'Please enter the ' + String.join(missing, ', ') + '.';
        }
        if (input.serialNumber.trim().length() > 100) {
            return 'The serial number can be at most 100 characters.';
        }
        if (input.inServiceDate > today || (input.purchaseDate != null && input.purchaseDate > today)) {
            return 'Dates can\'t be in the future.';
        }
        if (input.purchaseDate != null && input.inServiceDate < input.purchaseDate) {
            return 'The in-service date can\'t be before the purchase date.';
        }
        return null;
    }

    /**
     * @description Creates the warranty Case for a buyer.
     * @param input the claim
     * @param contactId the buyer's Contact (from the running user)
     * @param accountId the buyer's Account
     * @return ClaimResult
     */
    public static ClaimResult submit(ClaimInput input, Id contactId, Id accountId) {
        String error = validate(input, Date.today());
        if (error != null) {
            throw new ClaimException(error);
        }
        Pinewick_RMA_Setting__mdt settings = RmaSettings.get();

        // Was the serial one the shipment proved, or typed by the buyer?
        String serial = input.serialNumber.trim();
        String serialSource = 'Buyer Entered';
        Id productId = input.productId;
        String productModel = input.productModel;
        String manufacturer;
        if (input.fulfillmentOrderLineItemId != null) {
            for (FulfillmentOrderLineItem line : [
                    SELECT Id, Product2Id, Product2.Name, Product2.ProductCode, Product2.Serial_Prefill_Proven__c,
                            Product2.Warranty_Manufacturer__c,
                            Shipped_Serial_Numbers__c
                    FROM FulfillmentOrderLineItem
                    WHERE Id = :input.fulfillmentOrderLineItemId
            ]) {
                productId = productId == null ? line.Product2Id : productId;
                manufacturer = line.Product2 == null ? null : line.Product2.Warranty_Manufacturer__c;
                if (String.isBlank(productModel) && line.Product2 != null) {
                    productModel = line.Product2.Name + (line.Product2.ProductCode == null ? '' : ' (' + line.Product2.ProductCode + ')');
                }
                Boolean proven = line.Product2 != null && line.Product2.Serial_Prefill_Proven__c == true;
                if (offeredSerials(settings.Serial_Prefill_Enabled__c, proven,
                        line.Shipped_Serial_Numbers__c).contains(serial)) {
                    serialSource = 'Shipment';
                }
            }
        }

        Case claim = new Case(
                Type = String.isBlank(settings.Warranty_Case_Type__c) ? 'Warranty Claim' : settings.Warranty_Case_Type__c,
                Origin = 'Web',
                Status = 'New',
                Subject = ('Warranty claim: ' + productModel + ' / ' + serial).left(255),
                Description = input.failureDescription,
                Failure_Description__c = input.failureDescription,
                Product_Model__c = productModel == null ? null : productModel.left(255),
                Warranty_Serial_Number__c = serial,
                Serial_Source__c = serialSource,
                Purchase_Date__c = input.purchaseDate,
                In_Service_Date__c = input.inServiceDate,
                Order_Summary__c = input.orderSummaryId,
                Fulfillment_Order_Line_Item__c = input.fulfillmentOrderLineItemId,
                ContactId = contactId,
                AccountId = accountId
        );
        if (productId != null) {
            claim.put('ProductId', productId);
            if (manufacturer == null) {
                for (Product2 product : [SELECT Warranty_Manufacturer__c FROM Product2 WHERE Id = :productId]) {
                    manufacturer = product.Warranty_Manufacturer__c;
                }
            }
        }
        // SS2-8: buyer-visible manufacturer progress starts at Submitted.
        claim.Manufacturer_Submission_Status__c = 'Submitted';
        claim.Warranty_Manufacturer__c = manufacturer;
        Id queueId = queueId(settings.Warranty_Queue__c);
        if (queueId != null) {
            claim.OwnerId = queueId;
        }
        SystemInsert.insertRecord(claim);

        ClaimResult result = new ClaimResult();
        result.caseId = claim.Id;
        result.caseNumber = [SELECT CaseNumber FROM Case WHERE Id = :claim.Id].CaseNumber;
        return result;
    }

    /**
     * @description The buyer's warranty claims, newest first, with buyer-safe statuses.
     * @param contactId the buyer's Contact
     * @return claims
     */
    public static List<ClaimSummary> claimsFor(Id contactId) {
        String claimType = RmaSettings.get().Warranty_Case_Type__c;
        claimType = String.isBlank(claimType) ? 'Warranty Claim' : claimType;
        List<ClaimSummary> claims = new List<ClaimSummary>();
        for (Case claim : [
                SELECT Id, CaseNumber, Product_Model__c, Warranty_Serial_Number__c, CreatedDate, Status, IsClosed,
                        Manufacturer_Submission_Status__c, Manufacturer_Decision__c
                FROM Case
                WHERE ContactId = :contactId AND Type = :claimType
                ORDER BY CreatedDate DESC
                LIMIT 50
        ]) {
            ClaimSummary summary = new ClaimSummary();
            summary.caseId = claim.Id;
            summary.caseNumber = claim.CaseNumber;
            summary.productModel = claim.Product_Model__c;
            summary.serialNumber = claim.Warranty_Serial_Number__c;
            summary.submitted = claim.CreatedDate;
            summary.status = buyerStatus(claim.Manufacturer_Submission_Status__c, claim.Status, claim.IsClosed);
            // The decision (Repair / Replace / Deny) is buyer-visible; staff decision notes are not.
            summary.decision = claim.Manufacturer_Decision__c;
            claims.add(summary);
        }
        return claims;
    }

    /**
     * @description What the buyer sees. SS2-8's manufacturer progress (Submitted / Sent to Manufacturer /
     *              Decision Recorded) wins; older claims without it fall back to the Case status.
     * @param manufacturerStatus Case.Manufacturer_Submission_Status__c
     * @param status Case.Status
     * @param isClosed Case.IsClosed
     * @return buyer-facing status
     */
    public static String buyerStatus(String manufacturerStatus, String status, Boolean isClosed) {
        if (String.isNotBlank(manufacturerStatus)) {
            return manufacturerStatus;
        }
        if (isClosed == true || status == 'Closed') {
            return 'Closed';
        }
        if (status == 'New') {
            return 'Submitted';
        }
        return 'In review';
    }

    private static Id queueId(String developerName) {
        String name = String.isBlank(developerName) ? 'Warranty_Claims' : developerName;
        List<Group> queues = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :name LIMIT 1];
        return queues.isEmpty() ? null : queues[0].Id;
    }

    /**
     * @description Inserts the Case in system context: a storefront buyer can create a claim but may not be
     *              allowed to assign it to the warranty queue, so the insert itself runs without sharing.
     */
    private without sharing class SystemInsert {
        static void insertRecord(Case claim) {
            insert claim;
        }
    }

    /**
     * @description A claim the buyer needs to fix.
     */
    public class ClaimException extends Exception {
    }
}
