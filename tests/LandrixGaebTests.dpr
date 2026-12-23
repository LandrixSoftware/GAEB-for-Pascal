{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Console test runner. Exit code 0 = all tests passed.

  Usage: LandrixGaebTests [repository-root] [-filter=Prefix] [-full]
    [-export=Folder]

  -full: the local tests use the complete corpus tests/data/local-full/
  instead of the selection tests/data/local/.
  Each local test prints its summary lines (Local.<Name>: ...); if the corpus
  folder holds expected-summaries.txt, each line must equal the line there with
  the same key and position (the n-th line of a key against its n-th line), and
  summaries.actual.txt receives the lines of the run (see LocalSummary).
  -export: the XSD tests write every document they validate to Folder
  (see LandrixGaebTestXsd; used by tools/release-check.ps1). }

program LandrixGaebTests;

{$I LandrixGaeb.inc}

{$IFDEF MSWINDOWS}
  {$APPTYPE CONSOLE}
{$ENDIF}

uses
  SysUtils,
  LandrixGaebTestFramework,
  LandrixGaebTestSelf,
  LandrixGaebTestTypes,
  LandrixGaebTestDetect,
  LandrixGaebTestDA2000Parser,
  LandrixGaebTestDA2000Text,
  LandrixGaebTestDA2000Mapping,
  LandrixGaebTestDA2000Reader,
  LandrixGaebTestDA2000Accept,
  LandrixGaebTestDA90Parser,
  LandrixGaebTestDA90Mapping,
  LandrixGaebTestDA90Reader,
  LandrixGaebTestDA11,
  LandrixGaebTestQtyDeterm,
  LandrixGaebTestXmlModel,
  LandrixGaebTestXmlReader,
  LandrixGaebTestXmlWriter,
  LandrixGaebTestXmlCheck,
  LandrixGaebTestRules,
  LandrixGaebTestNoValues,
  LandrixGaebTestLegacy,
  LandrixGaebTestXsd,
  LandrixGaebTestCoverage,
  LandrixGaebTestRoundTrip,
  LandrixGaebTestProcess,
  LandrixGaebTestBoQ,
  LandrixGaebTestXml3x,
  LandrixGaebTestConversion;

function FilterParam: string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to ParamCount do
    if Copy(ParamStr(I), 1, 8) = '-filter=' then
      Result := Copy(ParamStr(I), 9, MaxInt);
end;

begin
  LandrixGaebTestSelf.Register;
  LandrixGaebTestTypes.Register;
  LandrixGaebTestDetect.Register;
  LandrixGaebTestDA2000Parser.Register;
  LandrixGaebTestDA2000Text.Register;
  LandrixGaebTestDA2000Mapping.Register;
  LandrixGaebTestDA2000Reader.Register;
  LandrixGaebTestDA2000Accept.Register;
  LandrixGaebTestDA90Parser.Register;
  LandrixGaebTestDA90Mapping.Register;
  LandrixGaebTestDA90Reader.Register;
  LandrixGaebTestDA11.Register;
  LandrixGaebTestQtyDeterm.Register;
  LandrixGaebTestXmlModel.Register;
  LandrixGaebTestXmlReader.Register;
  LandrixGaebTestXmlWriter.Register;
  LandrixGaebTestXmlCheck.Register;
  LandrixGaebTestRules.Register;
  LandrixGaebTestLegacy.Register;
  LandrixGaebTestXsd.Register;
  LandrixGaebTestCoverage.Register;
  LandrixGaebTestRoundTrip.Register;
  LandrixGaebTestProcess.Register;
  LandrixGaebTestBoQ.Register;
  LandrixGaebTestXml3x.Register;
  LandrixGaebTestConversion.Register;
  ExitCode := RunAllTests(FilterParam);
end.
