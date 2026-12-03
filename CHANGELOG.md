# Changelog

All notable changes to this project are documented here: the changes
since the last release in this file, each release in a file of its own
under [docs/changelog](docs/changelog) (moved there when it is released).
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Changed

- LandrixXML 0.5.1 (Git submodule, was 0.4.0).

### Fixed

- GAEB 90: an item whose ordinal number differs from the next one only by its position
  in the field (item 1 index 2 against item 12 under the mask `PPI`) took the prices of
  the next item, which was lost.
- GAEB 90: the total of an item with a factor (`AUFABFAK`) is the amount after the
  discount (`GB` times the factor), as `IT` requires; it was the amount before.
- GAEB 90: characters other than 0 in the fill columns of the OZ mask are reported
  (GAEB-D90-MAP-013); two numbers that differ only there became one item silently.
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

### Security

- GAEB DA 2000: `LVGlied` beyond the seven levels of `BoQBkdn` are ignored and reported,
  and no more levels are derived from the ordinal numbers.
- Detection of GAEB DA XML reads only the first of repeated `Version`, `VersDate` and
  `DP` in `GAEBInfo`; each could add a message.


## Releases

- [1.4.0](docs/changelog/1.4.0.md) - 2026-11-16
- [1.3.0](docs/changelog/1.3.0.md) - 2026-11-15
- [1.2.0](docs/changelog/1.2.0.md) - 2026-11-13
- [1.1.0](docs/changelog/1.1.0.md) - 2026-11-13
- [1.0.0](docs/changelog/1.0.0.md) - 2026-11-12

[Unreleased]: https://github.com/LandrixSoftware/GAEB-for-Pascal/compare/v1.4.0...HEAD
