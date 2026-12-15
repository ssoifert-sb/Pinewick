/**
 * @description         : SS2-3. ERP RMA adapter. The real contract is still open with Pinewick IT, so the
 *                        payload lives in one place (Request / Response) and the transport is swappable
 *                        for tests. Endpoint and secrets come from a Named Credential, never from source.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public virtual inherited sharing class ErpRmaClient {
    @TestVisible
    private static ErpRmaClient instance;

    /**
     * @description Returns the client (a test double when one is set).
     * @return ErpRmaClient
     */
    public static ErpRmaClient getInstance() {
        if (instance == null) {
            instance = new ErpRmaClient();
        }
        return instance;
    }

    /**
     * @description One returned line.
     */
    public class Line {
        public String erpLineNumber;
        public String sku;
        public Decimal quantity;
        public String reasonCode;
    }

    /**
     * @description The RMA request.
     */
    public class Request {
        public String submissionKey;
        public String orderNumber;
        public String returnOrderNumber;
        public List<Line> lines = new List<Line>();
    }

    /**
     * @description The RMA response. Assumed shape: {"rmaNumber":"RMA-12345","status":"ACCEPTED"}.
     */
    public class Response {
        public Boolean success = false;
        public String rmaNumber;
        public String errorMessage;
    }

    /**
     * @description Builds the request from a ReturnOrder loaded by RmaReturnMethodService.load().
     *              OPEN: ERP line-number and reason-code mapping. For now the ERP line number is
     *              OrderItem.OrderItemNumber and the reason code is the ReasonForReturn picklist value.
     * @param record the ReturnOrder
     * @return Request
     */
    public static Request buildRequest(ReturnOrder record) {
        Request request = new Request();
        request.submissionKey = record.Submission_Key__c;
        request.orderNumber = record.OrderSummary != null && record.OrderSummary.OrderNumber != null
                ? record.OrderSummary.OrderNumber
                : (record.Order == null ? null : record.Order.OrderNumber);
        request.returnOrderNumber = record.ReturnOrderNumber;
        for (ReturnOrderLineItem item : record.ReturnOrderLineItems) {
            if (item.Type != null && item.Type != 'Order Product') {
                // Delivery charges and fees are not physical items for the RMA.
                continue;
            }
            Line line = new Line();
            line.erpLineNumber = item.OrderItem == null ? null : item.OrderItem.OrderItemNumber;
            line.sku = item.Product2 == null ? null : item.Product2.ProductCode;
            line.quantity = item.QuantityReturned;
            line.reasonCode = item.ReasonForReturn;
            request.lines.add(line);
        }
        return request;
    }

    /**
     * @description Sends the RMA request. Never throws: failures come back as success=false.
     * @param request the request
     * @return Response
     */
    public virtual Response submit(Request request) {
        Response result = new Response();
        Pinewick_RMA_Setting__mdt settings = RmaSettings.get();
        HttpRequest http = new HttpRequest();
        http.setEndpoint('callout:' + settings.ERP_Named_Credential__c + settings.ERP_RMA_Path__c);
        http.setMethod('POST');
        http.setTimeout(RmaSettings.timeoutMs());
        http.setHeader('Content-Type', 'application/json');
        // Lets the ERP de-duplicate too, if it supports it.
        http.setHeader('Idempotency-Key', request.submissionKey);
        http.setBody(JSON.serialize(request, true));
        try {
            HttpResponse response = new Http().send(http);
            Integer code = response.getStatusCode();
            if (code >= 200 && code < 300) {
                // Expected body: {"rmaNumber":"RMA-12345","status":"ACCEPTED"}
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                result.rmaNumber = (String) body.get('rmaNumber');
                result.success = String.isNotBlank(result.rmaNumber);
                if (!result.success) {
                    result.errorMessage = 'ERP accepted the request but returned no RMA number.';
                }
            } else {
                result.errorMessage = 'ERP returned HTTP ' + code + ': ' + String.valueOf(response.getBody()).left(1000);
            }
        } catch (Exception e) {
            result.errorMessage = 'ERP callout failed: ' + e.getMessage();
        }
        return result;
    }
}
