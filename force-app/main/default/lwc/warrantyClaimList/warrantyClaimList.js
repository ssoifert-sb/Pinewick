/**
 * SS2-6 / SS2-8: the buyer's warranty claims with progress (Submitted / Sent to Manufacturer / Decision Recorded)
 * and the decision (Repair / Replace / Deny). Staff decision notes are never shown.
 */
import { LightningElement, wire } from 'lwc';
import getMyClaims from '@salesforce/apex/WarrantyClaimController.getMyClaims';

export default class WarrantyClaimList extends LightningElement {
    claims;
    error;

    @wire(getMyClaims)
    wiredClaims({ data, error }) {
        this.claims = data;
        this.error = error ? 'We could not load your claims.' : undefined;
    }

    get hasClaims() {
        return this.claims && this.claims.length > 0;
    }
}
