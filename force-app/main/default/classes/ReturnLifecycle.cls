/**
 * @description         : SS2-7. Pure rules for the buyer-facing return lifecycle
 *                        Requested → RMA Issued → In Transit → Received → Credited.
 *                        - The status only moves forward; an older or lower-ranked ERP event never undoes a later one.
 *                        - Received and later come only from ERP status data (status query or nightly file),
 *                          never from the RMA-creation response.
 *                        - Credited needs the credit memo number AND amount; otherwise the last confirmed status stays.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class ReturnLifecycle {
    public static final String REQUESTED = 'Requested';
    public static final String RMA_ISSUED = 'RMA Issued';
    public static final String IN_TRANSIT = 'In Transit';
    public static final String RECEIVED = 'Received';
    public static final String CREDITED = 'Credited';

    public static final List<String> STEPS = new List<String>{ REQUESTED, RMA_ISSUED, IN_TRANSIT, RECEIVED, CREDITED };

    /** ERP status codes. OPEN: confirm the ERP's exact codes; unknown codes are ignored, not guessed. */
    public static final Map<String, String> ERP_CODE_TO_STATUS = new Map<String, String>{
            'RMA_ISSUED' => RMA_ISSUED,
            'IN_TRANSIT' => IN_TRANSIT,
            'SHIPPED' => IN_TRANSIT,
            'RECEIVED' => RECEIVED,
            'PARTIALLY_RECEIVED' => RECEIVED,
            'CREDITED' => CREDITED,
            'CREDIT_MEMO_POSTED' => CREDITED
    };

    /**
     * @description One status event from the ERP status query or nightly credit-memo file.
     */
    public class StatusUpdate {
        public String rmaNumber;
        public String statusCode;
        public Datetime eventTime;
        public String creditMemoNumber;
        public Decimal creditMemoAmount;
    }

    /**
     * @description What applying an event decided.
     */
    public class Outcome {
        public Boolean applied = false;
        public String newStatus;
        public String note;
    }

    /**
     * @description Position of a status in the lifecycle (-1 when blank or unknown).
     * @param status a lifecycle value
     * @return rank
     */
    public static Integer rank(String status) {
        return status == null ? -1 : STEPS.indexOf(status);
    }

    /**
     * @description Decides what an ERP event does to a return in its current state.
     * @param currentStatus Return_Receipt_Status__c now
     * @param lastEventAt Last_ERP_Status_At__c now
     * @param event the ERP event
     * @return Outcome
     */
    public static Outcome decide(String currentStatus, Datetime lastEventAt, StatusUpdate event) {
        Outcome outcome = new Outcome();
        String target = event.statusCode == null ? null : ERP_CODE_TO_STATUS.get(event.statusCode.trim().toUpperCase());
        if (target == null) {
            outcome.note = 'Unknown ERP status code: ' + event.statusCode;
            return outcome;
        }
        if (event.eventTime != null && lastEventAt != null && event.eventTime < lastEventAt) {
            outcome.note = 'Older than the last applied ERP status; ignored.';
            return outcome;
        }
        if (target == CREDITED && (String.isBlank(event.creditMemoNumber) || event.creditMemoAmount == null)) {
            outcome.note = 'Credit reported without credit memo number and amount; keeping ' + currentStatus + '.';
            return outcome;
        }
        if (rank(target) <= rank(currentStatus)) {
            outcome.note = 'Not a forward move from ' + currentStatus + '; ignored.';
            return outcome;
        }
        outcome.applied = true;
        outcome.newStatus = target;
        return outcome;
    }
}
