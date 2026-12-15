/**
 * @description         : SS2-5. Pure return-eligibility rules for one shipped line. No queries, so every rule
 *                        is unit-tested without Order Management data. ReturnEligibilityService feeds it.
 *                        - Window: ship date + 30 days (standard) or 90 days (blanket-order release).
 *                        - CTL, Hose, SPO: never returnable (disabled with the reason, no fee screen).
 *                        - Safety Gear: not returnable once opened. Power Tool: not returnable once used.
 *                        - Quantity: shipped on this line, minus open returns against this line, and never
 *                          more than Order Management says is still available to return.
 *                        - Buyer reasons: Wrong Item Shipped, Damaged in Transit, Fee Required only.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class ReturnEligibilityRules {
    public static final String CATEGORY_CTL = 'CTL';
    public static final String CATEGORY_HOSE = 'Hose';
    public static final String CATEGORY_SPO = 'SPO';
    public static final String CATEGORY_CHM = 'CHM';
    public static final String CATEGORY_SAFETY = 'Safety Gear';
    public static final String CATEGORY_POWER_TOOL = 'Power Tool';

    /** Buyer-facing reason codes, mapped to ReturnOrderLineItem.ReasonForReturn API values. */
    public static final Map<String, String> REASON_TO_PICKLIST = new Map<String, String>{
            'WRONG_ITEM_SHIPPED' => 'Wrong Item',
            'DAMAGED_IN_TRANSIT' => 'Damaged',
            'FEE_REQUIRED' => 'FEE_REQUIRED'
    };
    public static final Map<String, String> REASON_LABELS = new Map<String, String>{
            'WRONG_ITEM_SHIPPED' => 'Wrong Item Shipped',
            'DAMAGED_IN_TRANSIT' => 'Damaged in Transit',
            'FEE_REQUIRED' => 'Fee Required'
    };

    /**
     * @description Facts about one shipped line.
     */
    public class LineFacts {
        public Date shipDate;
        public Boolean isBlanketRelease = false;
        public String returnCategory;
        public Decimal shippedQuantity;
        public Decimal openReturnQuantity = 0;
        public Decimal orderLineAvailableToReturn;
    }

    /**
     * @description Outcome for one line.
     */
    public class Verdict {
        @AuraEnabled public Boolean eligible = true;
        @AuraEnabled public String reason;
        @AuraEnabled public Decimal maxQuantity = 0;
        @AuraEnabled public Date returnBy;
        @AuraEnabled public Boolean needsCondition = false;
        @AuraEnabled public String blockedCondition;
    }

    /**
     * @description Evaluates one shipped line on a given day.
     * @param facts the line facts
     * @param today the evaluation date (passed in so tests control it)
     * @param standardDays the standard window in days
     * @param blanketDays the blanket-release window in days
     * @return Verdict
     */
    public static Verdict evaluate(LineFacts facts, Date today, Integer standardDays, Integer blanketDays) {
        Verdict verdict = new Verdict();
        String category = facts.returnCategory;

        if (category == CATEGORY_CTL) {
            return ineligible(verdict, 'Cut-to-length items can\'t be returned.');
        }
        if (category == CATEGORY_HOSE) {
            return ineligible(verdict, 'Hose can\'t be returned.');
        }
        if (category == CATEGORY_SPO) {
            return ineligible(verdict, 'Special-order items can\'t be returned.');
        }
        if (facts.shipDate == null) {
            return ineligible(verdict, 'This item hasn\'t shipped yet.');
        }

        Integer windowDays = facts.isBlanketRelease ? blanketDays : standardDays;
        verdict.returnBy = facts.shipDate.addDays(windowDays);
        if (today > verdict.returnBy) {
            return ineligible(verdict, 'The ' + windowDays + '-day return window from the ship date ended on '
                    + verdict.returnBy.format() + '.');
        }

        Decimal remaining = (facts.shippedQuantity == null ? 0 : facts.shippedQuantity)
                - (facts.openReturnQuantity == null ? 0 : facts.openReturnQuantity);
        if (facts.orderLineAvailableToReturn != null) {
            remaining = Math.min(remaining, facts.orderLineAvailableToReturn);
        }
        if (remaining <= 0) {
            return ineligible(verdict, 'Everything shipped on this line has already been returned or is being returned.');
        }
        verdict.maxQuantity = remaining;

        if (category == CATEGORY_SAFETY) {
            verdict.needsCondition = true;
            verdict.blockedCondition = 'Opened';
        } else if (category == CATEGORY_POWER_TOOL) {
            verdict.needsCondition = true;
            verdict.blockedCondition = 'Used';
        }
        return verdict;
    }

    /**
     * @description Checks a buyer selection against a verdict. Returns null when valid, else the error.
     * @param verdict the line's verdict
     * @param quantity the requested quantity
     * @param reasonCode the buyer reason code
     * @param condition the declared condition (New / Opened / Used), when needed
     * @return error message or null
     */
    public static String checkSelection(Verdict verdict, Decimal quantity, String reasonCode, String condition) {
        if (!verdict.eligible) {
            return verdict.reason;
        }
        if (quantity == null || quantity <= 0 || quantity != quantity.round(System.RoundingMode.DOWN)) {
            return 'Enter a whole quantity of at least 1.';
        }
        if (quantity > verdict.maxQuantity) {
            return 'You can return at most ' + verdict.maxQuantity.stripTrailingZeros().toPlainString() + ' from this shipment.';
        }
        if (!REASON_TO_PICKLIST.containsKey(reasonCode)) {
            return 'Choose Wrong Item Shipped, Damaged in Transit or Fee Required. For a defective product, start a warranty claim.';
        }
        if (verdict.needsCondition) {
            if (String.isBlank(condition)) {
                return 'Tell us whether the item is new, opened or used.';
            }
            if (condition == verdict.blockedCondition
                    || (verdict.blockedCondition == 'Opened' && condition == 'Used')) {
                return verdict.blockedCondition == 'Opened'
                        ? 'Opened safety gear can\'t be returned.'
                        : 'Used power tools can\'t be returned.';
            }
        }
        return null;
    }

    private static Verdict ineligible(Verdict verdict, String reason) {
        verdict.eligible = false;
        verdict.reason = reason;
        verdict.maxQuantity = 0;
        return verdict;
    }
}
