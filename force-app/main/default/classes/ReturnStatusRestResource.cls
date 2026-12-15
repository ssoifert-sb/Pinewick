/**
 * @description         : SS2-7. Inbound endpoint for ERP return status: the middleware posts rows from the ERP
 *                        status query or the nightly credit-memo file. Runs as the integration user
 *                        (Pinewick_Returns_Integration permission set).
 *                        POST /services/apexrest/pinewick/return-status
 *                        [{"rmaNumber":"RMA-1001","statusCode":"RECEIVED","eventTime":"2026-12-15T14:05:00Z"},
 *                         {"rmaNumber":"RMA-1001","statusCode":"CREDITED","eventTime":"2026-12-16T02:00:00Z",
 *                          "creditMemoNumber":"CM-778","creditMemoAmount":412.50}]
 * @author              : Shane Soifert
 * @last modified on    : 12-15-2026
 * @last modified by    : Shane Soifert
 */
@RestResource(UrlMapping='/pinewick/return-status')
global with sharing class ReturnStatusRestResource {
    /**
     * @description Applies the posted events and returns one result per row.
     */
    @HttpPost
    global static void post() {
        RestResponse response = RestContext.response;
        response.addHeader('Content-Type', 'application/json');
        List<ReturnLifecycle.StatusUpdate> events;
        try {
            events = (List<ReturnLifecycle.StatusUpdate>) JSON.deserialize(
                    RestContext.request.requestBody.toString(), List<ReturnLifecycle.StatusUpdate>.class);
        } catch (Exception e) {
            response.statusCode = 400;
            response.responseBody = Blob.valueOf(JSON.serialize(new Map<String, String>{ 'error' => 'Body must be a JSON array of status events.' }));
            return;
        }
        if (events == null || events.size() > 2000) {
            response.statusCode = 400;
            response.responseBody = Blob.valueOf(JSON.serialize(new Map<String, String>{ 'error' => 'Send 1 to 2000 events per request.' }));
            return;
        }
        response.statusCode = 200;
        response.responseBody = Blob.valueOf(JSON.serialize(ReturnLifecycleService.applyErpUpdates(events)));
    }
}
