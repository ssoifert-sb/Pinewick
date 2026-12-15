/**
 * @description         : SS2-3. Carrier return-label adapter, kept apart from the OMS return and refund
 *                        flows. The provider is still open, so the payload is generic. Endpoint and secrets
 *                        come from a Named Credential.
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public virtual inherited sharing class CarrierLabelClient {
    @TestVisible
    private static CarrierLabelClient instance;

    /**
     * @description Returns the client (a test double when one is set).
     * @return CarrierLabelClient
     */
    public static CarrierLabelClient getInstance() {
        if (instance == null) {
            instance = new CarrierLabelClient();
        }
        return instance;
    }

    /**
     * @description Label result.
     */
    public class Response {
        public Boolean success = false;
        public String labelUrl;
        public String trackingNumber;
        public String errorMessage;
    }

    /**
     * @description Requests a prepaid return label. Never throws.
     * @param rmaNumber the ERP RMA number, printed on the label
     * @param record the ReturnOrder loaded by RmaReturnMethodService.load()
     * @return Response
     */
    public virtual Response requestLabel(String rmaNumber, ReturnOrder record) {
        Response result = new Response();
        Pinewick_RMA_Setting__mdt settings = RmaSettings.get();
        Map<String, Object> payload = new Map<String, Object>{
                'reference' => rmaNumber,
                'returnOrderNumber' => record.ReturnOrderNumber,
                'accountId' => record.AccountId
        };
        HttpRequest http = new HttpRequest();
        http.setEndpoint('callout:' + settings.Carrier_Named_Credential__c + settings.Carrier_Label_Path__c);
        http.setMethod('POST');
        http.setTimeout(RmaSettings.timeoutMs());
        http.setHeader('Content-Type', 'application/json');
        http.setBody(JSON.serialize(payload));
        try {
            HttpResponse response = new Http().send(http);
            if (response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                // Expected body: {"labelUrl":"https://...","trackingNumber":"1Z..."}
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
                result.labelUrl = (String) body.get('labelUrl');
                result.trackingNumber = (String) body.get('trackingNumber');
                result.success = String.isNotBlank(result.labelUrl);
                if (!result.success) {
                    result.errorMessage = 'Carrier returned no label URL.';
                }
            } else {
                result.errorMessage = 'Carrier returned HTTP ' + response.getStatusCode();
            }
        } catch (Exception e) {
            result.errorMessage = 'Carrier callout failed: ' + e.getMessage();
        }
        return result;
    }
}
