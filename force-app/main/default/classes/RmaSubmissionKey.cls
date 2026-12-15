/**
 * @description         : SS2-3. Builds the stable idempotency key for an RMA request: SHA-256 (64 hex chars,
 *                        fits ReturnOrder.Submission_Key__c) of the order summary and its sorted
 *                        line / quantity / reason triples. The same request always gives the same key,
 *                        whatever order the lines arrive in.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public inherited sharing class RmaSubmissionKey {
    /**
     * @description One requested return line.
     */
    public class Line {
        public String orderItemSummaryId;
        public Decimal quantity;
        public String reason;

        /**
         * @description Constructor.
         * @param orderItemSummaryId the OrderItemSummary being returned
         * @param quantity the quantity requested
         * @param reason the return reason
         */
        public Line(String orderItemSummaryId, Decimal quantity, String reason) {
            this.orderItemSummaryId = orderItemSummaryId;
            this.quantity = quantity;
            this.reason = reason;
        }
    }

    /**
     * @description Computes the key.
     * @param orderSummaryId the OrderSummary the return is against
     * @param lines the requested lines
     * @return 64-character lowercase hex SHA-256
     */
    public static String compute(String orderSummaryId, List<Line> lines) {
        if (String.isBlank(orderSummaryId) || lines == null || lines.isEmpty()) {
            throw new IllegalArgumentException('An order summary and at least one line are required.');
        }
        List<String> parts = new List<String>();
        for (Line line : lines) {
            // e.g. "1oiXX0000000001:2:Damaged". Ids are normalised to 18 characters so 15/18 forms match.
            String lineId = line.orderItemSummaryId;
            try {
                lineId = Id.valueOf(lineId);
            } catch (Exception ignore) {
                // Keep the raw value: tests and non-Id keys still hash consistently.
            }
            String qty = line.quantity == null ? '0' : line.quantity.stripTrailingZeros().toPlainString();
            parts.add(lineId + ':' + qty + ':' + (line.reason == null ? '' : line.reason.trim()));
        }
        parts.sort();
        String normalizedSummaryId = orderSummaryId;
        try {
            normalizedSummaryId = Id.valueOf(orderSummaryId);
        } catch (Exception ignore) {
            // Keep the raw value.
        }
        String payload = normalizedSummaryId + '|' + String.join(parts, ',');
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(payload)));
    }
}
