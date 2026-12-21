# The bid process

[Deutsch](de/process.md)

The unit `LandrixGaebProcess` works on two bills of the same project: request (X83) and bid
(X84), bid and award (X86).

## Creating the bid

The bidder loads the request, prices its items and saves it as a bid; the example
[CreateBid](../examples/CreateBid/CreateBid.dpr) does it in full.

```pascal
Bill := TLandrixGaebBillOfQuantities.LoadFromFile('request.x83', Diags, 0);  // also GAEB 90, GAEB DA 2000
T := Bill.OutputTarget;                // 3.3 also for a request read from 3.0/3.1
T.Phase := gp84;
Bill.OutputTarget := T;                // saved as a bid, the document stays a request
Options := Bill.WriteOptions;
Options.Mode := gwmBestEffort;         // a bid drops texts, units, labels (GAEB-WRT-001)
Bill.WriteOptions := Options;
Bill.Contractor.Name1 := 'Builder Ltd';      // the X84 needs the full address
Bill.Contractor.Street := 'Main street 2';
Bill.Contractor.PCode := '12345';
Bill.Contractor.City := 'Sample town';
Item.SetUP(UP);                        // for every item
if Item.QtyTBD then
  Item.SetQty(Qty)                     // the bidder's quantity where the request leaves it open
else
  Item.ClearQty;                       // a bid states only the quantities left open
Item.SetIT(Total);                     // Qty x UP, rounded half away from zero to cents
LandrixGaebApplyTotals(Bill, nil);     // totals of categories and bill
Bill.SaveToFile('bid.x84', Diags);
```

The bidder's text complements are filled with `SetBodyText` or `SetBodyNumber`. Because the
document stays a request, the kinds of its items (alternatives, eventual items) are known and
decide what counts. `CheckGaeb request.x83 bid.x84` checks the result with the pair rules.

A request of GAEB DA XML 3.4 may ask for sustainability values. The bid keeps the indicators
of the items; the X84 requires a value and a unit for each indicator and a value for each
stage, so the bidder sets them (`SetValue`, `UoM`, see [Reading](reading.md#sustainability-values));
otherwise the check of the output reports them as missing (`GAEB-CHK-005`). The catalogue of
the indicator keys is not part of an X84 and is left out.

## Matching

```pascal
Matching := TLandrixGaebMatching.Create(Request, Bid);
try
  for I := 0 to Matching.Count - 1 do
    case Matching.Entries(I).Kind of
      gmkPair: ...       // Left and Right
      gmkOnlyLeft: ...   // in the request only
      gmkOnlyRight: ...  // in the bid only
      gmkAmbiguous: ...  // the OZ occurs more than once on one side
    else
      ;
    end;
finally
  Matching.Free;
end;
```

Categories, items and markup items are matched by ordinal number (OZ) and index, numeric
parts by value (`1.10` matches `01.0010`), the same rule as the pair rules. Remarks and
execution descriptions are not matched. `PartnerOf(Node)` gives the partner of a node of
either bill.

A matching holds views of both bills. `AddCategory`, `AddItem`, `Remove` or `Refresh` on
either bill make it stale: every method then raises `ELandrixGaebError`; create a new one.
`Bill.StructureVersion` tells a program of its own when views it keeps are no longer valid.

## Totals

A bid does not carry the kinds of items of the request (alternative, eventual item, not
applicable), so its count status is unknown. With a matching whose left side is the request,
the kinds come from there:

```pascal
Sum := LandrixGaebComputeSum(Bid, nil, Matching);   // nil: the whole bill
if Sum.Known then
  WriteLn(LandrixXmlUtf8ToString(Sum.Value.Text))
else if Sum.Blocker <> nil then
  WriteLn('unknown because of ', string(Sum.Blocker.Path))
else
  WriteLn('too large for a decimal of GAEB');
```

`LandrixGaebApplyTotals(Bill, Kinds)` writes the computed sums as `Total` of every category
and of the bill and returns the number of totals it left unwritten, because the sum is unknown
or does not fit `Total` (at most 13 digits, at most two of them fraction digits); an X83 or a document without a
bill returns 0. Computing is exact and never rounds. `LandrixGaebFillMissingTotals(Bill, Kinds, Diags)` (since 1.3) writes only the
totals that are missing and keeps the others; it returns the number written and reports it as
`GAEB-PRC-005`, the totals left missing as `GAEB-PRC-006`. An X83 has no totals and stays
unchanged. Loading a GAEB DA 2000 or GAEB 90 file calls it.

## Building the award

```pascal
Award := LandrixGaebBuildAward(Request, Bid, Diags);
try
  // the request of the example names no owner; an award needs one with an address
  Award.Owner.Name1 := 'Owner';
  Award.Owner.Street := 'Street 1';
  Award.Owner.PCode := '12345';
  Award.Owner.City := 'Town';
  Award.SaveToFile('award.x86', Diags);
finally
  Award.Free;
end;
```

The award is the request written as X86, with the prices, quantities of items with quantity
to be determined, sub descriptions, text complements of the bidder, markup items, totals and
the contractor of the bid. Elements of the bid that are not in the request
(`GAEB-PRC-001`), ambiguous OZ (`GAEB-PRC-002`), item and markup item with the same OZ
(`GAEB-PRC-003`) and markup items without markup (`GAEB-PRC-004`) are reported, as are a cash
discount of the bid, which is not taken over (`GAEB-PRC-007`), and items the bid marks as not
offered (`GAEB-PRC-008`; their prices are taken, the caller decides). Where an element of the
bid is left out, the totals of the categories above it and of the bill are not taken, nor the
markup amounts (`ITMarkup`, `IT`) of markup items, whose base may hold it, nor the totals of the
categories above those markup items: like a
category only in the request or with an ambiguous OZ, they get the `Total` computed from the award where it is known
and fits, otherwise none (`GAEB-PRC-009`). A decimal in a bidder's text complement where the request asks
for an integer is left out and reported (`GAEB-PRC-010`); an integer where it asks for a decimal
is taken. Prices and totals the request brings along (an imported bill keeps what its phase does not
allow) are removed: they come from the bid only. A bid in another currency
than the request, or with another `AwardInfo/BoQID`, raises `ELandrixGaebError`. The example
[BidToAward](../examples/BidToAward/BidToAward.dpr) shows the whole process.
