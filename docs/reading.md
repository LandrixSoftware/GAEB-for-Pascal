# Reading

[Deutsch](de/reading.md)

## Loading a bill

```pascal
Diags := TLandrixGaebDiagnostics.Create;
try
  Bill := TLandrixGaebBillOfQuantities.LoadFromFile('bid.x84', Diags, 0);
  try
    WriteLn(string(Bill.ProjectName));
    WriteLn(LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(Bill.Target.Phase)));  // '84'
  finally
    Bill.Free;
  end;
finally
  Diags.Free;
end;
```

`LoadFromStream` reads from the position of a stream to its end; the stream must know its
`Size` (a seekable stream) and is left at its end. The bill owns the document;
`Diagnostics` (may be `nil`) receives the findings of reading, for example an element the
model does not know (`GAEB-XML-001`). The reader does not check against the target: in a 3.2, 3.3
or 3.4 file, an element the model knows from another version or phase is read, the content model
check reports it and writing to a target without it reports it as a loss (`GAEB-WRT-001`,
see [Writing](writing.md)).

Exceptions:

| Exception | When |
|---|---|
| `ELandrixGaebError` | not GAEB DA XML, GAEB DA 2000 or GAEB 90 (also XML that is not well-formed in the part the detection reads), a target that cannot be read, input larger than the limit |
| `ELandrixXmlError` (unit `LandrixXmlBase`) | XML that turns out not to be well-formed later, with line and column |
| `EFOpenError`, `EReadError` | file errors of the runtime library |

## GAEB DA 2000

Since 1.3, `LoadFromFile` and `LoadFromStream` also read GAEB DA 2000 files of the exchange
phases 81 to 86 (`.P81` to `.P86`, recognised by their content). The file is mapped into the
GAEB DA XML 3.3 syntax model: `Target` and `OutputTarget` are 3.3 (2021-05) with the phase of the
file, so saving writes GAEB DA XML. `Source` is the detection of the file (`SourceFormat` =
`gfDA2000`, `Source.SourceVersion`, `Source.SourcePhase`, `Source.SourceCharset`); a bill made
with `Create` has `gfUnknown`. The information `GAEB-BOQ-002` notes the reading.

```pascal
Options := LandrixGaebDA2000DefaultReadOptions;
Options.Charset := gcsOem;  // the header declares ANSI, the bytes are OEM
Bill := TLandrixGaebBillOfQuantities.LoadFromDA2000File('bid.p84', Options, Diags);
```

`LoadFromDA2000File` and `LoadFromDA2000Stream` take options (unit `LandrixGaebDA2000Reader`):
`MaxSize` and `Charset`, which overrides `Zeichensatz` of the header (a UTF-8 byte order mark
always means UTF-8). Always start from `LandrixGaebDA2000DefaultReadOptions`.

GAEB DA 2000 files often leave the totals of categories out, which X84 and X86 require. Loading
computes the missing ones with `LandrixGaebFillMissingTotals` (unit `LandrixGaebProcess`); a bid
counts by the kinds its file holds. A total present in the file stays, also where it differs; a
`Summe` the file holds in an unusable form stays missing. Information `GAEB-PRC-005` and
`GAEB-PRC-006` report how many totals were computed and how many stayed missing.

The mapping reports in `Diagnostics` what the target has no counterpart for or what is not
mapped yet (`GAEB-D2000-MAP-001`, once per key with a count), formatting, tables and pictures of
texts (`GAEB-D2000-MAP-002`; texts become plain paragraphs, text complements stay) and unusable
values (`GAEB-BR-D2000-008` and following). The messages name keys and lines, never values.
What the target phase does not allow stays in the model and is left out on saving
(`GAEB-WRT-001`), as with the conversion. Faults such as stray lines or an unpaired `#end` are
reported and skipped; `ELandrixGaebError` is raised for a file that cannot be read as a whole,
a file without `Vergabe` and the phases without an XML counterpart (for example 88).

Some programs write forms GAEB DA 2000 does not define. The reader takes those of the GAEB
Toolbox and reports each kind once as information `GAEB-D2000-MAP-008`: text complements
marked in plain text (`[TB01Caption: [field] tail]`, the brackets written as `&#91;` and
`&#93;`), `LVGlied/Format` (`A` and `N` give `Num`) and `LVGlied/_GAEBXML_Alignment` (gives
`Alignment`) and catalogue assignments with `KatNam` and `KatBez` (one `BoQInfo/Ctlg` per
catalogue, as for the defined form with `ExtDat`). The model read from the `.P83` of a bill equals the model read from its `.X83`
written by the GAEB Toolbox, apart from IDs, text formatting and two differences: the totals of
the bill (in the reference file only the VAT rate), which X83 does not carry, and `LumpSumItem`, which the reader sets for the unit `psch`.

### Tolerances

Real GAEB DA 2000 files often deviate from the rules. The reader takes what is unambiguous,
reports it and goes on; a file is rejected only for the reasons named above. Line ends CR LF,
LF, CR and CR CR LF (also mixed) and keywords in any case are read without a message. Messages
name keys, lines and counts, never values.

| Rule | Severity | What happens |
|---|---|---|
| `GAEB-BR-D2000-001` | error / information | `#begin[GAEB]` after empty lines: read from there on (other text before it is no GAEB DA 2000 file); text after `#end[GAEB]` is ignored (information) |
| `GAEB-BR-D2000-002` | error | stray lines (also an element whose key is not letters, digits and `_` in brackets), objects outside `GAEB`, a `#begin` without such a name in brackets and an `#end` without its object are ignored; objects not closed before the `#end` of an enclosing object are closed there and keep their content |
| `GAEB-BR-D2000-004` | information | `&#...;` that is no valid escape stays text |
| `GAEB-BR-D2000-006` | information / warning / error | `Zeichensatz` missing or unknown: ANSI (Windows-1252); a UTF-8 byte order mark wins over the header; `UNICODE` is read as UTF-8; without a byte order mark, bytes that are not UTF-8 are read as ANSI (error), and only the bytes up to the line of `#end[GAEB]` decide; byte 21 (and `&#21;`) is the paragraph sign `§` in every character set |
| `GAEB-BR-D2000-007` | warning | the counters `m\|n` after `#end[GAEB]` (objects including `GAEB`, elements including empty ones) differ from the file or have another form; missing counters are not reported |
| `GAEB-BR-D2000-014` | information | empty elements count as missing |
| `GAEB-BR-D2000-029` | information | continuation lines indented to the column of the key's bracket are read as continuation |
| `GAEB-BR-D2000-008` | error | a number that cannot be read is left out |
| `GAEB-BR-D2000-009` | warning | a date without points is read as `TTMMJJJJ`, a time with seconds is taken; other forms and dates or times that do not exist (`31.02.2026`, `25:00`) are left out |
| `GAEB-BR-D2000-010` | warning | `BezText` (not defined) is read as `Bez` |
| `GAEB-BR-D2000-015` | error | parts of an ordinal number that do not fit `LVGlied` (also characters behind the last level) are left out; a `LVGlied` without a usable `Laenge` and more than 7 `LVGlied` (the levels of `BoQBkdn`) are reported |
| `GAEB-BR-D2000-016` | error | categories and items on one level |
| `GAEB-D2000-MAP-003` | warning | text complement marks that do not pair stay text |
| `GAEB-D2000-MAP-004` | warning | values outside the values of GAEB DA 2000 (codes, lengths, ranges) are left out; texts that are only too long (catalogue names, `TLKNr`, text parts of `STLBBau`) are kept |
| `GAEB-D2000-MAP-005` | information | without `LVGlied` the breakdown is derived from the ordinal numbers |
| `GAEB-D2000-MAP-006` | warning | control characters XML does not allow are removed |
| `GAEB-D2000-MAP-007` | information | breakdown levels without any value: `Num` is `No` for an index, `Yes` otherwise |
| `GAEB-D2000-MAP-009` | warning | structures without their mandatory parts: `KatZuord`, `STLBBau`, `Mengensplit` and `Produkt` are left out; `AusfBeschr`, `LosGr` and `UnterBeschr` are kept without the missing parts; catalogue assignments in a file without `LV` stay, but no `BoQInfo/Ctlg` defines their catalogues |
| `GAEB-D2000-MAP-010` | warning | references to a number not in the file (`BezugOZ`, `BezugAusfNr`, `ZuschlTMenge`, `LosNr`) are left out |

An `STLBBau` key, a `ZuschlTMenge` or an `AuftrWertSchl` whose components are all blank is
dropped without a message. `GAEB-D2000-MAP-001`
folds the program-specific keys starting with `_` into `_*` per path. `Zertifikat` `N` means
"not available" and gives no `GAEBInfo/Certific`. In a `ZusText`, `TextRTF` is the
full text (`DetailAddText`) and a `Text` next to it the short text (`OutlineAddText`).
`Position/Aufmass` is not mapped yet.

`LandrixGaebDA2000ReadFile` (and `...Stream`, `...Buffer`) return only the syntax model, as it
is mapped (no totals computed), with the detection of the file and the target of the model.

## GAEB 90

Since 1.4, `LoadFromFile` and `LoadFromStream` also read GAEB 90 files of the exchange phases
81 to 86 (`.D81` to `.D86`, recognised by their content: records of 80 columns). As with GAEB
DA 2000 the file is mapped into the GAEB DA XML 3.3 syntax model (`Target` and `OutputTarget`
3.3/2021-05 with the phase of the file); `SourceFormat` is `gfDA90`, `Source.SourcePhase` the
`DP` and `Source.SourceVersion` the `VERSDTA` of record `00` as found. The information
`GAEB-BOQ-003` notes the reading.

```pascal
Options := LandrixGaebDA90DefaultReadOptions;
Options.Charset := gcsOem;          // the file is OEM ...
Options.OemCodePage := gocCp437;    // ... in code page 437
Bill := TLandrixGaebBillOfQuantities.LoadFromDA90File('request.d83', Options, Diags);
```

GAEB 90 declares no character set. By default (`Charset` = `LandrixGaebTypes.gcsUnknown`; qualify it, `LandrixGaebBoQ`
has a count status of the same name) a UTF-8 byte order
mark or valid UTF-8 means UTF-8, otherwise the umlauts of the whole file decide between ANSI
(Windows-1252) and OEM (`OemCodePage`, 850 by default); the choice is reported as
`GAEB-D90-FILE-001`, `Source.SourceCharset` stays `gcsUnknown`. `Charset` and `OemCodePage`
override the decision (unit `LandrixGaebDA90Reader`; always start from
`LandrixGaebDA90DefaultReadOptions`); they do not change the recognition of the format, which
looks at the bytes.

Missing totals are computed as for GAEB DA 2000. A bid (84) counts by the kinds of its records
`21`; when an item comes from a `23` without `21`, it has no kind, and the missing totals of the
bid are not computed (warning `GAEB-BOQ-004`). Most GAEB 90 bids are written that way; their
kinds come from the request, through a matching ([The bid process](process.md#totals)):

```pascal
Request := TLandrixGaebBillOfQuantities.LoadFromFile('request.d83', Diags, 0);
try
  Bid := TLandrixGaebBillOfQuantities.LoadFromFile('bid.d84', Diags, 0);  // GAEB-BOQ-004
  try
    Matching := TLandrixGaebMatching.Create(Request, Bid);
    try
      LandrixGaebFillMissingTotals(Bid, Matching, Diags);  // GAEB-PRC-005, GAEB-PRC-006
    finally
      Matching.Free;
    end;
    Bid.SaveToFile('bid.x84', Diags);
  finally
    Bid.Free;
  end;
finally
  Request.Free;
end;
```

The mapping follows the records: header records `00` to `08`, the hierarchy from the ordinal
numbers and `OZMASKE` (categories without record `11` are derived), items, prices, texts with
text complements, sub descriptions, quantity splits, references, execution descriptions,
`STLB-Bau`, contract terms (`T0` to `T9`), lots and lot groups (a level `Lot` above the levels of
the mask), wage changes, discounts and the cash discount. What has no counterpart is reported
once per record type or field with a count (`GAEB-D90-MAP-001`, `-002`); messages name record
types, fields and lines, never values. `ELandrixGaebError` is raised for input that is no GAEB
90, a file without record `00` and phases other than 81 to 86 (for example 88).

GAEB 90 knows the owner (`03`) and the bidder (`04`) by a free name line only. GAEB DA XML
requires street, postal code and town in their address (`OWN` in X83, `CTR` in X84); the
library does not guess them from the name line. Complete them before passing the file on:

```pascal
if Bill.Owner.Exists and (Bill.Owner.Street = '') then
begin
  Bill.Owner.Street := 'Rathausplatz 1';
  Bill.Owner.PCode := '12345';
  Bill.Owner.City := 'Musterstadt';
end;
if Bill.Contractor.Exists and (Bill.Contractor.Street = '') then
begin
  Bill.Contractor.Street := 'Hauptstr. 2';
  Bill.Contractor.PCode := '12345';
  Bill.Contractor.City := 'Musterstadt';
end;
```

Files split into parts (`.001`, `.002`, ...) are not joined: a later part has no record `00`
and is rejected. Join the parts only where you know how they were cut.

### Tolerances

| Rule | Severity | What happens |
|---|---|---|
| `GAEB-D90-FILE-001` | information | character set and how it was chosen |
| `GAEB-D90-FILE-002` | warning | umlauts of both ANSI and OEM in one file (the character set chosen from the bytes, the smaller count at least a tenth of the larger) |
| `GAEB-D90-FILE-003` | information | line ends CR CR LF (LF, CR LF and CR without a message), records chained by `NUL NUL`, Ctrl-Z or `NUL` padding at the end, blank lines, byte order mark |
| `GAEB-D90-FILE-004` | information / warning | records shorter (padded with spaces) or longer (cut) than 80 columns |
| `GAEB-D90-FILE-005` | warning | `NUL` or Ctrl-Z inside records (read as spaces), bytes that are no valid UTF-8 |
| `GAEB-BR-D90-002` | warning | record numbers missing or not consecutive |
| `GAEB-BR-D90-013` | warning | contract terms inside the bill (read as `Award/AddText`) |
| `GAEB-BR-D90-014` | information | record types GAEB 90 does not define (free range 70 to 89, vendor records) are skipped |
| `GAEB-D90-MAP-004` | warning | codes outside the values of GAEB 90 |
| `GAEB-D90-MAP-008` | warning / information | numbers that are no digits are left out; spaces instead of leading zeros are read; `ZEITANS` (four decimals) is rounded half away from zero to the two of `TimeQu` |
| `GAEB-D90-MAP-009` | warning | records without the record they belong to are left out |
| `GAEB-D90-MAP-014` | information | required parts GAEB 90 has no source for are filled (`BoQInfo/Name`, `PrjInfo/NamePrj`, an empty `LblTx`, `GAEBInfo/Date` from `LVDATUM`); without a usable `LVDATUM`, `GAEBInfo/Date` stays missing; the address of owner (`03`) and bidder (`04`) has only the name, `Street`, `PCode` and `City` stay missing |
| `GAEB-D90-MAP-016` | warning | references (`28`, `35`, `45`) to a number not in the file are left out |
| `GAEB-D90-MAP-018` | warning | the bill ends without its closing record `99`; records of the bill after the first `99` are left out and counted under `GAEB-D90-MAP-009` |

The header of the unit `LandrixGaebDA90Mapping` lists all rules with their severity. The model
read from the `.D83` of a bill equals the model read from its `.X83` written by the GAEB
Toolbox, apart from IDs, text formatting and differences where GAEB 90 has no source or the
Toolbox follows its own conventions: `PrjInfo/NamePrj` and `BoQInfo/Name` (filled, see
`GAEB-D90-MAP-014`), a postal code the Toolbox takes out of the client's name line, the names and `Num` of
the breakdown levels, the VAT rate of record `99` (X83 carries no totals) and `LumpSumItem`
for the unit `psch`.
`LandrixGaebDA90ReadFile` (and `...Stream`, `...Buffer`) return only the syntax model, as it is
mapped (no totals computed).

## The tree

| Member | Content |
|---|---|
| `Bill.Root` | top level nodes in document order |
| `Category.Children` | categories, execution descriptions, remarks, items and markup items |
| `Bill.AllItems` | all items and markup items in document order |
| `Bill.NodeCount`, `Bill.Nodes(I)` | every node in document order |
| `Bill.FindCategory`, `Bill.FindItem` | a node by ordinal number (OZ), numeric parts by value: `'1.10'` finds `'01.0010'`; the node comes in an `out` parameter, the result says found, not found or ambiguous (`gfrAmbiguous`), see [Recipes](recipes.md) |

Every node has `Kind` (`gnkCategory`, `gnkItem`, `gnkMarkupItem`, `gnkRemark`,
`gnkPerfDescr`), `OZ` as written, `RNoIndex`, `Parent`, `Path` (as in diagnostics) and
`SyntaxNode`. Handle unknown kinds in an `else` branch: later releases may add some.

Views belong to the bill: never free them. They stay valid until they are removed, until
`Refresh`, until a structure change fails (then all views are freed) or until the bill is
freed. `SetShortText` and `SetLongText` of an item also free its text complement views.

## Values

```pascal
Item := Node as TLandrixGaebItem;
if Item.Qty.HasValue then
  WriteLn(LandrixXmlUtf8ToString(Item.Qty.Text), ' ', string(Item.QU));
```

Items have `Qty`, `QU`, `UP`, `UPComp(1..6)`, `DiscountPcnt`, `IT`, the kinds of items
(`IsAlternative`, `IsBase`, `Provisional`, `IsLumpSum`, `HourIt`, `NotApplicable`,
`NotOffered`, `QtyTBD`), sub descriptions, partial quantities, references (`RefRNo`,
`RefPerfNo`, `RefBaseItem`) and catalogue assignments. Categories and the bill have
`Total` and the block `Totals`; the bill has owner, contractor, requesters, award data,
breakdown levels, lots and lot groups.

`CountStatus` tells whether a node enters the total of its parent: `gcsCounts`,
`gcsNotCounted` (alternative, eventual item without total, not applicable) or `gcsUnknown`
(a bid X84 does not carry the kinds of the request; see [Process](process.md)).

## Sustainability values

GAEB DA XML 3.4 gives items sustainability indicators (`Sustainability/Indicator`) with a
value, a unit, a conversion factor and values per life cycle stage, and the bill a catalogue
of the indicator keys (`CtlgSustainability`):

```pascal
for K := 0 to Item.SustainabilityIndicatorCount - 1 do
begin
  Indicator := Item.SustainabilityIndicators(K);
  case Indicator.Value(Value) of
    gfsOK: WriteLn(string(Indicator.Key), ' = ', LandrixXmlUtf8ToString(Value.Text),
      ' ', string(Indicator.UoM));
    gfsAbsent: WriteLn(string(Indicator.Key), ': no value');
  else
    WriteLn(string(Indicator.Key), ': unusable value ', string(Indicator.ValueText));
  end;
end;
```

The values are `xs:float` in the schema. The library keeps them as text, exactly as written
(`ValueText`, `ConversionFactorText`), and gives the exact decimal value of the text
(`TLandrixGaebDecimalText`) with a status: `gfsOK`, `gfsAbsent` (no attribute), `gfsInvalid`
(no number, an empty attribute, or zero, negative or `-INF` for the conversion factor),
`gfsNonFinite` (`INF`, `-INF`, `NaN`) and `gfsRange` (outside the range of the float type).
A missing conversion factor is `gfsAbsent`; the library assumes no value for it.
`LandrixGaebFloatToDecimal` applies the same rules to any text.

To write, `SetValue` takes a decimal, `TrySetValueText` a text it keeps as given (`'1E3'`);
both accept only values with status `gfsOK`. `AddSustainabilityIndicator` and `AddStage`
raise for an empty or existing key; `Find...` reports a key that occurs twice as
`gfrAmbiguous` (the 3.4 schema does not forbid it). Removing the last indicator removes
`Sustainability`. The catalogue is read with `SustainabilityCatalogCount`,
`SustainabilityCatalog` and `FindSustainabilityCatalog` and changed with
`SetSustainabilityCatalog` and `RemoveSustainabilityCatalog`. GAEB DA XML 3.2 and 3.3 have
no sustainability values; saving such a document as 3.2 or 3.3 raises an exception, in mode
`gwmBestEffort` leaves them out and reports them (`GAEB-WRT-001`).

## Texts

`ShortText` and `LongText` give plain text for display. For the structure (paragraphs,
lists, tables, images, text complements), visit the text:

```pascal
type
  TPrinter = class(TLandrixGaebTextVisitor)
  public
    procedure Visit(const AEvent: TLandrixGaebTextEvent); override;
  end;

procedure TPrinter.Visit(const AEvent: TLandrixGaebTextEvent);
begin
  case AEvent.Kind of
    gteText: Write(string(AEvent.Text));
    gteEndParagraph: WriteLn;
  else
    ;  // later releases may add kinds of events
  end;
end;

Printer := TPrinter.Create;
try
  LandrixGaebVisitText(Item.DetailTextNode, Printer);
finally
  Printer.Free;
end;
```

Text complements (`Complements`) have number, kind (owner or bidder), caption, body and
tail; a bidder fills them with `SetBodyText` or `SetBodyNumber`.

## Only the syntax model

Without the facade, `LandrixGaebXmlReadFile` (unit `LandrixGaebXmlReader`) reads into a
`TLandrixGaebXmlGAEB` and returns the detection (format, target). `LandrixGaebDetectFile`
(unit `LandrixGaebDetect`) only detects format and target, also for GAEB DA 2000 and GAEB 90.
For GAEB DA 2000 it also reports the header as found: `SourceVersion` (1.0, 1.1, 1.2),
`SourcePhase` (DP, also for phases without an XML counterpart) and `SourceCharset`
(`Zeichensatz`); for GAEB 90 `SourceVersion` (`VERSDTA`) and `SourcePhase` (`DP`) of record
`00`. `Target` stays empty, it describes GAEB DA XML only. Reading GAEB DA 2000 and GAEB 90:
see above.

## Quantity determination: items and rows

`TLandrixGaebQuantityDetermination` (unit `LandrixGaebQtyDeterm`, from 1.7) loads an X31 or a
DA11 file, told apart by the content, and gives its items as a flat list with their OZ and
take-off rows. It is a view on the syntax model (`Document`), as `TLandrixGaebBillOfQuantities`
is for a bill of quantities.

```pascal
QD := TLandrixGaebQuantityDetermination.LoadFromFile('takeoff.d11', Diags, 0);
try
  for I := 0 to QD.ItemCount - 1 do
  begin
    Item := QD[I];
    WriteLn(string(Item.OZ), ' ', string(Item.RNoIndex), ': ', Item.RowCount, ' row(s)');
    for J := 0 to Item.RowCount - 1 do
      WriteLn('  ', string(Item.Rows[J]));
  end;
  if QD.Date = '' then
    QD.Date := '2026-12-23';        { required by the schema, DA11 has no date }
  QD.SaveToFile('takeoff.x31', Diags);
finally
  QD.Free;
end;
```

- `OZ` joins the `RNoPart` of the categories above and of the item with `.`, as
  `TLandrixGaebNode.OZ` of a bill does. `Rows[J]` is the row without the eleven leading blanks
  (the columns 12 to 80 of a record of REB-VB 23.003), `RawRows[J]` is `QTakeoff/@Row` as it
  stands in the document. `Qty` is `QtyDeterm/Qty` of the document, if it has one (`HasQty`);
  the library does not compute it from the rows.
- `FindItem(AOZ, ARNoIndex, AItem)` finds an item by OZ and index. Parts of digits only compare
  by value, as in a bill: `1.1.10` finds `01.01.0010`.
- The document refers to a bill of quantities. `Item.FindInBill(Bill, Node)` gives the item of
  a loaded bill with the same OZ and index, `QD.FindItemOf(Node, Item)` the take-off rows of an
  item of the bill. Both answer `gfrFound`, `gfrNotFound` or `gfrAmbiguous`, as `FindItem` of
  the bill. Whether the bill is the one the document was made for is for the caller to decide
  (`RefBoQName` is the name the document gives).
- `Date`, `MethodDescription`, `OrderDescription`, `ProjectDescription` and `RefBoQName` read
  and set the values of the document. Everything else is reached through `Document`; after a
  change of its structure (items or categories added or removed, `RNoPart` or `RNoIndex`
  changed) call `Refresh`, which builds the list again and frees the items handed out before.
- `SaveToFile` and `SaveToStream` write GAEB DA XML for `OutputTarget`: the target of the file,
  or 3.3 edition 2021-05 for a file of 3.3 edition 2019-11, which is read only. Nothing is
  converted: the document is written as it is and, by default, checked against the schema of
  the target.
- `LoadFromDA11File` and `LoadFromDA11Stream` take the options of the DA11 reader (character
  set, size limit). `Source` is the detection of the input.
- A bill of quantities is rejected with `ELandrixGaebError`.

## Quantity determination (X31)

From 1.7 the quantity determination (exchange phase 31, files `.x31`) is read into a syntax
model of its own: `LandrixGaebXmlReadQDFile`, `LandrixGaebXmlReadQDStream` and
`LandrixGaebXmlReadQDBuffer` (unit `LandrixGaebXmlReader`) return a `TLandrixGaebXmlGAEBQD`.
Read are GAEB DA XML 3.2 (2013-10), 3.3 (2019-11, 2021-05, 2023-01) and 3.4 (2026-09);
`LandrixGaebTargetIsSupportedQD` answers for a target.

```pascal
procedure Rows(ABody: TLandrixGaebXmlBoQBodyQD);
var
  I, J: Integer;
  Item: TLandrixGaebXmlItemQD;
begin
  { a body holds categories or an item list }
  for I := 0 to ABody.BoQCtgy.Count - 1 do
    Rows(ABody.BoQCtgy[I].BoQBody);
  if ABody.HasItemlist then
    for I := 0 to ABody.Itemlist.Item.Count - 1 do
    begin
      Item := ABody.Itemlist.Item[I];
      for J := 0 to Item.QtyDeterm.QDetermItem.Count - 1 do
        WriteLn(string(Item.RNoPart), ': ', string(Item.QtyDeterm.QDetermItem[J].QTakeoff.Row));
    end;
end;

Doc := LandrixGaebXmlReadQDFile('takeoff.x31', Diags, 0, Det);
try
  { Doc.QtyDeterm.QtyDetermInfo.MethodDescription: REB23003-1979 or REB23003-2009 }
  Rows(Doc.QtyDeterm.BoQ.BoQBody);
finally
  Doc.Free;
end;
```

The document refers to a bill of quantities and does not contain it: `QtyDeterm.BoQ` repeats
the breakdown (`BoQBkdn`), the categories and the items with their `RNoPart`, and an item
holds its take-off rows, if it has any (`QTakeoff/@Row`, 80 characters in the layout of REB-VB 23.003). The
rows are kept as text; the library does not evaluate them. `CtlgAttachment/Attachment/Data` is
kept as it stands in the file (`TLandrixXmlUtf8`), not decoded.

The model of the bill of quantities and its facade do not read these files:
`LandrixGaebXmlReadFile` and `TLandrixGaebBillOfQuantities.LoadFromFile` raise
`ELandrixGaebError` and name the functions above; in the same way `LandrixGaebXmlReadQDFile`
rejects a bill of quantities.

## DA11 (REB-VB 23.003)

From 1.7 a DA11 file, the quantity determination of REB-VB 23.003 in records of 80 columns, is
read into the model of the X31 (`TLandrixGaebXmlGAEBQD`, GAEB DA XML 3.3 edition 2021-05):
`LandrixGaebDA11ReadFile`, `LandrixGaebDA11ReadStream` and `LandrixGaebDA11ReadBuffer` (unit
`LandrixGaebDA11Reader`). `LandrixGaebDetectFile` reports such a file as `gfDA11` with the
edition of the REB-VB in `SourceVersion`.

```pascal
Doc := LandrixGaebDA11ReadFile('takeoff.d11', LandrixGaebDA11DefaultReadOptions, Diags, Det, Target);
try
  Doc.GAEBInfo.Date := '2026-12-23';   { required by the schema, DA11 has no date }
  LandrixGaebXmlWriteQDFile(Doc, Target, 'takeoff.x31', LandrixGaebXmlDefaultWriteOptions, Diags);
finally
  Doc.Free;
end;
```

| DA11 | X31 |
|---|---|
| record `00`, columns 3-10 (order) | `QtyDetermInfo/OrdDescr` |
| record `00`, columns 17-20 (edition of the REB-VB) | `QtyDetermInfo/MethodDescription` (`REB23003-2009`) |
| record `00`, columns 21-71 (heading) | `QtyDetermInfo/ProjDescr` |
| record `00`, columns 72-80 (OZ mask) | `BoQ/BoQBkdn`: one entry per placeholder `1` to `4` (`BoQLevel`), `P` (`Item`) and `I` (`Index`); an empty mask is `1122PPPPI` |
| record `11`, columns 3-11 (OZ) | the categories and the item: `RNoPart` per part of the mask, blanks read as zeros, `RNoIndex`; the records of one OZ are one item |
| record `11`, columns 12-80 | `QDetermItem/QTakeoff/@Row` behind eleven blanks; the rows of an item in file order |
| record `99` | accepted, not required, left out |

- Only edition 2009 of the REB-VB is read (record `00` says `2009`); a file of another edition,
  a file with an OZ mask that cannot be used and a file with a second record `00` raise
  `ELandrixGaebError`.
- The rows are text, as in an X31 file: the library does not evaluate them.
- An X31 groups the rows by item and the items by category. Records of one OZ that do not
  follow each other in the file come together in their item. An item stands in its category, in
  the order of the first records there; a category stands at the place of its first record. The
  order of the items and of the rows across items is therefore not the order of the file.
- `GAEBInfo/Date` stays missing (`GAEB-D11-001`): set it before writing or checking.
- The character set is decided as for GAEB 90 (`Charset` and `OemCodePage` of the options).
- The facade of the bill of quantities does not read DA11:
  `TLandrixGaebBillOfQuantities.LoadFromFile` raises `ELandrixGaebError` and names
  `TLandrixGaebQuantityDetermination.LoadFromFile` and the functions above.

| Rule | Severity | Meaning |
|---|---|---|
| `GAEB-D11-001` | information | `GAEBInfo/Date` stays missing |
| `GAEB-D11-002` | warning | records of another type than `00`, `11` and `99`, left out |
| `GAEB-D11-003` | error | record `11` with an OZ that is blank or does not fit the mask, left out |
| `GAEB-D11-004` | warning | control characters replaced by blanks |

The record reader is the one of GAEB 90 and reports what it finds under its rules
`GAEB-D90-FILE-001` to `005` (character set, line ends, record lengths, control bytes).
