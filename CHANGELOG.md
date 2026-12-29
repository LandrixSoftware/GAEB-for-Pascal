# Changelog

All notable changes to this project are documented here: the changes
since the last release in this file, each release in a file of its own
under [docs/changelog](docs/changelog) (moved there when it is released).
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed

- LandrixXML 0.8.0 (Git submodule, was 0.6.3). The XSD validation may stop before 1000
  errors when the texts of the errors kept so far grow too large (`GAEB-XSD-002`).

### Fixed

- The sample file `tests/data/legacy-formats/takeoff.d11` has take-off rows in the layout of
  record `11` of REB-VB 23.003 (free formula `91`, address of sheet and line); before, its rows
  did not follow that layout.
- Documentation of DA11: an item stands in its category, in the order of the first records
  there, and a category at the place of its first record (the text said the item stands at the
  place of its first record). `docs/checking.md` lists the prefix `GAEB-D11-...`.

## Releases

- [1.7.0](docs/changelog/1.7.0.md) - 2026-12-23
- [1.6.0](docs/changelog/1.6.0.md) - 2026-12-21
- [1.5.0](docs/changelog/1.5.0.md) - 2026-12-20
- [1.4.0](docs/changelog/1.4.0.md) - 2026-11-16
- [1.3.0](docs/changelog/1.3.0.md) - 2026-11-15
- [1.2.0](docs/changelog/1.2.0.md) - 2026-11-13
- [1.1.0](docs/changelog/1.1.0.md) - 2026-11-13
- [1.0.0](docs/changelog/1.0.0.md) - 2026-11-12

[Unreleased]: https://github.com/LandrixSoftware/GAEB-for-Pascal/compare/v1.7.0...HEAD
