/**
 * SS2-6: the buyer's warranty claims with buyer-safe status (Submitted / In review / Closed).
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
