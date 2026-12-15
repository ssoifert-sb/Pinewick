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
| Fields | ReturnOrder: `Approval_Status__c`, `Approval_Decision_Reason__c`, `Requires_Approval__c`, `Approval_Trigger_Reason__c`, `Order_Total_For_Approval__c`; settings: `Approval_Threshold__c` (2000), `Fee_Required_Reason__c` (`FEE_REQUIRED`) |
| Approval | `ReturnOrder.Return_Approval` approval process, field updates in `workflows/ReturnOrder.workflow-meta.xml`, queue `Return_Approvers` |
| Guards | Validation rules: `Approval_Decision_Requires_Permission`, `Approved_Status_Requires_Approval` (ReturnOrder), `Fee_Line_Override_Requires_Permission` (ReturnOrderLineItem); `ReturnOrderLineItemTrigger` + `ReturnFeeLineGuard` block deleting fee lines; custom permissions `Approve_Returns`, `Override_Return_Fee` |
| Access | Permission sets `Pinewick_Returns_Approver` (Gabe only) and `Pinewick_Returns_Buyer` (storefront read access) |
| Apex | `ReturnApprovalService`, `ReturnApprovalEvaluateAction` (flow action "Evaluate Return Approval"), `ReturnApprovalTest`; `ReturnOrderTrigger` now also calls the approval service |
| LWC | `returnRequestStatus`: buyer status card for LWR / record pages (approval, RMA number, label or drop-off) |

### Setup after deploy
1. Create or confirm Gabe's user. Add him to the `Return Approvers` queue and assign `Pinewick_Returns_Approver`. Do not assign it to branch staff.
2. Assign `Pinewick_Returns_Buyer` to storefront buyers and add `returnRequestStatus` to the LWR return detail page.
3. Add API value `FEE_REQUIRED` (label "Fee Required", per SS2-2/SS2-5) to `ReturnOrderLineItem.ReasonForReturn` (in source: `standardValueSets/ReturnOrderLineItemReasonForReturn`, which keeps the eight existing values and their Damaged default).

### RMA_Return wiring (addition to SS2-3's)
After **Register RMA Submission** (when it returns no error), call **Evaluate Return Approval** with the ReturnOrder Id. Show "Waiting for approval" plus the reason when `Requires Approval` is true, otherwise "Requested".

### Decisions (12-15)
- **Threshold basis:** confirmed as `OrderSummary.GrandTotalAmount`, the full order with tax, delivery and fees.
- **Fee Required:** added as a ReasonForReturn value. Fee exceptions below the threshold still route to Gabe.
- **Platform support:** approval process and workflow field updates on ReturnOrder are accepted on the validation deploy's result.
- **Fee lines:** deletes are now blocked for anyone without `Override_Return_Fee`, whatever their profile.

### Still open
- **Gabe's user:** no such user exists in the dev org. Routing uses the `Return_Approvers` queue, so no username is hard-coded.

## SS2-5 Start a return from order history

The buyer picks shipped lines, quantities and reasons in the LWR store, in the `returnLineSelector` screen of `RMA_Return`. Standard Commerce order history provides the order context and stays as it is.

```
RMA_Return
  1. returnLineSelector (screen)        → selectionJson
  2. Validate Return Selection          → server re-checks; parallel collections:
                                          orderItemSummaryIds, fulfillmentOrderLineItemIds, quantities, reasons, conditions
  3. Check RMA Submission (SS2-3)       → duplicate guard
  4. createReturnOrder (standard OMS)   → one ReturnOrderLineItemInput per selected line
  5. Stamp Return Line Details          → ReturnOrderLineItem.Fulfillment_Order_Line_Item__c + Return_Condition__c
  6. Register RMA Submission (SS2-3) → Evaluate Return Approval (SS2-4)
```

### Rules (`ReturnEligibilityRules`, applied per shipped line)
- **Return window:** counted from `FulfillmentOrderLineItem.Ship_Date__c`. It's 30 days, or 90 days when `OrderSummary.Blanket_Release__c` is set; both values live in the settings record. A line with no ship date isn't returnable yet.
- **Never returnable:** `Product2.Return_Category__c` CTL, Hose and SPO lines are shown grayed out with the reason, so the buyer never reaches a fee screen for them.
- **Condition-dependent:** Safety Gear asks for its condition and can't be returned once opened (or used). Power Tool asks too and can't be returned once used.
- **Hazmat, not excluded:** CHM is returnable and is treated as Hazmat, so SS2-3 routes it to home-branch drop-off.
- **Quantity cap:** shipped on this line, minus open (not canceled) returns already linked to it, and never more than `OrderItemSummary.QuantityAvailableToReturn`. Partial returns are allowed.
- **Reasons:** Wrong Item Shipped (`Wrong Item`), Damaged in Transit (`Damaged`) and Fee Required (`FEE_REQUIRED`) only. Defective products get a warranty-claim link (`Warranty_Claim_URL__c`) instead of a reason.

### Metadata
- **Fields:**
  - FulfillmentOrderLineItem: `Ship_Date__c`, `ERP_Line_Number__c`
  - ReturnOrderLineItem: `Fulfillment_Order_Line_Item__c`, `Return_Condition__c`
  - Product2: `Return_Category__c`
  - Order and OrderSummary: `Blanket_Release__c`
- **Settings:** `Standard_Window_Days__c` (30), `Blanket_Window_Days__c` (90), `Warranty_Claim_URL__c`
- **Apex:** `ReturnEligibilityRules`, `ReturnEligibilityService`, `ReturnSelectionController`, `ReturnSelectionValidateAction`, `ReturnLineDetailsStampAction`, `ReturnEligibilityTest`. `RmaReturnMethodService` now treats CHM as Hazmat.
- **LWC:** `returnLineSelector` (flow screen)
- **Access:** the buyer permission set gets read access to the new fields.

### Depends on / open
- **SS2-2 (not built yet):** owns the Fee Required 15% line fee, `Account.Restocking_Fee_Pct__c` and the fee preview. This screen only records the reason.
- **Ship date and ERP line number:** need the ERP shipment event to populate `Ship_Date__c` / `ERP_Line_Number__c`. Which event is authoritative is still open.
- **Blanket releases:** need `Order.Blanket_Release__c` set at order intake; Order Management copies it to the OrderSummary.
- **Product categories:** need `Return_Category__c` populated on the catalog. Which current catalog values identify hose, safety gear and power tools is still open.
- **Warranty link:** `/contactsupport` stands in until SS2-6 delivers warranty intake.
- **Same order line on two shipments:** this produces two `createReturnOrder` inputs for the same OrderItemSummary. Confirm OMS accepts that in the validation run.
- **Not covered by tests:** an integration test over real OrderSummary / FulfillmentOrder data needs `SeeAllData` or OMS test data and isn't included yet. The rules themselves are fully unit-tested.

## SS2-6 Submit a warranty claim from the storefront

The buyer opens `/warranty-claim`, either from SS2-5's "Product defective?" link, which preloads the order, or directly.

```
warrantyClaimForm (LWR page)
  ├─ order context: shipped products from the order (WarrantyClaimController.getClaimContext)
  ├─ serial: offered from the shipment ONLY if
  │     Pinewick_RMA_Setting__mdt.Serial_Prefill_Enabled__c AND Product2.Serial_Prefill_Proven__c
  │     AND FulfillmentOrderLineItem.Shipped_Serial_Numbers__c has values
  │   otherwise (or "Enter a different serial") the buyer types it
  ├─ required: product/model, serial number, in-service date, issue description
  ├─ submit → Case (Type "Warranty Claim", Origin Web) in the "Warranty Claims" queue → confirmation + claim number
  └─ photos/evidence → lightning-file-upload onto the Case as Salesforce Files
warrantyClaimList (LWR page): the buyer's claims with buyer-safe status (Submitted / In review / Closed)
```

### Metadata
- **Case fields:** `Warranty_Serial_Number__c`, `Purchase_Date__c`, `In_Service_Date__c`, `Failure_Description__c`, `Product_Model__c`, `Order_Summary__c`, `Fulfillment_Order_Line_Item__c`, `Serial_Source__c`. The standard `ProductId` is also set.
- **Other fields:** `FulfillmentOrderLineItem.Shipped_Serial_Numbers__c`, `Product2.Serial_Prefill_Proven__c`
- **Picklist value:** "Warranty Claim" added to the `CaseType` standard value set, keeping the five existing values.
- **Validation rules:** `Warranty_Claim_Required_Fields` (serial and in-service date required for every channel) and `Warranty_Claim_Date_Order`.
- **Queue:** `Warranty_Claims` (Case).
- **Settings:** `Serial_Prefill_Enabled__c` (off), `Warranty_Queue__c`, `Warranty_Case_Type__c`. `Warranty_Claim_URL__c` is now `/warranty-claim`.
- **Apex:** `WarrantyClaimService`, `WarrantyClaimController`, `WarrantyClaimTest`
- **LWC:** `warrantyClaimForm`, `warrantyClaimList`. `returnLineSelector` now links to the form with the order.
- **Access:** the buyer permission set gets the new Case fields.

### Setup
1. Create the LWR pages `/warranty-claim` (warrantyClaimForm) and "My warranty claims" (warrantyClaimList).
2. Add members to the Warranty Claims queue.
3. Give buyers read access to their own Cases (a sharing set on Contact), so they can upload evidence and see status.
4. Turn on `Serial_Prefill_Enabled__c` and `Serial_Prefill_Proven__c` per product only after the ERP serial feed is proven.

### Open
- Warranty period, proof-of-purchase and product eligibility rules. No eligibility is enforced yet beyond the required fields and dates.
- Which outcomes require a physical return.
- The final buyer status model and warranty-team routing (align with SS2-8 / PIN-6).
- Whether `lightning-file-upload` works on the Pinewick LWR site for buyer users, and the evidence size limits.
- The ERP shipment-serial integration that populates `Shipped_Serial_Numbers__c`.

## SS2-7 Track return status and receive updates

Buyer-facing lifecycle on the shared ReturnOrder: `Return_Receipt_Status__c` moves Requested → RMA Issued → In Transit → Received → Credited.

```
SS2-3 registers the return       → Requested     (trigger, from RMA_Submission_Status__c)
SS2-3 stores ERP_RMA_Number__c   → RMA Issued    (trigger; SS2-3's RMA + instructions email is this step's email)
ERP status data only:
  POST /services/apexrest/pinewick/return-status   (middleware: status-query rows or nightly credit-memo file)
  ReturnStatusPoller (optional scheduled pull via ErpReturnStatusClient, off by default)
      → ReturnLifecycleService.applyErpUpdates → In Transit / Received / Credited (+ credit memo number and amount)
Each actual transition to In Transit, Received or Credited → one buyer email
returnRequestStatus (LWR) shows the timeline, the RMA number, and the credit memo number and amount once credited
```

### Rules (`ReturnLifecycle`)
- **Forward only:** an older event (by `eventTime` against `Last_ERP_Status_At__c`) or a lower-ranked status never moves a return back. Events in one batch are applied oldest first.
- **Credited:** only with a credit memo number AND amount. Otherwise the last confirmed status stays (for example Received while nightly credit posting is pending). The `Credited_Requires_Credit_Memo` validation rule enforces this for every channel.
- **The RMA-creation response never sets Received or Credited.**
- **ERP codes:** `RMA_ISSUED`, `IN_TRANSIT`/`SHIPPED`, `RECEIVED`/`PARTIALLY_RECEIVED`, `CREDITED`/`CREDIT_MEMO_POSTED`. Unknown codes are ignored and reported back to the caller.

### Metadata
- **ReturnOrder fields:** `Return_Receipt_Status__c`, `Credit_Memo_Number__c`, `Credit_Memo_Amount__c`, `Last_ERP_Status_At__c`. `ERP_RMA_Number__c` is now an External ID, so status rows match by RMA number.
- **Validation rule:** `Credited_Requires_Credit_Memo`
- **Settings:** `Status_Poll_Enabled__c` (off), `ERP_Status_Path__c` (`/rma/status`)
- **Apex:** `ReturnLifecycle`, `ReturnLifecycleService`, `ReturnStatusRestResource`, `ReturnStatusPoller`, `ErpReturnStatusClient`, `ReturnLifecycleTest`. `ReturnOrderTrigger` now also derives the status and sends the transition emails.
- **LWC:** `returnRequestStatus` gains the timeline and credit memo display.
- **Access:**
  - `Pinewick_Returns_Integration` (new): for the middleware user; endpoint access plus edit on the lifecycle fields.
  - Buyer permission set: read access to the new fields.

### Open
- **Status query:** cadence and retry policy. If polling is chosen, schedule `ReturnStatusPoller`; it handles 200 open returns per run.
- **Partial receipt, rejected lines and per-line credits:** a partial receipt currently maps to Received and the buyer sees one return-level status.
- **Out-of-order events:** the newest event time wins, and the status never moves backward. Confirm with Pinewick.
- **ERP contracts:** the status-query contract and nightly-file schema. Codes and payload live only in `ReturnLifecycle` / `ErpReturnStatusClient`.
- **Legacy `Status__c` (New/Sent/Closed):** the TAC names it, but it doesn't exist in the org, so there's nothing to preserve.

## SS2-8 Prepare and track manufacturer warranty submissions

Builds on SS2-6's warranty Case. Staff work from the `warrantyManufacturerSubmission` component on the Case record page.

```
SS2-6 intake → Case.Manufacturer_Submission_Status__c = Submitted, Warranty_Manufacturer__c from Product2
Staff tool (Case page):
  ├─ manufacturer config (Warranty_Manufacturer__mdt): CSV Email (agreed three) or Staff Managed (all others; also any unknown/inactive)
  ├─ "Missing before sending": configured required fields, evidence file, submission email
  ├─ Send → CSV built from the configured Case field paths, saved on the claim as a file
  │         CSV Email: emailed with every claim file (buyer evidence) attached
  │         Staff Managed: staff submit outside Salesforce; this only records it
  │       → Sent to Manufacturer + Sent_To_Manufacturer_At__c
  └─ Record decision: Repair / Replace / Deny + internal notes → Decision Recorded
Buyer (warrantyClaimList): Submitted → Sent to Manufacturer → Decision Recorded, plus the decision (never the notes)
```

No manufacturer portal integrations.

### Metadata
- **Case fields:** `Manufacturer_Submission_Status__c`, `Manufacturer_Decision__c`, `Manufacturer_Decision_Notes__c`, `Warranty_Manufacturer__c`, `Sent_To_Manufacturer_At__c`, `Manufacturer_Decision_At__c`
- **Product2:** `Warranty_Manufacturer__c`
- **Validation rules:** `Manufacturer_Decision_Complete` (a decision needs its value and notes) and `Manufacturer_Decision_After_Sent`.
- **Custom metadata type `Warranty_Manufacturer__mdt`:** Submission Method, Submission Email, CSV Columns (`Header=Field.Path` list), Required Fields, Evidence Required, Active, Acknowledgement Notes. Ships with one inactive `Template_CSV` record.
- **Apex:** `WarrantySubmissionService`, `WarrantySubmissionController`, `WarrantySubmissionTest`. `WarrantyClaimService` now sets Submitted and the manufacturer at intake, and the buyer status uses manufacturer progress.
- **LWC:** `warrantyManufacturerSubmission` (staff, Case record page). `warrantyClaimList` now shows the decision.
- **Access:**
  - `Pinewick_Warranty_Specialist` (new): for warranty staff.
  - Buyer permission set: read access to status and decision.

### Setup
1. Copy `Template_CSV` once for each of the agreed three manufacturers: set the address, columns, required fields and evidence rule, then activate it.
2. Set `Product2.Warranty_Manufacturer__c` to the matching record's DeveloperName.
3. Add `warrantyManufacturerSubmission` to the warranty Case page and assign `Pinewick_Warranty_Specialist`.

### Open
- **The three CSV/email manufacturers:** which ones, and their exact columns, evidence, addresses and acknowledgement steps.
- **Buyer status while a decision is pending:** currently "Sent to Manufacturer".

## SS2-9 Manage open returns and warranty claims

One staff workspace: the **Returns and Warranty** Lightning app page (`flexipages/Returns_Warranty_Workspace`, tab `Returns_Warranty_Workspace`). It's built from standard list components only, with no custom dashboard or reporting.

| Card | List view | Shows |
|---|---|---|
| Open Returns by Branch | `ReturnOrder.Open_Returns_By_Branch` | every open return with Branch, Age, lifecycle status, RMA, approval |
| Returns: No Receipt After 10 Days | `ReturnOrder.Returns_No_Receipt_10_Days` | `No_Receipt_Over_10_Days__c`: RMA issued more than 10 days ago and not yet received |
| Returns Awaiting Approval | `ReturnOrder.Returns_Awaiting_Approval` | SS2-4 approvals pending (over $2,000, or Fee Required) with order total and reason |
| Open Warranty Claims | `Case.Open_Warranty_Claims` | warranty Cases with branch, age, manufacturer progress |
| Branch Drop-offs Expected | `Case.Branch_Dropoff_Expected` | Hazmat drop-off Cases; also `Case.Branch_Dropoff_Queue` for the queue itself |

Returns (ReturnOrder) and warranty claims (Case) stay separate records with their own lifecycles. Branch and age come from formula fields on both.

### Hazmat drop-off (AC3)
This builds on SS2-3:
- **Home branch only:** the buyer drops off at their home branch; any-branch drop-off is rejected.
- **Branch email:** the branch gets items, quantities and the expected arrival. The arrival date is the buyer-selected date (new Register input `Expected Drop-off Date`) or, if none, the policy window.
- **Queue Case:** the Case in the Branch Drop-off Returns queue is now `Type = Branch Drop-off` and linked to its return (`Return_Order__c`) and branch (`Branch_Location__c`).

### Metadata
- **ReturnOrder fields:** `RMA_Issued_At__c` (set when the RMA is issued), `Expected_Dropoff_Date__c`, plus formulas `Branch_Name__c`, `Age_Days__c`, `No_Receipt_Over_10_Days__c`.
- **Case fields:** `Return_Order__c`, `Branch_Location__c`, plus formulas `Branch_Name__c`, `Age_Days__c`.
- **Picklist value:** "Branch Drop-off" added to the CaseType value set.
- **List views:** 6 (above). Also the app page and its tab.
- **Access:** `Pinewick_Returns_Operations` (new) gives tab and field read access. It doesn't include approval or fee override; those stay in `Pinewick_Returns_Approver`.
- **Tests:** `OperationsWorkspaceTest`

### Open
- **The 10-day clock:** it currently starts at RMA issue (`RMA_Issued_At__c`, falling back to the creation date). Who owns follow-up and escalation is also still open.
- **Closing a drop-off:** currently, branch staff close the drop-off Case once the items arrive. Confirm that, and whether closing should also mark the return Received.
- **Flow input:** the buyer drop-off date picker in `RMA_Return`. The flow passes `Expected Drop-off Date` to Register.
- **To check in validation:** the ReturnOrder list view column names, and the app page template / `filterListCard` properties.
