/**
 * @description         : SS2-7. ERP return-status query adapter. Endpoint and secrets come from the
 *                        Pinewick_ERP Named Credential; the path from settings. Contract still open, so the
 *                        request/response shape lives only here.
 *                        Request:  {"rmaNumbers":["RMA-1001","RMA-1002"]}
 *                        Response: [{"rmaNumber":"RMA-1001","statusCode":"RECEIVED","eventTime":"2026-12-15T14:05:00Z"}, ...]
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
public virtual inherited sharing class ErpReturnStatusClient {
    @TestVisible
    private static ErpReturnStatusClient instance;

    /**
     * @description Returns the client (a test double when one is set).
     * @return ErpReturnStatusClient
     */
    public static ErpReturnStatusClient getInstance() {
        if (instance == null) {
            instance = new ErpReturnStatusClient();
        }
        return instance;
    }

    /**
     * @description Asks the ERP for the current status of these RMAs. Never throws; returns no events on failure.
     * @param rmaNumbers ERP RMA numbers
     * @return status events
     */
    public virtual List<ReturnLifecycle.StatusUpdate> query(List<String> rmaNumbers) {
        Pinewick_RMA_Setting__mdt settings = RmaSettings.get();
        String path = String.isBlank(settings.ERP_Status_Path__c) ? '/rma/status' : settings.ERP_Status_Path__c;
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:' + settings.ERP_Named_Credential__c + path);
        request.setMethod('POST');
        request.setTimeout(RmaSettings.timeoutMs());
        request.setHeader('Content-Type', 'application/json');
        request.setBody(JSON.serialize(new Map<String, Object>{ 'rmaNumbers' => rmaNumbers }));
        try {
            HttpResponse response = new Http().send(request);
            if (response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                return (List<ReturnLifecycle.StatusUpdate>) JSON.deserialize(response.getBody(), List<ReturnLifecycle.StatusUpdate>.class);
            }
            System.debug(LoggingLevel.WARN, 'ERP status query returned HTTP ' + response.getStatusCode());
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'ERP status query failed: ' + e.getMessage());
        }
        return new List<ReturnLifecycle.StatusUpdate>();
    }
}
