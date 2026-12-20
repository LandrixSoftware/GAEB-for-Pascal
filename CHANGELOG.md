# Changelog

All notable changes to this project are documented here: the changes
since the last release in this file, each release in a file of its own
under [docs/changelog](docs/changelog) (moved there when it is released).
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed

- LandrixXML 0.5.1 (Git submodule, was 0.4.0).

### Fixed

- GAEB DA 2000: a continuation line of a value whose text starts before the text column (after
  the `]` of the key) loses its leading white space only up to the column of the key; the
  indentation beyond it (a continued list item) was dropped. `[end]` alone on its line ends the
  value however it is indented.
- GAEB DA 2000: a plain text value that starts on the line after its key (`[Langtext]` alone on
  its line) got an empty first paragraph; the line break after the key is no paragraph now.
- `LandrixGaebXmlXsdValidateModel` and `LandrixGaebXmlXsdValidateBill` raise
  `ELandrixGaebError` for a `nil` document or bill, as the unit promises; they ended in an
  access violation.
- `LandrixGaebTargetIsSupported` is True only for the targets the reader, the check and the
  writer cover (DA 80 to 87 of 3.2/2013-10 and 3.3, reading also 3.0 and 3.1). It was True
  for time contracts, X31, invoices and the beta phases, which only detection knows, and its
  comment called 3.3/2023-01 X31 writable.
- GAEB DA XML 3.0: text directly in a paragraph of a label, outline or complement text
  (`tgpMLText`, mixed content in 3.0) was an error, and the space between two `span` was
  dropped ("Beton C25/30" became "BetonC25/30"). Both are read as text now; inside text,
  white space with a line break counts as one space, a text node of only such white space
  lays out the file and is left out.
- GAEB 90: an item whose ordinal number differs from the next one only by its position
  in the field (item 1 index 2 against item 12 under the mask `PPI`) took the prices of
  the next item, which was lost.
- GAEB 90: the total of an item with a factor (`AUFABFAK`) is the amount after the
  discount (`GB` times the factor), as `IT` requires; it was the amount before.
- GAEB 90: characters other than 0 in the fill columns of the OZ mask are reported
  (GAEB-D90-MAP-013); two numbers that differ only there became one item silently.
- GAEB 90: a character outside the BMP (an emoji in a UTF-8 file) is one column in the
  mapping as in the record reader: the levels of the ordinal number, its fill columns,
  the cuts to 20, 60 and 120 characters and the split of a party name into `Name1` and
  `Name2` counted UTF-16 units, which shifted the levels or cut a character in half; a
  code field holding such a character is reported (GAEB-D90-MAP-004) instead of being
  read as a space. `Name2` stays within 40 characters.
- GAEB 90 record reader: `NUL` padding behind the last line end or Ctrl-Z is padding
  (information), not `NUL` inside records (warning); a line blank in its 80 columns is a
  blank line even with characters after column 80; a record without a record number
  takes its place, so the next number is no break; records 99 at a wrong position are
  one message with a count; a record type of control characters before the record 00
  is not put into the message.
- `TLandrixGaebParty.Exists` is True for an owner or contractor without an address (the
  schema allows it); it was False whenever the address was missing.
- `LandrixGaebPlainText` keeps a table row on one line when its cells hold paragraphs or line
  breaks: inside a cell they are separated by a space instead of a line feed.
- GAEB-BR-PAIR-83-84-004 computes the total with the quantity of the request, as its title
  says; a quantity the bid states for an item with a fixed quantity (reported as
  GAEB-BR-PAIR-83-84-006) no longer decides.
- GAEB DA 2000 mapping: a file without `PrjInfo` no longer gets an empty `PrjInfo` (which
  lacks the required `NamePrj`); an X84 may leave it out.
- GAEB 90 mapping: an execution description (41) whose `AUSNR` holds letters is the target
  of the references of record 28 again (they were reported as missing; `PerfNo` stays empty,
  it takes digits only); a `KURZAN` of a sub description other than its short text is
  counted (GAEB-D90-MAP-015) as for an item; `ZEITANS` with more than two decimals is
  rounded to the two of `TimeQu` and reported (GAEB-D90-MAP-008), so that a phase with
  `TimeQu` can write it (an X83 has none).
- GAEB 90 mapping: a bill without its closing record 99 is reported (GAEB-D90-MAP-018);
  records of the bill after the first 99 (a second 99 too) are left out and counted
  (GAEB-D90-MAP-009) instead of being added to the closed bill, and a lot after 99 no
  longer makes the file one with lots.
- GAEB 90 record reader: a file of more than 8388608 records (many tiny lines) raises
  `ELandrixGaebError` instead of growing its record index without bound.
- Format detection of GAEB 90 cuts the first records as the record reader does: blank
  lines, `NUL` in a record and Ctrl-Z behind the last record no longer make a file the
  reader takes unrecognised; whether the file is UTF-8 is decided once for the buffer, so
  `SourcePhase` and `SourceVersion` of a one-byte file are read from the right columns.
- `LandrixGaebBuildAward`: a bid in another currency than the request, or with another
  `AwardInfo/BoQID`, raises `ELandrixGaebError` instead of being taken over; a cash discount of
  the bid is reported (GAEB-PRC-007, information) and items marked as not offered are reported
  (GAEB-PRC-008, warning); findings of the internal copy no longer carry line and column of
  that buffer. Where an element of the bid is left out (GAEB-PRC-001 to 003), the totals of
  the categories above it and of the bill and the amounts of markup items (`ITMarkup`, `IT`)
  and the totals of the categories above them are no longer taken from the bid; those totals and a
  category only in the request or with an ambiguous OZ get the `Total` computed from the award
  where it is known and fits (GAEB-PRC-009, warning). A decimal in a bidder's text complement
  where the request asks for an integer is left out and reported (GAEB-PRC-010, warning)
  instead of raising `ELandrixGaebError`. Prices and totals the request brings
  along (an imported bill keeps what its phase does not allow) are removed.
- `LandrixGaebApplyTotals` leaves a bill whose output target is an X83 and a document without
  a bill unchanged (result 0), as `LandrixGaebFillMissingTotals` does; both no longer write a
  sum that does not fit `Total` (at most 13 digits, at most two of them fraction digits):
  `LandrixGaebApplyTotals` counts it in its result, `LandrixGaebFillMissingTotals` reports it
  apart from the unknown sums (GAEB-PRC-006). A `TotAfterDisc` present is documented to stay and count as given.
- Award: a text complement or sub description without number no longer takes the values of
  number 0 of the bid; `0`, `00` and `-0` still match each other.
- GAEB DA 2000: a date or time that does not exist (31.02.2026, 25:99) is left out and
  reported (GAEB-BR-D2000-009) instead of being taken into the model.
- GAEB DA 2000: an ordinal number (of an item or a category) longer than the breakdown
  and a `LVGlied` without a usable `Laenge` are reported (GAEB-BR-D2000-015); the
  characters were cut off silently, so that two items could become one.
- GAEB DA 2000: bytes after the line of `#end[GAEB]` no longer decide the character set
  of the file.
- GAEB DA 2000: a key or object name holds letters, digits and `_` only; a line whose
  closing bracket is missing is a stray line (GAEB-BR-D2000-002) instead of taking text
  of the value as a key into the messages.
- GAEB DA 2000: byte 21 (and `&#21;`) is the paragraph sign; it was removed as a control
  character.
- `LandrixGaebFillMissingTotals` leaves a document without a bill (an award X86 without
  `BoQ`, after loading a GAEB DA 2000 or GAEB 90 award without bill as well) unchanged;
  it created an invalid `BoQ` with the total 0.
- `LandrixGaebXmlCheckBuffer`, `...Stream` and `...File` check against the namespace of
  the detected target, as `LandrixGaebXmlCheckTarget` does. A file with the namespace of
  another phase than its `DP` (only a warning GAEB-DET-006 of the detection) passed the
  check; the schema rejects it.
- Reading GAEB DA XML: a CDATA section of white space only between elements lays out the
  file, as in the content model check; it became a text node (GAEB-XML-007), and the
  document could not be saved.
- Writing GAEB DA XML: `Version`, `VersDate` or `DP` read as an empty element
  (`<DP/>`) and replaced by the value of the target is reported (GAEB-WRT-003), as a
  different value is.
- Writing GAEB DA XML: a decimal is padded to the fraction digits of its element only as
  far as the number keeps 18 digits; a longer number could not be read back.
- Writing GAEB DA XML in best-effort mode: an element with decimal content and
  attributes (`CtlgAssign/Quantity`) whose value has too many fraction digits is left
  out; it was written empty, which made the file invalid.
- Reading GAEB DA XML: an element that may occur once and was empty or invalid
  (`<Name1/>`, `<Qty/>`) counts as read; a later repetition is skipped and reported as one (GAEB-XML-004) instead of
  replacing it.
- Detection of GAEB DA XML: only `DP` in `Award` (or in the other elements whose type
  holds it) decides the phase; a stray `DP` elsewhere (`PrjInfo/DP`) did. Of a repeated
  `Version`, `VersDate` or `DP` in `GAEBInfo` the first counts, as for the reader.
- Detection of GAEB DA XML: the namespace `200706` with `GAEBInfo/Version` 3.0 is 3.1
  and reported (GAEB-DET-007); a 3.2+ namespace whose suffix names no phase
  (`.../DA99X/3.3`) is unknown (GAEB-DET-005) instead of a warning about the phase.
- `LandrixGaebDetectStream` and `LandrixGaebDetectFile` read the whole input (within the
  size limit) when an XML document is not detected from its first MiB, for example a
  long comment or white space before the root element; such a file was rejected.
- Detection of GAEB DA 2000 follows the objects as the parser does: a `#begin` without
  a valid name is ignored, a `#end` also closes objects left open inside it. The phase
  could be missed or differ from the one the reader found.
- `FindItem` and `FindCategory` find an OZ whose first part is empty (`.0010`); they built
  the key without the leading separator.
- Format detection: GAEB DA XML in UTF-16 big endian without byte order mark is
  recognised; the last, possibly cut line of a prefix no longer decides for GAEB 90.
- Detection of GAEB DA 2000 ends a value only at an `[end]` at the end of a line, as the
  parser does; an `[end]` inside a line could end the value early and a later line could
  set the phase. When the root object ends within the first MiB, a missing `Zeichensatz`
  is reported as missing (GAEB-DET-014), not as "not found at the beginning". As for the
  reader, the first `GAEBInfo` counts and the `DP` of the first `Vergabe`; a later
  `GAEBInfo` or another object before the `Vergabe` could set the character set or phase.
- Detection of GAEB DA XML: a 3.2 namespace with a phase that 3.2 does not have
  (`.../DA61/3.2`) is unknown (GAEB-DET-005).

### Security

- Reading and checking GAEB DA XML list at most 1000 messages per rule; a summary
  message counts the rest. A file with millions of unknown elements filled the memory
  with messages before.
- The namespace of a file is cut to 80 characters and escaped in the messages
  GAEB-DET-005, GAEB-XML-002 and GAEB-CHK-003; it could carry line breaks and any length. Namespaces
  that differ only in case are different namespaces now. Names of elements and attributes
  from the file are cut to 40 characters and escaped in GAEB-XML-001, -006, -008,
  GAEB-CHK-001, GAEB-CHK-003 and GAEB-CHK-004; GAEB-DET-008 passes on the message of
  the XML parser cut to 200 characters and escaped.
- Time that grew with the square of the input, now linear or n log n: long text
  content in many pieces (reader and check), many different child names of one element
  and many IDs in the check, many other namespaces, many labels in the pair rules, the
  order of the items in the tree of the processing (worst case of the sort), RTF
  bookmark names and the conversion of keys in GAEB DA 2000.
- GAEB DA 2000: `LVGlied` beyond the seven levels of `BoQBkdn` are ignored and reported,
  and no more levels are derived from the ordinal numbers.
- Detection of GAEB DA XML reads only the first of repeated `Version`, `VersDate` and
  `DP` in `GAEBInfo`; each could add a message.
- The bill of quantities no longer copies the OZ parts of every enclosing category into
  each item: one very long `RNoPart` of a category with many items below filled the memory.
  OZ parts longer than 64 characters and keys longer than 256 characters
  enter `OZKey` as `~` and a SHA-256 value; equal OZs still match, `OZ` and the rules see
  the parts unchanged.


## Releases

- [1.4.0](docs/changelog/1.4.0.md) - 2026-11-16
- [1.3.0](docs/changelog/1.3.0.md) - 2026-11-15
- [1.2.0](docs/changelog/1.2.0.md) - 2026-11-13
- [1.1.0](docs/changelog/1.1.0.md) - 2026-11-13
- [1.0.0](docs/changelog/1.0.0.md) - 2026-11-12

[Unreleased]: https://github.com/LandrixSoftware/GAEB-for-Pascal/compare/v1.4.0...HEAD
