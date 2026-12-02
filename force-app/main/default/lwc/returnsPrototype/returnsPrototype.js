import { LightningElement } from 'lwc';
import title from '@salesforce/label/c.Returns_Prototype_Title';
import demoBanner from '@salesforce/label/c.Returns_Prototype_Demo_Banner';
import selectAccount from '@salesforce/label/c.Returns_Prototype_Select_Account';
import selectOrder from '@salesforce/label/c.Returns_Prototype_Select_Order';
import accountTerms from '@salesforce/label/c.Returns_Prototype_Account_Terms';
import feeContext from '@salesforce/label/c.Returns_Prototype_Fee_Context';
import contractualZeroFee from '@salesforce/label/c.Returns_Prototype_Contractual_Zero_Fee';
import standardFeeFallback from '@salesforce/label/c.Returns_Prototype_Standard_Fee_Fallback';
import branch from '@salesforce/label/c.Returns_Prototype_Branch';
import buyer from '@salesforce/label/c.Returns_Prototype_Buyer';
import noOrder from '@salesforce/label/c.Returns_Prototype_No_Order';
import orderItems from '@salesforce/label/c.Returns_Prototype_Order_Items';
import windowNote from '@salesforce/label/c.Returns_Prototype_Eligibility_Window_Note';
import selectAllEligible from '@salesforce/label/c.Returns_Prototype_Select_All_Eligible';
import clearSelection from '@salesforce/label/c.Returns_Prototype_Clear_Selection';
import eligible from '@salesforce/label/c.Returns_Prototype_Eligible';
import notEligible from '@salesforce/label/c.Returns_Prototype_Not_Eligible';
import cutLengthReason from '@salesforce/label/c.Returns_Prototype_Cut_Length_Reason';
import specialOrderReason from '@salesforce/label/c.Returns_Prototype_Special_Order_Reason';
import openedSafetyReason from '@salesforce/label/c.Returns_Prototype_Opened_Safety_Reason';
import usedPowerToolReason from '@salesforce/label/c.Returns_Prototype_Used_Power_Tool_Reason';
import defectiveRouteReason from '@salesforce/label/c.Returns_Prototype_Defective_Route_Reason';
import outsideWindowPrefix from '@salesforce/label/c.Returns_Prototype_Outside_Window_Prefix';
import dayWindowSuffix from '@salesforce/label/c.Returns_Prototype_Day_Window_Suffix';
import quantityLabel from '@salesforce/label/c.Returns_Prototype_Quantity_Label';
import markDefective from '@salesforce/label/c.Returns_Prototype_Mark_Defective';
import clearDefective from '@salesforce/label/c.Returns_Prototype_Clear_Defective';
import syntheticBadge from '@salesforce/label/c.Returns_Prototype_Demo_Scenario_Badge';
import submit from '@salesforce/label/c.Returns_Prototype_Submit_Request';
import requestSubmitted from '@salesforce/label/c.Returns_Prototype_Request_Submitted';
import submissionSummaryLabel from '@salesforce/label/c.Returns_Prototype_Submission_Summary';
import notPersisted from '@salesforce/label/c.Returns_Prototype_Submission_Not_Persisted';
import startAnother from '@salesforce/label/c.Returns_Prototype_Start_Another';
import quantityHint from '@salesforce/label/c.Returns_Prototype_Shift_Select_Hint';

const LABELS = {
    title,
    demoBanner,
    selectAccount,
    selectOrder,
    accountTerms,
    feeContext,
    contractualZeroFee,
    standardFeeFallback,
    branch,
    buyer,
    noOrder,
    orderItems,
    windowNote,
    selectAllEligible,
    clearSelection,
    eligible,
    notEligible,
    cutLengthReason,
    specialOrderReason,
    openedSafetyReason,
    usedPowerToolReason,
    defectiveRouteReason,
    outsideWindowPrefix,
    dayWindowSuffix,
    quantityLabel,
    markDefective,
    clearDefective,
    syntheticBadge,
    submit,
    requestSubmitted,
    submissionSummaryLabel,
    notPersisted,
    startAnother,
    quantityHint
};

const DEMO_DATA = {
    policy: {
        standardWindowDays: 30,
        blanketReleaseWindowDays: 90,
        standardFeeFallbackPct: 15
    },
    accounts: [
        {
            id: 'brightline',
            name: 'Brightline Mechanical',
            terms: 'Net 30',
            restockingFeePct: 0,
            blanketOrderCustomer: true,
            homeBranch: 'Branch 03 (Dayton)',
            buyer: 'Carla Mendes',
            orders: [
                {
                    id: 'brightline-standard-order',
                    orderNumber: 'DEMO-BL-STD-001',
                    orderTypeLabel: 'Standard order',
                    releaseDescription: 'Standard shipment · 30-day window',
                    isBlanketRelease: false,
                    lines: [
                        { id: 'fittings-50', productName: 'Fittings', categoryCode: 'FST', categoryDisplay: 'FST · fittings', shippedQuantity: 50, unit: 'each', shipDate: '2026-11-20', daysSinceShipment: 12 },
                        { id: 'aerosol-lubricant', productName: 'Aerosol lubricant', categoryCode: 'CHM', categoryDisplay: 'CHM · chemicals / hazmat', shippedQuantity: 4, unit: 'cases', shipDate: '2026-11-20', daysSinceShipment: 12 },
                        { id: 'cordless-drill', productName: 'Serialized cordless drill', categoryCode: 'PWR', categoryDisplay: 'PWR · power tools', shippedQuantity: 1, unit: 'each', shipDate: '2026-10-23', daysSinceShipment: 40, serialized: true, warrantyMonths: 24 },
                        { id: 'cut-hose', productName: 'Cut hose', categoryCode: 'CTL', categoryDisplay: 'CTL · cut-to-length', shippedQuantity: 30, unit: 'ft', shipDate: '2026-11-20', daysSinceShipment: 12 },
                        { id: 'fittings-10-second-line', productName: 'Fittings · second order line', categoryCode: 'FST', categoryDisplay: 'FST · fittings', shippedQuantity: 10, unit: 'each', shipDate: '2026-11-20', daysSinceShipment: 12 },
                        { id: 'demo-special-order', productName: 'Special-order valve · example', categoryCode: 'SPO', categoryDisplay: 'SPO · special order', shippedQuantity: 1, unit: 'each', shipDate: '2026-11-20', daysSinceShipment: 12, demoOnly: true },
                        { id: 'demo-opened-safety', productName: 'Opened safety eyewear · example', categoryCode: 'SAF', categoryDisplay: 'SAF · safety gear', shippedQuantity: 1, unit: 'each', shipDate: '2026-11-20', daysSinceShipment: 12, opened: true, demoOnly: true },
                        { id: 'demo-used-power-tool', productName: 'Used impact driver · example', categoryCode: 'PWR', categoryDisplay: 'PWR · power tools', shippedQuantity: 1, unit: 'each', shipDate: '2026-11-20', daysSinceShipment: 12, used: true, demoOnly: true }
                    ]
                },
                {
                    id: 'brightline-blanket-release',
                    orderNumber: 'DEMO-BL-REL-001',
                    orderTypeLabel: 'Blanket-order release',
                    releaseDescription: 'Release shipment · 90-day window',
                    isBlanketRelease: true,
                    lines: [
                        { id: 'demo-blanket-fitting', productName: 'Fittings · release example', categoryCode: 'FST', categoryDisplay: 'FST · fittings', shippedQuantity: 10, unit: 'each', shipDate: '2026-09-23', daysSinceShipment: 70, demoOnly: true }
                    ]
                }
            ]
        },
        {
            id: 'keller',
            name: 'Keller Facilities Group',
            terms: 'Net 30',
            restockingFeePct: null,
            blanketOrderCustomer: false,
            homeBranch: 'Branch 07 (Fort Wayne)',
            buyer: 'Fee comparison only',
            orders: []
        }
    ]
};

export default class ReturnsPrototype extends LightningElement {
    labels = LABELS;
    accounts = DEMO_DATA.accounts;
    policy = DEMO_DATA.policy;
    selectedAccountId = 'brightline';
    selectedOrderId = 'brightline-standard-order';
    selectedLineIds = new Set();
    defectiveLineIds = new Set();
    returnQuantities = {};
    submitted = false;
    submittedLines = [];

    get selectedAccount() {
        return this.accounts.find((account) => account.id === this.selectedAccountId);
    }

    get selectedOrder() {
        return this.selectedAccount?.orders.find((order) => order.id === this.selectedOrderId);
    }

    get accountOptions() {
        return this.accounts.map((account) => ({ label: account.name, value: account.id }));
    }

    get orderOptions() {
        return (this.selectedAccount?.orders || []).map((order) => ({
            label: `${order.orderNumber} · ${order.orderTypeLabel}`,
            value: order.id
        }));
    }

    get hasOrders() {
        return this.orderOptions.length > 0;
    }

    get feeSummary() {
        if (this.selectedAccount?.restockingFeePct === 0) {
            return `${LABELS.contractualZeroFee}: 0%`;
        }
        if (this.selectedAccount?.restockingFeePct === null) {
            return LABELS.standardFeeFallback;
        }
        return `${this.selectedAccount?.restockingFeePct}%`;
    }

    get lineViews() {
        if (!this.selectedOrder) {
            return [];
        }
        return this.selectedOrder.lines.map((line) => {
            const reason = this.getEligibilityReason(line);
            const lineEligible = !reason;
            const selected = lineEligible && this.selectedLineIds.has(line.id);
            return {
                ...line,
                eligible: lineEligible,
                selected,
                checkboxDisabled: !lineEligible,
                quantityDisabled: !selected,
                returnQuantity: this.returnQuantities[line.id] || Math.min(1, line.shippedQuantity),
                ineligibleReason: reason,
                statusText: lineEligible ? LABELS.eligible : LABELS.notEligible,
                statusClass: lineEligible ? 'slds-text-color_success slds-text-title_bold' : 'slds-text-color_error slds-text-title_bold',
                defectButtonLabel: this.defectiveLineIds.has(line.id) ? LABELS.clearDefective : LABELS.markDefective
            };
        });
    }

    get selectableLineIds() {
        return this.lineViews.filter((line) => line.eligible).map((line) => line.id);
    }

    get selectAllDisabled() {
        return this.selectableLineIds.length === 0;
    }

    get clearSelectionDisabled() {
        return this.selectedLineIds.size === 0;
    }

    get selectedLines() {
        return this.lineViews.filter((line) => line.selected);
    }

    get submitDisabled() {
        return this.selectedLines.length === 0 || this.submitted;
    }

    get submissionSummary() {
        return `${LABELS.submissionSummaryLabel}: ${this.selectedOrder?.orderNumber} · ${this.submittedLines.length}`;
    }

    handleAccountChange(event) {
        this.selectedAccountId = event.detail.value;
        this.selectedOrderId = this.selectedAccount?.orders[0]?.id || '';
        this.resetRequestState();
    }

    handleOrderChange(event) {
        this.selectedOrderId = event.detail.value;
        this.resetRequestState();
    }

    handleSelectAll() {
        this.selectedLineIds = new Set(this.selectableLineIds);
        this.returnQuantities = this.selectableLineIds.reduce((values, lineId) => {
            values[lineId] = this.returnQuantities[lineId] || 1;
            return values;
        }, { ...this.returnQuantities });
        this.submitted = false;
    }

    handleClearSelection() {
        this.selectedLineIds = new Set();
        this.submitted = false;
    }

    handleSelection(event) {
        const lineId = event.target.dataset.lineId;
        const updated = new Set(this.selectedLineIds);
        if (event.target.checked) {
            updated.add(lineId);
            this.returnQuantities = { ...this.returnQuantities, [lineId]: this.returnQuantities[lineId] || 1 };
        } else {
            updated.delete(lineId);
        }
        this.selectedLineIds = updated;
        this.submitted = false;
    }

    handleQuantityChange(event) {
        const line = this.lineViews.find((candidate) => candidate.id === event.target.dataset.lineId);
        if (!line) {
            return;
        }
        const requested = Math.floor(Number(event.detail.value) || 1);
        const safeQuantity = Math.min(line.shippedQuantity, Math.max(1, requested));
        this.returnQuantities = { ...this.returnQuantities, [line.id]: safeQuantity };
        this.submitted = false;
    }

    handleDefectiveToggle(event) {
        const lineId = event.target.dataset.lineId;
        const updated = new Set(this.defectiveLineIds);
        if (updated.has(lineId)) {
            updated.delete(lineId);
        } else {
            updated.add(lineId);
        }
        this.defectiveLineIds = updated;
        this.submitted = false;
    }

    handleSubmit() {
        const chosen = this.selectedLines.map((line) => ({
            ...line,
            returnQuantity: Math.min(line.shippedQuantity, this.returnQuantities[line.id] || 1)
        }));
        if (chosen.length === 0) {
            return;
        }
        this.submittedLines = chosen;
        this.submitted = true;
    }

    handleStartAnother() {
        this.resetRequestState();
    }

    resetRequestState() {
        this.selectedLineIds = new Set();
        this.defectiveLineIds = new Set();
        this.returnQuantities = {};
        this.submittedLines = [];
        this.submitted = false;
    }

    getEligibilityReason(line) {
        if (this.defectiveLineIds.has(line.id)) {
            return LABELS.defectiveRouteReason;
        }
        if (line.categoryCode === 'CTL') {
            return LABELS.cutLengthReason;
        }
        if (line.categoryCode === 'SPO') {
            return LABELS.specialOrderReason;
        }
        if (line.categoryCode === 'SAF' && line.opened) {
            return LABELS.openedSafetyReason;
        }
        if (line.categoryCode === 'PWR' && line.used) {
            return LABELS.usedPowerToolReason;
        }
        const windowDays = this.selectedOrder?.isBlanketRelease
            ? this.policy.blanketReleaseWindowDays
            : this.policy.standardWindowDays;
        if (line.daysSinceShipment > windowDays) {
            return `${LABELS.outsideWindowPrefix} ${windowDays} ${LABELS.dayWindowSuffix}`;
        }
        return '';
    }
}
