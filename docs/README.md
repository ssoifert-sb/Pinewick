# Pinewick Returns & Warranty Claims — Training Project

> Training exercise only. This repository is for the Pinewick capstone workflow and prototype. Do not treat the hypothetical Pinewick fact sheet or fixtures as live org configuration or customer data.

## Project overview

Build and review a self-service returns and warranty-claims journey for buyer Carla, from order history through return eligibility, request intake, ERP RMA processing, return status, credit memo, and warranty handling. This is a training project; no Pinewick production org, customer data, or production deployment is in scope.

## Prototype scope

The first prototype focuses on two capabilities:

- Check eligibility per order line, explain exclusions, enforce the relevant return window, and cap requested quantity at the quantity shipped.
- Let a buyer select eligible lines, edit quantities or remove lines, then show a browser-only request-submission confirmation.

The fixtures tell Carla’s story: Brightline Mechanical on Net 30 with a contractual 0% restocking fee; Keller Facilities Group as the standard-fee comparison; fittings and aerosol lubricant shipped 12 days ago; a serialized cordless drill shipped 40 days ago; excluded cut-to-length and policy edge cases; and a blanket-order release shipped 70 days ago. The fee policy is displayed as scenario data; the prototype does not calculate or charge a restocking fee.

## Training phases

1. **Align:** prepare discovery, create and review stories/AC, check scope, produce the theme solution page and baseline TAC, estimate, and draft the environment strategy and plan.
2. **Prototype Review:** review the story AC/TAC and fact sheet before building; implement the eligibility and submission prototype; mock the status timeline; assess major risks and integration options; capture walkthrough decisions and refine stories and estimates.
3. **Build:** deliver iteration work with test cases, technical reviews, per-story branches and PRs, validation, approved deployment to the training org, demo-feedback triage, and hardening.
4. **Test & Launch:** prepare UAT, triage findings, draft readiness and runbook materials, and create support/closeout artifacts. No Pinewick production deployment is performed.

## Repository contents

- `force-app/main/default/lwc/returnsPrototype/` — Lightning App Page prototype with local fixtures and an in-browser submission confirmation.
- `force-app/main/default/labels/CustomLabels.labels-meta.xml` — translatable labels used by the prototype.
- `seed-data/returns-prototype/` — fixture-only JSON/CSV package and notes describing assumptions and synthetic examples.

## Environment and limitations

The connected Salesforce Developer Edition is a read-only training org and differs from the hypothetical Pinewick org described by the fact sheet. This prototype uses local fixtures: it does not create Salesforce return records, call the ERP RMA API, generate labels, or persist a request. Seed fixtures are illustrative and are not an import-ready load plan for the connected org. Confirm object and field mappings against the intended target before any data load or deployment.

## Source

Training phases and Prototype Review requirements are summarized from the Confluence page [Tasks](https://saltboxmgmt.atlassian.net/wiki/spaces/~712020341856A9CA6048A38DD6037E66BE9BE3/pages/2788950031/Tasks). The project-specific sample accounts, order lines, and return policy assumptions are documented in the Pinewick Org Fact Sheet. Synthetic variations are identified in the fixture package.
