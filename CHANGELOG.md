# Changelog

All notable changes to this project are documented here: the changes
since the last release in this file, each release in a file of its own
under [docs/changelog](docs/changelog) (moved there when it is released).
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Quantity determination (GAEB DA XML exchange phase 31, files `.x31`): a syntax model of its
  own, `TLandrixGaebXmlGAEBQD` (unit `LandrixGaebXmlModel`), generated from the schemas of 3.2
  (2013-10), 3.3 (2019-11, 2021-05, 2023-01) and 3.4 (2026-09). `LandrixGaebXmlReadQDFile`,
  `LandrixGaebXmlReadQDStream` and `LandrixGaebXmlReadQDBuffer` read it,
  `LandrixGaebXmlWriteQDFile`, `LandrixGaebXmlWriteQDStream`, `LandrixGaebXmlWriteQDUtf8` and
  `LandrixGaebXmlWriteQDCollect` write it (3.3 edition 2019-11 is read only, as for the bill of
  quantities). `LandrixGaebTargetIsSupportedQD` answers for a target;
  `LandrixGaebTargetIsSupported` still describes the bill of quantities model only.
- `LandrixGaebXmlCheckFile`, `LandrixGaebXmlCheckStream` and `LandrixGaebXmlCheckBuffer` check
  the content models of X31 documents; `LandrixGaebXmlCheckModelQD` checks a model before it is
  written.
- `LandrixGaebXmlXsd` validates X31 documents against their original schemas;
  `LandrixGaebXmlXsdValidateModelQD` validates a model as it would be written.
  `tools/fetch-gaeb-xsd.ps1` also fetches the packages of the quantity determination.
- DA11 files (quantity determination of REB-VB 23.003, edition 2009, records of 80 columns) are
  read into the X31 model: `LandrixGaebDA11ReadFile`, `LandrixGaebDA11ReadStream` and
  `LandrixGaebDA11ReadBuffer` (unit `LandrixGaebDA11Reader`). The OZ mask of record `00` becomes
  the breakdown, the records `11` of one OZ become the take-off rows of one item. The detection
  reports such a file as `gfDA11` (new value of `TLandrixGaebFormat`) with the edition of the
  REB-VB in `SourceVersion`; `TLandrixGaebBillOfQuantities.LoadFromFile` rejects it and names
  the reader.
- `TLandrixGaebQuantityDetermination` (new unit `LandrixGaebQtyDeterm`), a facade over the
  quantity determination: it loads an X31 or a DA11 file, gives the items as a flat list with
  OZ, index, take-off rows and quantity (`TLandrixGaebTakeoffItem`), finds an item by its OZ
  (`FindItem`), matches the items with a loaded bill of quantities (`FindInBill`, `FindItemOf`)
  and saves the document as X31.

### Changed

- `LandrixGaebXmlReadFile`, `LandrixGaebXmlReadStream` and `LandrixGaebXmlReadBuffer` (and with
  them the facade) name the functions to use when they are given a quantity determination,
  instead of the general "not supported for reading".

## Releases

- [1.6.0](docs/changelog/1.6.0.md) - 2026-12-21
- [1.5.0](docs/changelog/1.5.0.md) - 2026-12-20
- [1.4.0](docs/changelog/1.4.0.md) - 2026-11-16
- [1.3.0](docs/changelog/1.3.0.md) - 2026-11-15
- [1.2.0](docs/changelog/1.2.0.md) - 2026-11-13
- [1.1.0](docs/changelog/1.1.0.md) - 2026-11-13
- [1.0.0](docs/changelog/1.0.0.md) - 2026-11-12

[Unreleased]: https://github.com/LandrixSoftware/GAEB-for-Pascal/compare/v1.6.0...HEAD
