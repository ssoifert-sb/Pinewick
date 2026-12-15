/**
 * @description         : SS2-5. Tests the eligibility rules (window from ship date, blanket releases,
 *                        category and condition exclusions, partial and capped quantities, reason list) and the
 *                        flow actions' input handling and line stamping.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@IsTest
private class ReturnEligibilityTest {
    private static final Date TODAY = Date.newInstance(2026, 12, 15);

    private static ReturnEligibilityRules.LineFacts facts(Integer shippedDaysAgo, String category, Decimal shipped) {
        ReturnEligibilityRules.LineFacts facts = new ReturnEligibilityRules.LineFacts();
        facts.shipDate = shippedDaysAgo == null ? null : TODAY.addDays(-shippedDaysAgo);
        facts.returnCategory = category;
        facts.shippedQuantity = shipped;
        return facts;
    }

    private static ReturnEligibilityRules.Verdict evaluate(ReturnEligibilityRules.LineFacts facts) {
        return ReturnEligibilityRules.evaluate(facts, TODAY, 30, 90);
    }

    @IsTest
    static void standardWindowCountsFromShipDate() {
        System.assertEquals(true, evaluate(facts(30, null, 10)).eligible, 'Day 30 is still inside the window');
        ReturnEligibilityRules.Verdict late = evaluate(facts(31, null, 10));
        System.assertEquals(false, late.eligible);
        System.assert(late.reason.contains('30-day'), late.reason);
    }

    @IsTest
    static void blanketReleaseGetsNinetyDays() {
        ReturnEligibilityRules.LineFacts blanket = facts(60, null, 10);
        blanket.isBlanketRelease = true;
        System.assertEquals(true, evaluate(blanket).eligible);
        blanket.shipDate = TODAY.addDays(-91);
        System.assertEquals(false, evaluate(blanket).eligible);
    }

    @IsTest
    static void unshippedLinesAreNotReturnable() {
        ReturnEligibilityRules.Verdict verdict = evaluate(facts(null, null, 10));
        System.assertEquals(false, verdict.eligible);
        System.assert(verdict.reason.contains('shipped'), verdict.reason);
    }

    @IsTest
    static void cutToLengthHoseAndSpecialOrderAreNeverReturnable() {
        for (String category : new List<String>{ 'CTL', 'Hose', 'SPO' }) {
            ReturnEligibilityRules.Verdict verdict = evaluate(facts(1, category, 10));
            System.assertEquals(false, verdict.eligible, category);
            System.assertEquals(0, verdict.maxQuantity, category);
            System.assertNotEquals(null, verdict.reason, category);
        }
    }

    @IsTest
    static void chemicalsAreReturnableForBranchDropOff() {
        System.assertEquals(true, evaluate(facts(1, 'CHM', 4)).eligible, 'CHM is a logistics rule, not an exclusion');
    }

    @IsTest
    static void quantityIsCappedByOpenReturnsAndOrderLine() {
        ReturnEligibilityRules.LineFacts partial = facts(5, null, 12);
        partial.openReturnQuantity = 4;
        System.assertEquals(8, evaluate(partial).maxQuantity, 'Shipped 12, 4 already being returned');

        partial.orderLineAvailableToReturn = 5;
        System.assertEquals(5, evaluate(partial).maxQuantity, 'Never more than Order Management allows');

        partial.openReturnQuantity = 12;
        System.assertEquals(false, evaluate(partial).eligible);
    }

    @IsTest
    static void selectionChecksQuantityReasonAndCondition() {
        ReturnEligibilityRules.Verdict verdict = evaluate(facts(5, null, 8));
        System.assertEquals(null, ReturnEligibilityRules.checkSelection(verdict, 3, 'WRONG_ITEM_SHIPPED', null), 'Partial return');
        System.assertEquals(null, ReturnEligibilityRules.checkSelection(verdict, 8, 'FEE_REQUIRED', null));
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(verdict, 9, 'DAMAGED_IN_TRANSIT', null), 'More than shipped');
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(verdict, 0, 'DAMAGED_IN_TRANSIT', null));
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(verdict, 1.5, 'DAMAGED_IN_TRANSIT', null));
        String defective = ReturnEligibilityRules.checkSelection(verdict, 1, 'DEFECTIVE', null);
        System.assert(defective.contains('warranty'), 'Defective goes to warranty, not a return reason');
    }

    @IsTest
    static void openedSafetyGearAndUsedPowerToolsAreBlocked() {
        ReturnEligibilityRules.Verdict gear = evaluate(facts(5, 'Safety Gear', 2));
        System.assertEquals(true, gear.needsCondition);
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(gear, 1, 'WRONG_ITEM_SHIPPED', null), 'Condition required');
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(gear, 1, 'WRONG_ITEM_SHIPPED', 'Opened'));
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(gear, 1, 'WRONG_ITEM_SHIPPED', 'Used'));
        System.assertEquals(null, ReturnEligibilityRules.checkSelection(gear, 1, 'WRONG_ITEM_SHIPPED', 'New'));

        ReturnEligibilityRules.Verdict tool = evaluate(facts(5, 'Power Tool', 1));
        System.assertNotEquals(null, ReturnEligibilityRules.checkSelection(tool, 1, 'FEE_REQUIRED', 'Used'));
        System.assertEquals(null, ReturnEligibilityRules.checkSelection(tool, 1, 'FEE_REQUIRED', 'Opened'));
    }

    @IsTest
    static void reasonsMapToPicklistValues() {
        System.assertEquals('Wrong Item', ReturnEligibilityRules.REASON_TO_PICKLIST.get('WRONG_ITEM_SHIPPED'));
        System.assertEquals('Damaged', ReturnEligibilityRules.REASON_TO_PICKLIST.get('DAMAGED_IN_TRANSIT'));
        System.assertEquals('FEE_REQUIRED', ReturnEligibilityRules.REASON_TO_PICKLIST.get('FEE_REQUIRED'));
        System.assertEquals(3, ReturnEligibilityRules.REASON_TO_PICKLIST.size(), 'Only three buyer reasons');
    }

    @IsTest
    static void validateActionRejectsEmptyAndUnreadableSelections() {
        ReturnSelectionValidateAction.ReturnSelectionValidateActionRequest empty = new ReturnSelectionValidateAction.ReturnSelectionValidateActionRequest();
        empty.selectionJson = '[]';
        ReturnSelectionValidateAction.ReturnSelectionValidateActionRequest garbage = new ReturnSelectionValidateAction.ReturnSelectionValidateActionRequest();
        garbage.selectionJson = 'not json';
        List<ReturnSelectionValidateAction.ReturnSelectionValidateActionResponse> responses =
                ReturnSelectionValidateAction.execute(new List<ReturnSelectionValidateAction.ReturnSelectionValidateActionRequest>{ empty, garbage });
        System.assertEquals(false, responses[0].isValid);
        System.assertEquals(false, responses[1].isValid);
        System.assertNotEquals(null, responses[0].errorMessage);
    }

    @IsTest
    static void stampActionRecordsCondition() {
        Account acct = new Account(Name = 'Brightline');
        insert acct;
        ReturnOrder record = new ReturnOrder(AccountId = acct.Id, Status = 'Draft');
        insert record;
        Product2 tool = new Product2(Name = 'Drill', IsActive = true, Return_Category__c = 'Power Tool');
        insert tool;
        insert new ReturnOrderLineItem(ReturnOrderId = record.Id, Product2Id = tool.Id, QuantityReturned = 1,
                ReasonForReturn = 'Wrong Item', Type = 'Order Product');

        ReturnLineDetailsStampAction.ReturnLineDetailsStampActionRequest request = new ReturnLineDetailsStampAction.ReturnLineDetailsStampActionRequest();
        request.returnOrderId = record.Id;
        request.orderItemSummaryIds = new List<String>{ null };
        request.fulfillmentOrderLineItemIds = new List<String>{ null };
        request.quantities = new List<Decimal>{ 1 };
        request.conditions = new List<String>{ 'Opened' };
        ReturnLineDetailsStampAction.execute(new List<ReturnLineDetailsStampAction.ReturnLineDetailsStampActionRequest>{ request });

        System.assertEquals('Opened', [SELECT Return_Condition__c FROM ReturnOrderLineItem WHERE ReturnOrderId = :record.Id].Return_Condition__c);
    }
}
