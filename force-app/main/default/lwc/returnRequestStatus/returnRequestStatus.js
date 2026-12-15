/**
 * SS2-3 / SS2-4: shows the buyer where their return stands on the LWR store and record pages:
 * approval (pending / approved / rejected with reason), RMA number, and the label link or drop-off branch.
 * Uses Lightning Data Service (getRecord), so no Apex and the buyer's own record access applies.
 */
import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import NUMBER from '@salesforce/schema/ReturnOrder.ReturnOrderNumber';
import APPROVAL_STATUS from '@salesforce/schema/ReturnOrder.Approval_Status__c';
import DECISION_REASON from '@salesforce/schema/ReturnOrder.Approval_Decision_Reason__c';
import RMA_STATUS from '@salesforce/schema/ReturnOrder.RMA_Submission_Status__c';
import RMA_NUMBER from '@salesforce/schema/ReturnOrder.ERP_RMA_Number__c';
import RETURN_METHOD from '@salesforce/schema/ReturnOrder.Return_Method__c';
import LABEL_URL from '@salesforce/schema/ReturnOrder.Carrier_Label_URL__c';
import DROPOFF_NAME from '@salesforce/schema/ReturnOrder.Dropoff_Location__r.Name';
import LIFECYCLE from '@salesforce/schema/ReturnOrder.Return_Receipt_Status__c';
import CREDIT_MEMO_NUMBER from '@salesforce/schema/ReturnOrder.Credit_Memo_Number__c';
import CREDIT_MEMO_AMOUNT from '@salesforce/schema/ReturnOrder.Credit_Memo_Amount__c';

// SS2-7: buyer timeline. Received and Credited come only from ERP status data.
const STEPS = ['Requested', 'RMA Issued', 'In Transit', 'Received', 'Credited'];

const FIELDS = [NUMBER, APPROVAL_STATUS, DECISION_REASON, RMA_STATUS, RMA_NUMBER, RETURN_METHOD, LABEL_URL, DROPOFF_NAME,
    LIFECYCLE, CREDIT_MEMO_NUMBER, CREDIT_MEMO_AMOUNT];

export default class ReturnRequestStatus extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: FIELDS })
    record;

    value(field) {
        return this.record && this.record.data ? getFieldValue(this.record.data, field) : null;
    }

    get hasData() {
        return !!(this.record && this.record.data);
    }
    get errorMessage() {
        return this.record && this.record.error ? 'We could not load this return right now.' : null;
    }
    get returnNumber() {
        return this.value(NUMBER);
    }
    get isApprovalPending() {
        return this.value(APPROVAL_STATUS) === 'Pending';
    }
    get isRejected() {
        return this.value(APPROVAL_STATUS) === 'Rejected';
    }
    get isApproved() {
        return this.value(APPROVAL_STATUS) === 'Approved';
    }
    get decisionReason() {
        return this.value(DECISION_REASON);
    }
    get statusLabel() {
        if (this.isRejected) return 'Not approved';
        if (this.isApprovalPending) return 'Waiting for approval';
        const rma = this.value(RMA_STATUS);
        if (rma === 'Succeeded') return 'RMA issued';
        if (rma === 'Failed') return 'We are working on your RMA';
        return 'Requested';
    }
    get rmaNumber() {
        return this.value(RMA_NUMBER);
    }
    get isDropoff() {
        return this.value(RETURN_METHOD) === 'Branch Drop-off';
    }
    get labelUrl() {
        return this.value(LABEL_URL);
    }
    get dropoffBranch() {
        return this.value(DROPOFF_NAME);
    }
    get showTimeline() {
        return !this.isRejected && !!this.value(LIFECYCLE);
    }
    get timeline() {
        const current = STEPS.indexOf(this.value(LIFECYCLE));
        return STEPS.map((label, index) => ({
            label,
            key: label,
            className:
                'slds-progress__item' +
                (index < current ? ' slds-is-completed' : '') +
                (index === current ? ' slds-is-active' : ''),
            marker: index <= current ? '●' : '○'
        }));
    }
    get creditMemoNumber() {
        return this.value(CREDIT_MEMO_NUMBER);
    }
    get creditMemoAmount() {
        return this.value(CREDIT_MEMO_AMOUNT);
    }
    get isCredited() {
        return this.value(LIFECYCLE) === 'Credited' && !!this.creditMemoNumber;
    }
}
