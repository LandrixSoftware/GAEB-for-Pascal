# Checking

[Deutsch](de/checking.md)

A GAEB file is checked in stages. Each stage adds findings to a `TLandrixGaebDiagnostics`;
the detection returns a record with `Accepted`, the other stages return `True` if they
found no error.

| Stage | Function | Unit | What |
|---|---|---|---|
| 1 | `LandrixGaebDetectFile` | `LandrixGaebDetect` | format, version, edition, phase from the beginning of the file; rejects input that must not be processed (size limit, document type declaration, not well-formed in the part it reads, unknown format); the whole file is checked for well-formedness by reading or by stage 2 |
| 2 | `LandrixGaebXmlCheckFile` | `LandrixGaebXmlCheck` | content models of the schema of the declared target: order and number of elements, simple types with all facets, ID and IDREF |
| 3 | `LandrixGaebCheckRules` | `LandrixGaebRules` | business rules of the phase on the syntax model |
| 4 | `LandrixGaebCheckPair` | `LandrixGaebRules` | pair rules between two documents: X83 -> X84, X84 -> X86, X86 -> X87 |

```pascal
Ok := LandrixGaebXmlCheckFile('bid.x84', Diags, 0, Det);
Doc := LandrixGaebXmlReadFile('bid.x84', Diags, 0, Det);
try
  Ok := LandrixGaebCheckRules(Doc, Det.Target, Diags) and Ok;
finally
  Doc.Free;
end;
Write(Diags.ToText);
```

Stages 2 and 3 cover GAEB DA XML 3.2, 3.3 and 3.4; for a file of 3.0 or 3.1 they raise
`ELandrixGaebError` instead of returning `False`: validate it against its own XSD or check the
conversion. A quantity determination (X31, from 1.7) has stage 2 and the validation against the
original schemas; there are no business rules and no pair rules for it.

The example [CheckGaeb](../examples/CheckGaeb/CheckGaeb.dpr) runs all stages and, with a
second file, the pair rules; with `-xsd=<folder>` also the validation against the original
schemas.

Stage 2 is not a general XML Schema validator: it knows exactly the schemas of the supported
targets. The reference stays the validation against the original schemas.

## Validation against the original schemas

`LandrixGaebXmlXsd` (from 1.1.0) validates against the original GAEB XSD files with the XML
Schema validator of LandrixXml. The schemas are not part of the library: download them from
gaeb.de into a folder of your own, for example with

```
pwsh tools/fetch-gaeb-xsd.ps1 -Folder C:\GAEB\Schemas
```

The script fetches the packages for GAEB DA XML 3.2 (2013-10), 3.3 (2021-05), 3.4 (2026-09) and 3.1
(2007-11 and 2009-12), the packages of the quantity determination (X31: 3.2, 3.3 2021-05 and
2023-01, 3.4) and checks every file against the SHA-256 the library knows. GAEB no longer offers 3.3
edition 2019-11 and 3.0 (2004-07); copy those schemas into the folder yourself if you need them
(3.0: `GAEB_DA_XML.xsd` with its `xml.xsd` and `xmldsig-core-schema.xsd` in a folder of its own).

```pascal
Schemas := TLandrixGaebXmlXsdSchemas.Create('C:\GAEB\Schemas');
try
  FileOk := LandrixGaebXmlXsdValidateFile(Schemas, 'bid.x84', Diags, 0, Det);
  { the bill as SaveToFile would write it, before saving }
  BillOk := LandrixGaebXmlXsdValidateBill(Schemas, Bill, Diags);
finally
  Schemas.Free;
end;
```

- A main schema (`GAEB_DA_XML_84_3.3_2021-05.xsd`) is searched by name anywhere below the
  folder; its Lib file must lie next to it. A main schema found twice is an error.
- Files of GAEB DA XML 3.0 and 3.1 (from 1.2.0) are validated as they are read, against their
  own original schemas: `ValidateFile`, `ValidateStream`, `ValidateBuffer` and `ValidateTarget`.
  One main schema serves several phases (X84 has its own); `xml.xsd` and
  `xmldsig-core-schema.xsd` must lie next to it. 3.0 and 3.1 (2007-11) both name their main
  schema `GAEB_DA_XML.xsd`: such a file is only used if it is the GAEB file of the version, a
  changed one is never assigned to a version by guessing. The checksums of 3.0 are those of a
  reference copy of an older GAEB distribution. `ValidateModel` and `ValidateBill` write first:
  they raise for a target that cannot be written (3.0, 3.1, 3.3/2019-11; a bill read from 3.0 or
  3.1 is validated as its `OutputTarget`, 3.3/2021-05).
- `False` always means the document is invalid (`ValidateModel`, `ValidateBill`: or the writer
  found an error). `ELandrixGaebError`: a missing or unloadable
  schema, input that detection rejects (not GAEB DA XML, also XML that is not well-formed in the
  part detection reads), a target without schema validation, a target that cannot be written
  (`ValidateModel`, `ValidateBill`). `ELandrixXmlError`: XML that is not well-formed after that
  part. `HasTarget` asks without loading.
- Findings are `GAEB-XSD-001` (error); the validator code (Xerces, e.g.
  `cvc-complex-type.2.4.a`) is in `XsdCode` of the diagnostic and in brackets in the message.
  Messages never quote values of the document. `GAEB-XSD-002` (warning) says that a part was
  not validated (the validator stops after 1000 errors, or earlier when the texts of the errors
  kept so far grow too large).
- A schema file that differs from the official file is used, with the warning `GAEB-XSD-003`
  on every validation; `Verify` compares all files of the folder.
- Schema documents are only read from inside the folder (the search does not follow links); the
  folder is trusted input. A
  `TLandrixGaebXmlXsdSchemas` keeps the loaded schemas: create it once, use one per thread.

The XSD validation complements stage 2, it does not replace it: stage 2 is faster and part of
every write.

## Checking a conversion

`LandrixGaebCheckConversion` (unit `LandrixGaebConversion`) checks what a bill becomes when it
is saved for another target, for example a file of GAEB DA XML 3.0 or 3.1, which is read only,
saved as 3.3. The bill is not changed and nothing is repaired.

```pascal
ReadDiags := TLandrixGaebDiagnostics.Create;
Diags := TLandrixGaebDiagnostics.Create;
Bill := nil;
try
  Bill := TLandrixGaebBillOfQuantities.LoadFromFile('old.x83', ReadDiags, 0);
  R := LandrixGaebCheckConversion(Bill, Bill.OutputTarget, Diags, nil);
  if not ReadDiags.HasErrors and (R.Writing = gcrPassed) and (R.Structure = gcrPassed) and
    (R.Rules <> gcrFailed) then
    Bill.SaveToFile('new.x83', nil);
finally
  Bill.Free;
  Diags.Free;
  ReadDiags.Free;
end;
```

- `Writing`: passed if nothing is lost when writing (`GAEB-WRT-001`, `-002`, `-004`); the
  output is written with `gwmBestEffort`, so it exists even with losses.
- `Structure`: stage 2 on exactly that output.
- `Rules`: the business rules of the output phase on the output as this library reads it back;
  they also run when an earlier check failed.
- Each state is `gcrPassed`, `gcrFailed` or `gcrNotRun`; a check that did not run is reported
  with `GAEB-CNV-002` and the reason. `GAEB-CNV-001`: a value holds characters XML cannot carry,
  nothing was written. `GAEB-CNV-003`: the output exceeds a limit of the XML reader (for
  example the nesting depth), `Structure` fails.
- The findings of reading the file stay in the list given to `LoadFromFile` (paths of the file);
  those of the conversion carry paths of the output. Findings of the writer and of the rules have no
  line; those of the content model check and of reading back have lines of the output.
- With a stream as last parameter the output is handed out, for example to save it or to
  validate exactly these bytes against the original schemas with
  `LandrixGaebXmlXsdValidateTarget`.

`CheckGaeb -convert=3.3 old.x83` prints the three states and both groups of findings.

## Diagnostics

Every finding has a stable rule identifier (`RuleId`), a severity (`gsInformation`,
`gsWarning`, `gsError`, `gsFatal`), the path of the element, line and column where known,
and an English message. Messages carry no values of the bill (texts, quantities, prices);
a few name the structure the input declares: a foreign namespace (its first 80 characters,
escaped as ASCII) and names of elements and attributes (their first 40 characters, escaped
as ASCII; the path holds the element names; GAEB-DET-008 passes on the message of the XML
parser, at most 200 characters, escaped as ASCII), so treat logs like the input. Reading and the content model check list at
most 1000 messages per rule; one more message of the rule gives the number of those not
listed.

| Prefix | Source |
|---|---|
| `GAEB-DET-...` | detection |
| `GAEB-XML-...` | reading |
| `GAEB-CHK-...` | content model check |
| `GAEB-WRT-...` | writing (losses, replaced values) |
| `GAEB-XSD-...` | XSD validation |
| `GAEB-CNV-...` | checking a conversion |
| `GAEB-BR-...` | business rules and pair rules (except the two below) |
| `GAEB-BR-D2000-...`, `GAEB-D2000-...` | reading GAEB DA 2000 (tolerances, mapping) |
| `GAEB-BR-D90-...`, `GAEB-D90-...` | reading GAEB 90 (tolerances, records, mapping) |
| `GAEB-D11-...` | reading DA11 ([Reading](reading.md#da11-reb-vb-23003)) |
| `GAEB-BOQ-...` | the facade (`LoadFromFile`, `LoadFromStream`) |
| `GAEB-PRC-...` | process functions |

`Diags.ToText` gives one line per finding for display; `ToWideText` keeps every character
of the paths on compilers whose `string` is not Unicode.

## The rule catalogue

`LandrixGaebRuleCount`, `LandrixGaebRuleAt(I)` and `LandrixGaebRuleIndex(ID)` list the rules
with identifier, title, severity, the phases they apply to, whether they need two documents,
and the section of the GAEB documentation they are based on. `LandrixGaebRuleSetVersion`
names the version of the rule set; it changes independently of the library version.

The rules rest on the GAEB documentation for 3.3 (edition 2023-01) and apply to 3.2, 3.3 and
3.4 alike. In the documentation for 3.4 (edition 2026-09) the rule table moved unchanged from
11.2.3 to 12.2.3; section 4.2.1 adds that the OZ structure and the numbering of the items
stay unchanged from request to bid, which the pair rules already check. The sustainability
values new in 3.4 have no rules yet.

Errors are violations that make a document ambiguous or its amounts wrong: OZ unique and
fitting the breakdown, quantities, lump sum and quantity to be determined, unit price
components, item totals and totals of categories and the bill (computed exactly, rounded
commercially), reference descriptions, execution descriptions, markup items, and between
request and bid the items, categories, digits of unit prices, totals and text complements.
Violations of form that real exporters produce are warnings. Between bid, award and order
confirmation prices may change in negotiation, so those pair rules are warnings.
