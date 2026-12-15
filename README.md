# Pinewick

## SS2-3 Issue an RMA and provide return instructions

How a request moves:

```
RMA_Return (screen flow)
  ├─ Check RMA Submission            → duplicate? show the existing request and stop
  ├─ createReturnOrder (standard OMS action, unchanged)
  └─ Register RMA Submission         → Submission_Key__c, RMA status "Requested",
                                       Return_Method__c, Dropoff_Location__c
ReturnOrder reaches Status = Approved (SS2-4, or directly when no approval is needed)
  └─ ReturnOrderTrigger              → RMA status "Pending", enqueue RmaSubmissionQueueable
RmaSubmissionQueueable (async, the ERP can take ~20 s)
  ├─ ERP RMA callout                 → ERP_RMA_Number__c, "Succeeded" / "Failed"
  ├─ Carrier label (non-Hazmat only) → Carrier_Label_URL__c, Carrier_Tracking_Number__c
  └─ RmaNotificationService          → buyer email (RMA + label or drop-off instructions);
                                       Hazmat: branch email (Location.Email) + Case in
                                       "Branch Drop-off Returns" queue
```

Create_CO (closed-return credit memo and refund) and Return_Item are not touched. Only ReturnOrders
registered by RMA_Return (RMA status Requested) are sent to the ERP.

### What is in source

| Type | Items |
|---|---|
| Fields | ReturnOrder: `RMA_Submission_Status__c`, `ERP_RMA_Number__c`, `Submission_Key__c` (unique), `Dropoff_Location__c`, `Return_Method__c`, `Carrier_Label_URL__c`, `Carrier_Tracking_Number__c`, `RMA_Submission_Error__c`, `RMA_Instructions_Sent__c`; Product2: `Hazmat__c`; Account: `Home_Branch__c` |
| Settings | `Pinewick_RMA_Setting__mdt` + `Default` record (Named Credential names, paths, queue, approved status, drop-off window, timeout) |
| Queue | `Branch_Dropoff_Returns` (Case) |
| Apex | `RmaSubmissionCheckAction`, `RmaSubmissionRegisterAction` (flow actions, category "Pinewick Returns"), `ReturnOrderTriggerHandler` + `ReturnOrderTrigger`, `RmaSubmissionQueueable`, `ErpRmaClient`, `CarrierLabelClient`, `RmaReturnMethodService`, `RmaNotificationService`, `RmaSubmissionKey`, `RmaSettings`, `RmaConstants`, `RmaSubmissionTest` |

### Setup after deploy (per org, not in source)

1. Named Credentials `Pinewick_ERP` and `Pinewick_Carrier` (with External Credentials) pointing at
   the ERP RMA and carrier label endpoints. Secrets and URLs stay out of the repo.
2. Grant the buyer and staff permission sets read access to the new ReturnOrder fields, and access
   to the External Credential principals for the user context that runs the Queueable.
3. Add members to the `Branch Drop-off Returns` queue. Set `Email` on each branch Location.
4. Populate `Account.Home_Branch__c` and `Product2.Hazmat__c`.

### RMA_Return flow wiring (manual; the flow is not in this repo yet)

1. Before `createReturnOrder`: call **Check RMA Submission** with the order summary Id and three
   parallel collections (order item summary Ids, quantities, reasons). If `Is Duplicate`, skip
   creation and show the existing request (`Existing Return Order Id`, `Existing Submission Status`).
2. If any selected product is Hazmat, show only the buyer's home branch as the drop-off choice.
3. After `createReturnOrder`: call **Register RMA Submission** with the new ReturnOrder Id, the
   submission key and the selected branch. Show "Requested" (or the error message) to the buyer.
4. Retrieve the flow into `force-app` (`sf project retrieve start -m Flow:RMA_Return`) so these
   changes are source-controlled.

### Open questions (from the ticket; code isolates each one)

- ERP contract, reason-code and line-number mapping → `ErpRmaClient.buildRequest` / `submit`.
  Placeholders: line number = `OrderItem.OrderItemNumber`, reason = `ReasonForReturn` value,
  response `{"rmaNumber": "..."}`.
- Carrier provider, required fields, label-failure behaviour → `CarrierLabelClient`. On failure the
  RMA still succeeds and the buyer is told the label will follow.
- Authoritative home-branch source and operational queue → `Account.Home_Branch__c`,
  `Branch_Queue__c` setting.
- How SS2-4 marks approval → `Submit_On_Status__c` setting (default `Approved`, a standard
  ReturnOrder.Status value).
- Mixed Hazmat + non-Hazmat returns are routed entirely to branch drop-off. Confirm with Pinewick.
