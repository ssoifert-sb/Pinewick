# Returns prototype seed-data package

This folder contains fixture data for the `returnsPrototype` Lightning web component. It is a design/demo package only. No data has been inserted into Salesforce, and selecting **Submit demo return request** only changes browser state.

## Included scenarios

- Brightline Mechanical — Net 30, contractual 0% restocking fee, Branch 03 (Dayton), buyer Carla Mendes.
- Keller Facilities Group — Net 30, source restocking fee left blank, Branch 07 (Fort Wayne); the fact sheet says the standard fee should be 15%. The prototype displays this as a fallback context only and does not calculate or charge it.
- Brightline standard-order lines: 50 fittings, 4 cases of aerosol lubricant (CHM), one serialized cordless drill (PWR; 24-month warranty), 30 ft of cut hose (CTL), and a second fittings line for 10. The source shipment ages are 12 days except the drill at 40 days.
- A Brightline blanket-order release shipped 70 days before the fixture date; the fact sheet does not specify its line details, so its 10-fitting example is explicitly synthetic.
- Synthetic policy examples exercise special-order, opened-safety-gear, and used-power-tool exclusions. The UI also lets the reviewer toggle a defective scenario to confirm warranty routing.

## Dates and provenance

The fixture is anchored to `2026-12-02`. The shipment dates are calculated from the fact sheet's 12-, 40-, and 70-day ages. Refresh those dates and `seedAsOfDate` if reusing the fixture later. Facts copied from the fact sheet are tagged `provenance: fact-sheet`; added demo rows are marked `demoOnly` and described as synthetic.

## Schema boundary

The JSON uses the Pinewick fact-sheet's logical model (`Account` custom fields, `OrderSummary`, and `OrderItemSummary`). The connected Developer Edition has a different live model (standard `Order`/`OrderItem` plus unused return-order objects); it has no fact-sheet custom fields or `OrderSummary` records. Therefore this package is **not an import-ready Salesforce data load** for that org. It contains fixture keys, not Salesforce IDs. Mapping it into an org requires a separately reviewed schema/migration plan and explicit authorization.
