/**
 * SS2-8: staff tool on the warranty Case. Shows the manufacturer's submission method and what is missing,
 * sends the CSV + evidence (CSV Email) or marks it sent (Staff Managed), and records Repair / Replace / Deny.
 */
import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getState from '@salesforce/apex/WarrantySubmissionController.getState';
import send from '@salesforce/apex/WarrantySubmissionController.send';
import recordDecision from '@salesforce/apex/WarrantySubmissionController.recordDecision';

export default class WarrantyManufacturerSubmission extends LightningElement {
    @api recordId;
    state;
    error;
    busy = false;
    decision;
    notes = '';
    decisionOptions = [
        { label: 'Repair', value: 'Repair' },
        { label: 'Replace', value: 'Replace' },
        { label: 'Deny', value: 'Deny' }
    ];

    connectedCallback() {
        this.refresh();
    }

    async refresh() {
        try {
            this.state = await getState({ caseId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'Could not load the submission.';
        }
    }

    get isCsvEmail() {
        return this.state && this.state.method === 'CSV Email';
    }
    get sendLabel() {
        return this.isCsvEmail ? 'Send CSV and evidence to manufacturer' : 'Mark sent to manufacturer';
    }
    get hasMissing() {
        return this.state && this.state.missing && this.state.missing.length > 0;
    }
    get missingText() {
        return this.hasMissing ? this.state.missing.join(', ') : '';
    }
    get sendDisabled() {
        return this.busy || !this.state || !this.state.canSend;
    }
    get isSent() {
        return this.state && !!this.state.sentAt;
    }
    get canDecide() {
        return this.isSent && !this.state.decision;
    }

    handleDecision(event) {
        this.decision = event.detail.value;
    }
    handleNotes(event) {
        this.notes = event.target.value;
    }

    async handleSend() {
        await this.run(() => send({ caseId: this.recordId }), 'Claim sent to the manufacturer.');
    }

    async handleRecordDecision() {
        const inputs = [...this.template.querySelectorAll('lightning-combobox, lightning-textarea')];
        if (!inputs.reduce((ok, input) => input.reportValidity() && ok, true)) {
            return;
        }
        await this.run(
            () => recordDecision({ caseId: this.recordId, decision: this.decision, notes: this.notes }),
            'Decision recorded.'
        );
    }

    async run(action, successMessage) {
        this.busy = true;
        try {
            this.state = await action();
            this.dispatchEvent(new ShowToastEvent({ title: successMessage, variant: 'success' }));
            notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({ title: 'Not done', message: (e && e.body && e.body.message) || 'Something went wrong.', variant: 'error' })
            );
        } finally {
            this.busy = false;
        }
    }
}
