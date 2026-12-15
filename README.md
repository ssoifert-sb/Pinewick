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

## SS2-4 Approve high-value returns and fee exceptions

Builds on SS2-3 and shares its ReturnOrder lifecycle. There is no separate request record.

```
RMA_Return: … Register RMA Submission → Evaluate Return Approval
  ├─ full order total (OrderSummary.GrandTotalAmount) ≤ $2,000 and no "Fee Required" reason
  │     → Status = Approved → SS2-3 requests the RMA
  └─ total > $2,000, or any line with reason "Fee Required"
        → Requires_Approval__c, Approval_Status__c = Pending, submitted to approval process "Return_Approval"
           → work item in the "Return Approvers" queue (Gabe)
              ├─ Approve + comment → Approval_Status__c = Approved, Status = Approved → SS2-3 requests the RMA
              └─ Reject + comment  → Approval_Status__c = Rejected, Status = Canceled
           The comment is required for both decisions (ReturnOrderTrigger) and copied to
           Approval_Decision_Reason__c. The buyer is emailed the outcome.
```

| Type | Items |
|---|---|
| Fields | ReturnOrder: `Approval_Status__c`, `Approval_Decision_Reason__c`, `Requires_Approval__c`, `Approval_Trigger_Reason__c`, `Order_Total_For_Approval__c`; settings: `Approval_Threshold__c` (2000), `Fee_Required_Reason__c` ("Fee Required") |
| Approval | `ReturnOrder.Return_Approval` approval process, field updates in `workflows/ReturnOrder.workflow-meta.xml`, queue `Return_Approvers` |
| Guards | Validation rules: `Approval_Decision_Requires_Permission`, `Approved_Status_Requires_Approval` (ReturnOrder), `Fee_Line_Override_Requires_Permission` (ReturnOrderLineItem); custom permissions `Approve_Returns`, `Override_Return_Fee` |
| Access | Permission sets `Pinewick_Returns_Approver` (Gabe only) and `Pinewick_Returns_Buyer` (storefront read access) |
| Apex | `ReturnApprovalService`, `ReturnApprovalEvaluateAction` (flow action "Evaluate Return Approval"), `ReturnApprovalTest`; `ReturnOrderTrigger` now also calls the approval service |
| LWC | `returnRequestStatus`: buyer status card for LWR / record pages (approval, RMA number, label or drop-off) |

### Setup after deploy
1. Create or confirm Gabe's user. Add him to the `Return Approvers` queue and assign `Pinewick_Returns_Approver`. Do not assign it to branch staff.
2. Assign `Pinewick_Returns_Buyer` to storefront buyers and add `returnRequestStatus` to the LWR return detail page.
3. Add "Fee Required" as a `ReturnOrderLineItem.ReasonForReturn` value, if Pinewick confirms that is the reason code.

### RMA_Return wiring (addition to SS2-3's)
After **Register RMA Submission** (when it returns no error), call **Evaluate Return Approval** with the ReturnOrder Id. Show "Waiting for approval" plus the reason when `Requires Approval` is true, otherwise "Requested".

### Open questions
- **Threshold basis:** currently `OrderSummary.GrandTotalAmount`, i.e. the full order with tax, delivery and fees. Confirm "including all components" means this and not, for example, the kit components or the returned amount.
- **Fee Required:** the reason value isn't in the org's `ReasonForReturn` picklist today. Confirm the code, and how fee exceptions below the threshold should work (comment on the ticket).
- **Gabe's user:** no such user exists in the dev org. Routing uses the `Return_Approvers` queue, so no username is hard-coded.
- **Platform support not verified:** approval processes and workflow field updates on ReturnOrder. The org shows ProcessInstance and ApprovalWorkItem relationships on ReturnOrder; the validation deploy will confirm.
- **Fee lines:** deleting a fee line isn't blocked (validation rules can't stop deletes). Remove delete access from branch staff profiles.
