# Changelog

All notable changes to this project are documented here: the changes
since the last release in this file, each release in a file of its own
under [docs/changelog](docs/changelog) (moved there when it is released).
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- GAEB DA XML 3.4 (edition 2026-09), DA 80 to 87: read, checked against its content models,
  validated against its XSD and written (`gv34`, new edition value `ge2026_09`). The syntax
  model unites 3.2, 3.3 and 3.4: new classes for the sustainability values of 3.4
  (`TLandrixGaebXmlSustainability` at the item, `TLandrixGaebXmlCtlgSustainability` in
  `BoQInfo`, indicators and life cycle stages), the hold-out type `DismantleUseItem`, and
  `TimeQu` with three fraction digits in 3.4 (two in 3.2 and 3.3). The float values of the
  indicators (`Value`, `ConversionFactor`) are kept as text, exactly as read and written.
  Writing such a document as 3.2 or 3.3 reports what the target does not have: elements as
  `GAEB-WRT-001`, a third fraction digit of `TimeQu` as `GAEB-WRT-002` (unless `PreserveScale`), and the check of the
  output reports `DismantleUseItem` as an invalid value (`GAEB-CHK-006`). The 3.4 beta
  (2026-03) is still detected only.
- Sustainability values of GAEB DA XML 3.4 in the business model: an item has
  `SustainabilityIndicatorCount`, `SustainabilityIndicators`, `FindSustainabilityIndicator`,
  `AddSustainabilityIndicator` and `RemoveSustainabilityIndicator`; an indicator
  (`TLandrixGaebSustainabilityIndicator`) has its key, value, unit, conversion factor, source,
  comment and life cycle stages (`TLandrixGaebLifeCycleStage`); the bill reads and changes the
  catalogue of the indicator keys (`SustainabilityCatalogCount`, `SustainabilityCatalog`,
  `FindSustainabilityCatalog`, `SetSustainabilityCatalog`, `RemoveSustainabilityCatalog`).
  The values stay text as written and are read as their exact decimal value with a status
  (`TLandrixGaebFloatStatus`: absent, ok, invalid, not finite, out of range); a missing
  conversion factor is reported as absent, not assumed. `LandrixGaebFloatToDecimal` classifies
  any `xs:float` text the same way and gives its exact decimal value when the status is ok.
- `TLandrixGaebXmlNode.UnmarkEmpty` removes the mark of an element or attribute written empty.
- `tools/fetch-gaeb-xsd.ps1` also fetches the schemas of 3.4 (2026-09).

### Changed

- `LandrixGaebPlainText` (and with it `ShortText` and `LongText`) writes an empty paragraph
  outside a table as an empty line, not at the start or the end of the text. The paragraph
  spacing of GAEB 90 long texts, which the reader keeps as empty paragraphs, now shows in
  the plain text.

## Releases

- [1.5.0](docs/changelog/1.5.0.md) - 2026-12-20
- [1.4.0](docs/changelog/1.4.0.md) - 2026-11-16
- [1.3.0](docs/changelog/1.3.0.md) - 2026-11-15
- [1.2.0](docs/changelog/1.2.0.md) - 2026-11-13
- [1.1.0](docs/changelog/1.1.0.md) - 2026-11-13
- [1.0.0](docs/changelog/1.0.0.md) - 2026-11-12

[Unreleased]: https://github.com/LandrixSoftware/GAEB-for-Pascal/compare/v1.5.0...HEAD
