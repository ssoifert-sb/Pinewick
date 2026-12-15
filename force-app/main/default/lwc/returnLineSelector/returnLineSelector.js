/**
 * SS2-5: pick shipped lines and quantities to return from order history (LWR store, RMA_Return flow screen).
 * - Ineligible lines are grayed out with the reason (cut-to-length, hose, special order, window ended, ...).
 * - "Select all eligible" checks every eligible line at its maximum quantity; lines can then be removed or edited.
 * - Reasons are limited to Wrong Item Shipped, Damaged in Transit and Fee Required; defective goods get a
 *   warranty-claim link instead. Safety gear and power tools ask for condition.
 * The server re-validates everything (Validate Return Selection), so this UI is a convenience, not the gate.
 */
import { LightningElement, api } from 'lwc';
import { FlowAttributeChangeEvent } from 'lightning/flowSupport';
import getReturnOptions from '@salesforce/apex/ReturnSelectionController.getReturnOptions';

const CONDITIONS = [
    { label: 'New, unopened', value: 'New' },
    { label: 'Opened', value: 'Opened' },
    { label: 'Used', value: 'Used' }
];

export default class ReturnLineSelector extends LightningElement {
    @api orderSummaryId;
    /** Output for the flow: JSON array of {fulfillmentOrderLineItemId, quantity, reasonCode, condition}. */
    @api selectionJson;

    rows = [];
    reasonOptions = [];
    warrantyClaimUrl;
    loading = true;
    loadError;
    conditionOptions = CONDITIONS;

    connectedCallback() {
        this.load();
    }

    async load() {
        this.loading = true;
        try {
            const options = await getReturnOptions({ orderSummaryId: this.orderSummaryId });
            this.reasonOptions = options.reasons;
            // SS2-6: open the warranty form with this order preloaded.
            this.warrantyClaimUrl = options.warrantyClaimUrl
                ? `${options.warrantyClaimUrl}${options.warrantyClaimUrl.includes('?') ? '&' : '?'}orderSummaryId=${this.orderSummaryId}`
                : null;
            this.rows = options.lines.map((line) => ({
                ...line,
                key: line.fulfillmentOrderLineItemId,
                eligible: line.verdict.eligible,
                disabled: !line.verdict.eligible,
                ineligibleReason: line.verdict.reason,
                maxQuantity: line.verdict.maxQuantity,
                needsCondition: line.verdict.needsCondition,
                returnBy: line.verdict.returnBy,
                selected: false,
                quantity: line.verdict.maxQuantity,
                reasonCode: null,
                condition: null,
                rowClass: line.verdict.eligible ? 'slds-hint-parent' : 'slds-hint-parent ineligible'
            }));
        } catch (error) {
            this.loadError = (error && error.body && error.body.message) || 'We could not load this order.';
        } finally {
            this.loading = false;
        }
    }

    get hasRows() {
        return this.rows.length > 0;
    }
    get noEligible() {
        return !this.rows.some((row) => row.eligible);
    }
    get selectedCount() {
        return this.rows.filter((row) => row.selected).length;
    }

    handleSelectAll() {
        this.rows = this.rows.map((row) => (row.eligible ? { ...row, selected: true, quantity: row.maxQuantity } : row));
        this.publish();
    }

    handleClearAll() {
        this.rows = this.rows.map((row) => ({ ...row, selected: false }));
        this.publish();
    }

    handleToggle(event) {
        this.update(event.target.dataset.key, { selected: event.target.checked });
    }

    handleQuantity(event) {
        this.update(event.target.dataset.key, { quantity: Number(event.target.value) });
    }

    handleReason(event) {
        this.update(event.target.dataset.key, { reasonCode: event.detail.value });
    }

    handleCondition(event) {
        this.update(event.target.dataset.key, { condition: event.detail.value });
    }

    update(key, changes) {
        this.rows = this.rows.map((row) => (row.key === key ? { ...row, ...changes } : row));
        this.publish();
    }

    publish() {
        const selection = this.rows
            .filter((row) => row.selected)
            .map((row) => ({
                fulfillmentOrderLineItemId: row.fulfillmentOrderLineItemId,
                quantity: row.quantity,
                reasonCode: row.reasonCode,
                condition: row.needsCondition ? row.condition : null
            }));
        this.selectionJson = JSON.stringify(selection);
        this.dispatchEvent(new FlowAttributeChangeEvent('selectionJson', this.selectionJson));
    }

    /** Flow screen validation: called when the buyer clicks Next. */
    @api
    validate() {
        const selected = this.rows.filter((row) => row.selected);
        if (selected.length === 0) {
            return { isValid: false, errorMessage: 'Select at least one item to return.' };
        }
        const inputsValid = [...this.template.querySelectorAll('lightning-input, lightning-combobox')].reduce(
            (valid, input) => input.reportValidity() && valid,
            true
        );
        const blocked = selected.find(
            (row) =>
                !row.reasonCode ||
                !row.quantity ||
                row.quantity < 1 ||
                row.quantity > row.maxQuantity ||
                (row.needsCondition && !row.condition)
        );
        if (!inputsValid || blocked) {
            return { isValid: false, errorMessage: 'Check the quantity, reason and condition for each selected item.' };
        }
        return { isValid: true };
    }
}
