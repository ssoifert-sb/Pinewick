/**
 * SS2-6: buyer warranty-claim intake on the LWR store (/warranty-claim?orderSummaryId=...&lineId=...).
 * Serial and in-service date are required. A shipped serial is offered only when the server says the
 * shipment serial feed is proven for that product; the buyer can always type a different one.
 * After submit: confirmation with the claim number, and photo/evidence upload as Salesforce Files on the Case.
 */
import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import getClaimContext from '@salesforce/apex/WarrantyClaimController.getClaimContext';
import submitClaim from '@salesforce/apex/WarrantyClaimController.submitClaim';

const ENTER_OWN = '__enter__';

export default class WarrantyClaimForm extends LightningElement {
    /** Optional when placed on a page that already knows the order. */
    @api orderSummaryId;
    lineId;

    context;
    lines = [];
    selectedLineId;
    productModel = '';
    serialChoice;
    serialNumber = '';
    purchaseDate;
    inServiceDate;
    failureDescription = '';

    loading = false;
    submitting = false;
    error;
    result;

    acceptedFormats = ['.jpg', '.jpeg', '.png', '.heic', '.pdf'];

    @wire(CurrentPageReference)
    setPageReference(pageRef) {
        const state = (pageRef && pageRef.state) || {};
        if (!this.orderSummaryId && state.orderSummaryId) {
            this.orderSummaryId = state.orderSummaryId;
        }
        if (state.lineId) {
            this.lineId = state.lineId;
        }
        this.load();
    }

    async load() {
        if (!this.orderSummaryId || this.context) {
            return;
        }
        this.loading = true;
        try {
            this.context = await getClaimContext({ orderSummaryId: this.orderSummaryId });
            this.lines = this.context.lines;
            this.purchaseDate = this.context.purchaseDate;
            if (this.lineId && this.lines.some((l) => l.fulfillmentOrderLineItemId === this.lineId)) {
                this.selectLine(this.lineId);
            }
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'We could not load this order.';
        } finally {
            this.loading = false;
        }
    }

    get hasLines() {
        return this.lines.length > 0;
    }
    get lineOptions() {
        return this.lines.map((l) => ({ label: l.sku ? `${l.productName} (${l.sku})` : l.productName, value: l.fulfillmentOrderLineItemId }));
    }
    get selectedLine() {
        return this.lines.find((l) => l.fulfillmentOrderLineItemId === this.selectedLineId);
    }
    get serialOptions() {
        const line = this.selectedLine;
        if (!line || !line.serialOptions || line.serialOptions.length === 0) {
            return null;
        }
        return [...line.serialOptions.map((s) => ({ label: s, value: s })), { label: 'Enter a different serial', value: ENTER_OWN }];
    }
    get showSerialInput() {
        return !this.serialOptions || this.serialChoice === ENTER_OWN;
    }
    get submitDisabled() {
        return this.submitting;
    }

    handleLine(event) {
        this.selectLine(event.detail.value);
    }
    selectLine(lineId) {
        this.selectedLineId = lineId;
        const line = this.selectedLine;
        this.productModel = line ? (line.sku ? `${line.productName} (${line.sku})` : line.productName) : '';
        this.serialChoice = null;
        this.serialNumber = '';
    }
    handleSerialChoice(event) {
        this.serialChoice = event.detail.value;
        this.serialNumber = this.serialChoice === ENTER_OWN ? '' : this.serialChoice;
    }
    handleChange(event) {
        this[event.target.name] = event.target.value;
    }

    async handleSubmit() {
        const inputs = [...this.template.querySelectorAll('lightning-input, lightning-textarea, lightning-combobox')];
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid) {
            return;
        }
        this.submitting = true;
        this.error = undefined;
        try {
            const line = this.selectedLine;
            this.result = await submitClaim({
                input: {
                    orderSummaryId: this.orderSummaryId || null,
                    fulfillmentOrderLineItemId: line ? line.fulfillmentOrderLineItemId : null,
                    productId: line ? line.productId : null,
                    productModel: this.productModel,
                    serialNumber: this.serialNumber,
                    purchaseDate: this.purchaseDate || null,
                    inServiceDate: this.inServiceDate,
                    failureDescription: this.failureDescription
                }
            });
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'We could not submit your claim. Please try again.';
        } finally {
            this.submitting = false;
        }
    }

    handleUploadFinished(event) {
        this.uploadedCount = (this.uploadedCount || 0) + event.detail.files.length;
    }
    uploadedCount = 0;
    get hasUploads() {
        return this.uploadedCount > 0;
    }
}
