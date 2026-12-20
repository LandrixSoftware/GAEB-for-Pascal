{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Tests of LandrixGaebDetect: synthetic samples, and the local corpus under
  tests/data/local (skipped when missing). The local tests print file names
  and results only, never file content. }

unit LandrixGaebTestDetect;

{$I LandrixGaeb.inc}

interface

procedure Register;

implementation

uses
  SysUtils,
  Classes,
  LandrixXmlReader,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebDetect,
  LandrixGaebTestFramework;

const
  { Bytes the detection examines (the constant of LandrixGaebDetect, which
    is internal). }
  DetectPrefixSize = 1024 * 1024;

const
  CRLF = #13#10;

{ A GAEB 90 record: record type, content, record number in columns 75-80. }
function Record90(const TypeAndText: AnsiString; Number: Integer): AnsiString;
var
  Num: AnsiString;
begin
  Result := TypeAndText;
  while Length(Result) < 74 do
    Result := Result + ' ';
  Result := Copy(Result, 1, 74);
  Num := '';
  repeat
    Num := AnsiChar(Ord('0') + Number mod 10) + Num;
    Number := Number div 10;
  until Number = 0;
  while Length(Num) < 6 do
    Num := '0' + Num;
  Result := Result + Num;
end;

function Detect(const S: AnsiString; Diags: TLandrixGaebDiagnostics): TLandrixGaebDetection;
begin
  if S = '' then
    Result := LandrixGaebDetectBuffer(nil, 0, False, Diags)
  else
    Result := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, Diags);
end;

{ A minimal GAEB DA XML document whose DP sits in the element Container. }
function XmlIn(const Ns, Version, VersDate, Container, DP: AnsiString): AnsiString;
begin
  Result := '<?xml version="1.0" encoding="UTF-8"?>' + CRLF +
    '<GAEB xmlns="' + Ns + '">' + CRLF +
    '  <GAEBInfo><Version>' + Version + '</Version><VersDate>' + VersDate +
    '</VersDate><ProgSystem>Test</ProgSystem></GAEBInfo>' + CRLF +
    '  <PrjInfo><NamePrj>P</NamePrj></PrjInfo>' + CRLF +
    '  <' + Container + '><DP>' + DP + '</DP></' + Container + '>' + CRLF +
    '</GAEB>' + CRLF;
end;

function Xml(const Ns, Version, VersDate, DP: AnsiString): AnsiString;
begin
  Result := XmlIn(Ns, Version, VersDate, 'Award', DP);
end;

procedure TestFormatFirstBytes;
var
  S: AnsiString;
begin
  S := '';
  Check(LandrixGaebDetectFormat(nil, 0) = gfUnknown, 'empty');
  S := '<?xml version="1.0"?><GAEB/>';
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfXml, 'XML');
  S := #$EF#$BB#$BF + '  ' + CRLF + '<GAEB/>';
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfXml, 'XML with UTF-8 BOM and white space');
  S := #$FF#$FE + '<'#0'G'#0;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfXml, 'XML in UTF-16 LE');
  S := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA2000, 'GAEB 2000');
  S := '#BEGIN[GAEB]' + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA2000, 'GAEB 2000 keywords are case-insensitive');
  S := Record90('00        83', 1) + CRLF + Record90('01Test', 2) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'GAEB 90');
  S := Record90('T0', 1) + CRLF + Record90('T1Text', 2) + CRLF + Record90('T9', 3) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'GAEB 90 with text records');
  S := Record90('00        83', 1) + #13#13#10 + Record90('01Test', 2) + #13#13#10;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'GAEB 90 with CR CR LF');
  S := Record90('00        83', 1) + #0#0 + Record90('01Test', 2) + #26;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'GAEB 90 with NUL glued records and Ctrl-Z');
  S := #9'  foreign first line   011577' + CRLF + Record90('26Text', 11578) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'GAEB 90 split part with foreign first line');
  S := 'Hello world' + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfUnknown, 'plain text');
  S := Copy(Record90('00        83', 1), 1, 79) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfUnknown, '79 columns are no GAEB 90 record');
  S := #0'<'#0'?'#0'x';
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfXml, 'XML in UTF-16 BE without BOM');
  S := #0'<' + CRLF + Record90('00        83', 1) + CRLF + Record90('01Test', 2) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, '00 3C without a name is no UTF-16 XML');
  { a prefix whose only record is its last line: the line may go on }
  S := 'Hello' + CRLF + Record90('00        83', 1);
  Check(LandrixGaebDetectFormat(Pointer(S), Length(S)) = gfDA90, 'the whole input ends with the record');
  Check(LandrixGaebDetectBuffer(Pointer(S), Length(S), True, nil).Format = gfUnknown,
    'the last line of a prefix is no record');
end;

procedure TestXml33;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '83'), Diags);
    Check(R.Accepted, 'accepted');
    Check(R.Format = gfXml, 'format');
    Check(R.Target.Version = gv33, 'version');
    Check(R.Target.Edition = ge2021_05, 'edition');
    Check(R.Target.Phase = gp83, 'phase');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
  finally
    Diags.Free;
  end;
end;

procedure TestXmlDPDecidesSubPhase;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA50/3.3', '3.3', '2019-11', '50.2'), Diags);
    Check(R.Target.Phase = gp50_2, '50.2 from DP');
    Check(R.Target.Edition = ge2019_11, 'edition 2019-11');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
  finally
    Diags.Free;
  end;
end;

procedure TestXmlMismatches;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.2', '3.3', '2013-10', '84'), Diags);
    Check(R.Accepted, 'mismatches are warnings, the file is accepted');
    Check(R.Target.Version = gv32, 'the namespace decides the version');
    Check(R.Target.Phase = gp84, 'DP decides the phase');
    CheckEquals(1, Diags.CountOf('GAEB-DET-006'), 'DP/namespace mismatch reported');
    CheckEquals(1, Diags.CountOf('GAEB-DET-007'), 'Version/namespace mismatch reported');
  finally
    Diags.Free;
  end;
end;

{ Version, VersDate or DP with child elements: well-formed XML, but no
  value; reported with GAEB-DET-011, never as not well-formed. }
procedure TestXmlValueWithChildren;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '<b/>3.3', '2021-05', '83'), Diags);
    Check(R.Accepted, 'Version with a child: accepted');
    CheckEquals(0, Diags.CountOf('GAEB-DET-008'), 'Version with a child: not reported as not well-formed');
    CheckEquals(1, Diags.CountOf('GAEB-DET-011'), 'Version with a child: GAEB-DET-011');
    Check((R.Target.Version = gv33) and (R.Target.Phase = gp83), 'Version with a child: namespace and DP decide');
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '<b>2021-05</b>', '83'), Diags);
    Check(R.Accepted, 'VersDate with a child: accepted');
    CheckEquals(1, Diags.CountOf('GAEB-DET-011'), 'VersDate with a child: GAEB-DET-011');
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '<b>83</b>'), Diags);
    Check(R.Accepted, 'DP with a child: accepted');
    CheckEquals(0, Diags.CountOf('GAEB-DET-008'), 'DP with a child: not reported as not well-formed');
    CheckEquals(1, Diags.CountOf('GAEB-DET-011'), 'DP with a child: GAEB-DET-011');
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200407', '<b/>', '2009-12', '83'), Diags);
    CheckEquals(0, Diags.CountOf('GAEB-DET-008'), '3.1 Version with a child: not reported as not well-formed');
    CheckEquals(1, Diags.CountOf('GAEB-DET-011'), '3.1 Version with a child: GAEB-DET-011');
  finally
    Diags.Free;
  end;
end;

procedure TestXml31;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200407', '3.1', '2009-12', '86'), Diags);
    Check(R.Target.Version = gv31, '3.1 from GAEBInfo/Version');
    Check(R.Target.Edition = ge2009_12, 'edition 2009-12');
    Check(R.Target.Phase = gp86, 'phase 86');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
    { 3.0 and 3.1/2007-11 leave VersDate free; the samples carry other dates }
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200407', '3.0', '2004-08', '83'), Diags);
    Check((R.Target.Version = gv30) and (R.Target.Edition = ge2004_07), '3.0 with VersDate 2004-08');
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200407', '3.1', '2007-06', '83'), Diags);
    Check((R.Target.Version = gv31) and (R.Target.Edition = ge2007_11), '3.1 with VersDate 2007-06');
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200706', '3.1', '2007-06', '93'), Diags);
    Check((R.Target.Version = gv31) and (R.Target.Phase = gp93), '3.1 trade');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200407', '3.2', '2013-10', '83'), Diags);
    Check(R.Target.Version = gvUnknown, 'foreign Version with 200407 leaves the version open');
    CheckEquals(1, Diags.CountOf('GAEB-DET-007'), 'foreign Version reported');
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200706', '', '2007-06', '93'), Diags);
    Check(R.Target.Version = gv31, '200706 means 3.1');
    CheckEquals(0, Diags.CountOf('GAEB-DET-007'), 'missing Version is no mismatch');
    CheckEquals(1, Diags.CountOf('GAEB-DET-009'), 'missing Version reported');
  finally
    Diags.Free;
  end;
end;

procedure TestXmlDPLocations;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(XmlIn('http://www.gaeb.de/GAEB_DA_XML/DA31/3.3', '3.3', '2023-01', 'QtyDeterm', '31'), Diags);
    Check((R.Target.Phase = gp31) and (R.Target.Edition = ge2023_01), 'X31 QtyDeterm/DP');
    R := Detect(XmlIn('http://www.gaeb.de/GAEB_DA_XML/DA89B/3.3', '3.3', '2021-05', 'Invoice', '89B'), Diags);
    Check(R.Target.Phase = gp89B, 'X89B Invoice/DP');
    R := Detect(XmlIn('http://www.gaeb.de/GAEB_DA_XML/DA50/3.3', '3.3', '2021-05', 'ElementalCosting', '50.1'), Diags);
    Check(R.Target.Phase = gp50_1, 'X50 ElementalCosting/DP');
    R := Detect(XmlIn('http://www.gaeb.de/GAEB_DA_XML/DA84P/3.3', '3.3', '2021-05', 'SC_Evaluation', '84P'), Diags);
    Check(R.Target.Phase = gp84P, 'X84P SC_Evaluation/DP');
    R := Detect(XmlIn('http://www.gaeb.de/GAEB_DA_XML/DA96/3.3', '3.3', '2021-05', 'Order', '96'), Diags);
    Check(R.Target.Phase = gp96, 'X96 Order/DP');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
    { X61 (beta) carries DP in GAEBInfo }
    R := Detect('<?xml version="1.0" encoding="UTF-8"?>' + CRLF +
      '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA61/3.3">' + CRLF +
      '  <GAEBInfo><DP>61</DP><Version>3.3</Version><VersDate>2021-05</VersDate>' +
      '<ProgSystem>Test</ProgSystem></GAEBInfo>' + CRLF +
      '  <PrjInfo><NamePrj>P</NamePrj></PrjInfo>' + CRLF + '</GAEB>' + CRLF, Diags);
    Check((R.Target.Phase = gp61) and (R.Target.Edition = ge2021_05), 'X61 GAEBInfo/DP');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics for X61: ' + Diags.ToText);
    { elements of a vendor namespace before the DP are skipped }
    R := Detect('<?xml version="1.0" encoding="UTF-8"?>' + CRLF +
      '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3" xmlns:v="urn:vendor">' + CRLF +
      '  <GAEBInfo><Version>3.3</Version><VersDate>2021-05</VersDate></GAEBInfo>' + CRLF +
      '  <v:Extra><DP xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3">84</DP></v:Extra>' + CRLF +
      '  <Award><DP>83</DP></Award>' + CRLF + '</GAEB>' + CRLF, Diags);
    Check(R.Target.Phase = gp83, 'vendor element skipped');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics with vendor element: ' + Diags.ToText);
  finally
    Diags.Free;
  end;
end;

{ A document larger than the detection prefix whose prefix ends inside a
  two-byte UTF-8 character must still be accepted. }
procedure TestXmlTruncatedPrefix;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  Stream: TMemoryStream;
  Head, Tail, S: AnsiString;
  I, Start: Integer;
begin
  Head := '<?xml version="1.0" encoding="UTF-8"?>' + CRLF +
    '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3">' + CRLF +
    '  <GAEBInfo><Version>3.3</Version><VersDate>2021-05</VersDate></GAEBInfo>' + CRLF +
    '  <Award><DP>83</DP><Text>';
  { the lead byte of a character must sit at the last byte of the prefix }
  if (DetectPrefixSize - 1 - Length(Head)) mod 2 <> 0 then
    Head := Head + ' ';
  Tail := '</Text></Award>' + CRLF + '</GAEB>' + CRLF;
  S := '';
  SetLength(S, DetectPrefixSize + 1000);
  for I := 1 to Length(Head) do
    S[I] := Head[I];
  Start := Length(Head) + 1;
  I := Start;
  while I + 1 <= Length(S) - Length(Tail) do
  begin
    S[I] := #$C3;
    S[I + 1] := #$A4;
    Inc(I, 2);
  end;
  SetLength(S, I - 1);
  S := S + Tail;
  Check(S[DetectPrefixSize] = #$C3, 'prefix ends after a lead byte');
  Diags := TLandrixGaebDiagnostics.Create;
  Stream := TMemoryStream.Create;
  try
    Stream.WriteBuffer(S[1], Length(S));
    Stream.Position := 0;
    R := LandrixGaebDetectStream(Stream, Diags, 0);
    Check(R.Accepted, 'accepted: ' + Diags.ToText);
    Check((R.Target.Version = gv33) and (R.Target.Phase = gp83), 'target');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
  finally
    Stream.Free;
    Diags.Free;
  end;
end;

procedure TestXmlRejected;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect('<?xml version="1.0"?><!DOCTYPE GAEB [<!ENTITY a "b">]><GAEB/>', Diags);
    Check(not R.Accepted, 'DOCTYPE rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-003'), 'DOCTYPE reported');
    Diags.Clear;
    R := Detect('<?xml version="1.0"?><GAEB><GAEBInfo></GAEB>', Diags);
    Check(not R.Accepted, 'not well-formed rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-008'), 'not well-formed reported');
    Diags.Clear;
    R := Detect('<?xml version="1.0"?><Invoice xmlns="urn:x"/>', Diags);
    Check(not R.Accepted, 'wrong root rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-004'), 'wrong root reported');
    Diags.Clear;
    R := Detect(Xml('urn:unknown', '3.3', '2021-05', '83'), Diags);
    Check(not R.Accepted, 'unknown namespace rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-005'), 'unknown namespace reported');
    Diags.Clear;
    R := Detect(Xml('urn:' + RepeatBytes('x', 500), '3.3', '2021-05', '83'), Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-005'), 'long namespace reported');
    Check(Length(Diags[0].Message) < 200, 'long namespace cut in the message: ' + Diags.ToText);
    Diags.Clear;
    R := Detect('<?xml version="1.0"?><GAEB><GAEBInfo><Version>3.3</Version></GAEBInfo></GAEB>', Diags);
    Check(not R.Accepted, 'GAEB without namespace rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-005'), 'missing namespace reported');
    Diags.Clear;
    R := Detect('', Diags);
    Check(not R.Accepted, 'empty input rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-002'), 'empty input reported');
  finally
    Diags.Free;
  end;
end;

procedure TestSizeLimit;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  Stream: TMemoryStream;
  S: AnsiString;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  Stream := TMemoryStream.Create;
  try
    S := Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '83');
    Stream.WriteBuffer(S[1], Length(S));
    Stream.Position := 0;
    R := LandrixGaebDetectStream(Stream, Diags, Int64(Length(S)) - 1);
    Check(not R.Accepted, 'larger than the limit');
    CheckEquals(1, Diags.CountOf('GAEB-DET-001'), 'size limit reported');
    CheckEquals(0, Integer(Stream.Position), 'stream position restored');
    Diags.Clear;
    R := LandrixGaebDetectStream(Stream, Diags, Length(S));
    Check(R.Accepted and (R.Target.Phase = gp83), 'exactly at the limit');
  finally
    Stream.Free;
    Diags.Free;
  end;
end;

{ ---- GAEB DA 2000 header ---- }

{ A minimal GAEB DA 2000 file; Info is the content of GAEBInfo, Main the
  main object with its content. }
function DA2000(const Info, Main, MainContent: AnsiString): AnsiString;
begin
  Result := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF + Info +
    '  #end[GAEBInfo]' + CRLF + '  #begin[PrjInfo]' + CRLF +
    '    [Name]P[end]' + CRLF + '  #end[PrjInfo]' + CRLF +
    '  #begin[' + Main + ']' + CRLF + MainContent + '  #end[' + Main + ']' + CRLF +
    '#end[GAEB]' + CRLF;
end;

function Info2000(const Version, Charset: AnsiString): AnsiString;
begin
  Result := '    [Version]' + Version + '[end]' + CRLF +
    '    [ProgSystem]Test[end]' + CRLF;
  if Charset <> '' then
    Result := Result + '    [Zeichensatz]' + Charset + '[end]' + CRLF;
end;

procedure TestDA2000Header;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe',
      '    [DP]83[end]' + CRLF + '    #begin[LV]' + CRLF + '    #end[LV]' + CRLF), Diags);
    Check(R.Accepted and (R.Format = gfDA2000), 'accepted');
    CheckEqualsStr('1.2', R.SourceVersion, 'version');
    CheckEqualsStr('83', R.SourcePhase, 'phase');
    Check(R.SourceCharset = gcsAnsi, 'charset');
    Check(R.Target.Version = gvUnknown, 'Target stays XML only');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);

    { keywords are case-insensitive; LVKatalog carries DP as well }
    Diags.Clear;
    R := Detect(DA2000('    [VERSION] 1.0 [END]' + CRLF + '    [zeichensatz]oem[end]' + CRLF,
      'LVKatalog', '    [dp]80[end]' + CRLF), Diags);
    CheckEqualsStr('1.0', R.SourceVersion, 'version trimmed, any case');
    CheckEqualsStr('80', R.SourcePhase, 'phase in LVKatalog');
    Check(R.SourceCharset = gcsOem, 'charset in any case');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics in any case: ' + Diags.ToText);

    { phases without an XML counterpart are detected, not rejected }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.1', 'ANSI'), 'KostErm', '    [DP]50[end]' + CRLF), Diags);
    Check(R.Accepted, 'phase 50 accepted by the detection');
    CheckEqualsStr('50', R.SourcePhase, 'phase 50');
    CheckEquals(0, Integer(Diags.Count), 'phase 50 is a GAEB DA 2000 phase');
  finally
    Diags.Free;
  end;
end;

{ Severity of the first entry with this rule; gsInformation if none, so
  callers check the count as well. }
function SeverityOf(Diags: TLandrixGaebDiagnostics; const RuleId: string): TLandrixGaebSeverity;
var
  I: Integer;
begin
  Result := gsInformation;
  for I := 0 to Integer(Diags.Count) - 1 do
    if Diags[I].RuleId = RuleId then
    begin
      Result := Diags[I].Severity;
      Exit;
    end;
end;

function Repeated(C: AnsiChar; N: Integer): AnsiString;
begin
  Result := '';
  while Length(Result) < N do
    Result := Result + C;
end;

{ S with every CR LF replaced by ALineEnd. }
function WithLineEnd(const S, ALineEnd: AnsiString): AnsiString;
var
  I: Integer;
begin
  Result := '';
  I := 1;
  while I <= Length(S) do
    if (S[I] = #13) and (I < Length(S)) and (S[I + 1] = #10) then
    begin
      Result := Result + ALineEnd;
      Inc(I, 2);
    end
    else
    begin
      Result := Result + S[I];
      Inc(I);
    end;
end;

procedure TestDA2000LineEnds;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  S: AnsiString;
  I: Integer;
const
  Ends: array[0..2] of AnsiString = (#10, #13, #13#13#10);
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    S := DA2000(Info2000('1.1', 'OEM'), 'Vergabe', '    [DP]86[end]' + CRLF);
    for I := 0 to 2 do
    begin
      Diags.Clear;
      R := Detect(WithLineEnd(S, Ends[I]), Diags);
      Check((R.SourceVersion = '1.1') and (R.SourcePhase = '86') and (R.SourceCharset = gcsOem),
        'line end variant ' + IntToStr(I));
      CheckEquals(0, Integer(Diags.Count), 'line end variant ' + IntToStr(I) + ': ' + Diags.ToText);
    end;
  finally
    Diags.Free;
  end;
end;

procedure TestDA2000HeaderRobust;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  S: AnsiString;
  I: Integer;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    { messages name the element, never its value }
    R := Detect(DA2000(Info2000('AcmeGmbH', 'Xyzzy'), 'Vergabe', '    [DP]Q4711[end]' + CRLF), Diags);
    CheckEquals(3, Integer(Diags.Count), 'three findings: ' + Diags.ToText);
    Check((Pos('AcmeGmbH', Diags.ToText) = 0) and (Pos('XYZZY', UpperCase(Diags.ToText)) = 0) and
      (Pos('Q4711', Diags.ToText) = 0), 'no value in the messages');

    { a prefix that never closed GAEBInfo does not report "missing" }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[PrjInfo]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-DET-014'), 'GAEBInfo not closed: not missing');
    CheckEquals(1, Diags.CountOf('GAEB-DET-015'), 'GAEBInfo not closed: not found');

    { an empty first occurrence wins and counts as missing }
    Diags.Clear;
    R := Detect(DA2000('    [Version]1.2[end]' + CRLF + '    [Zeichensatz][end]' + CRLF +
      '    [Zeichensatz]ANSI[end]' + CRLF, 'Vergabe', '    [DP][end]' + CRLF +
      '    [DP]83[end]' + CRLF), Diags);
    Check(R.SourceCharset = gcsUnknown, 'empty Zeichensatz wins');
    CheckEqualsStr('', R.SourcePhase, 'empty DP wins');
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'empty Zeichensatz reported');
    Check(SeverityOf(Diags, 'GAEB-DET-014') = gsInformation, 'empty Zeichensatz is information');
    CheckEquals(1, Diags.CountOf('GAEB-DET-013'), 'empty DP reported');

    { a closing #end without its object is ignored }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe', '    #end[Unopened]' + CRLF +
      '    [DP]83[end]' + CRLF), Diags);
    CheckEqualsStr('83', R.SourcePhase, 'DP after an unmatched #end');
    CheckEquals(0, Integer(Diags.Count), 'unmatched #end: ' + Diags.ToText);

    { a vendor object is no main object: its DP does not count, its end
      does not stop the search }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF + Info2000('1.2', 'ANSI') +
      '  #end[GAEBInfo]' + CRLF + '  #begin[_Vendor]' + CRLF + '    [DP]84[end]' + CRLF +
      '  #end[_Vendor]' + CRLF + '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF +
      '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := Detect(S, Diags);
    CheckEqualsStr('83', R.SourcePhase, 'DP of Vergabe, not of the vendor object');
    CheckEquals(0, Integer(Diags.Count), 'vendor object: ' + Diags.ToText);

    { long object names are compared in full }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe',
      '    #begin[' + Repeated('A', 60) + ']' + CRLF +
      '    #end[' + Repeated('B', 60) + ']' + CRLF +
      '    [DP]84[end]' + CRLF +
      '    #end[' + Repeated('A', 60) + ']' + CRLF +
      '    [DP]83[end]' + CRLF), Diags);
    CheckEqualsStr('83', R.SourcePhase, 'a different long name does not close the object');
    { a name of more than 64 characters is no object for the parser: the DP
      after it belongs to Vergabe }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe',
      '    #begin[' + Repeated('A', 70) + ']' + CRLF +
      '    [DP]84[end]' + CRLF +
      '    #end[' + Repeated('A', 70) + ']' + CRLF +
      '    [DP]83[end]' + CRLF), Diags);
    CheckEqualsStr('84', R.SourcePhase, 'as the parser reads it');
    { a #end of an outer object closes an object left open inside it }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF + Info2000('1.2', 'ANSI') +
      '  #end[GAEBInfo]' + CRLF + '  #begin[PrjInfo]' + CRLF + '    #begin[Inner]' + CRLF +
      '    [Name]P[end]' + CRLF + '  #end[PrjInfo]' + CRLF + '  #begin[Vergabe]' + CRLF +
      '    [DP]84[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := Detect(S, Diags);
    CheckEqualsStr('84', R.SourcePhase, 'Inner closed by #end[PrjInfo]: ' + Diags.ToText);

    { nesting deeper than the scan follows ends it as incomplete }
    Diags.Clear;
    S := '';
    for I := 1 to 70 do
      S := S + '#begin[A]' + CRLF;
    S := S + '#end[Unopened]' + CRLF;
    for I := 1 to 69 do
      S := S + '#end[A]' + CRLF;
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe', S + '    [DP]84[end]' + CRLF), Diags);
    CheckEqualsStr('', R.SourcePhase, 'no DP taken behind a too deep nesting');
    Check((Diags.CountOf('GAEB-DET-013') = 1) and (Pos('not found at the beginning', Diags.ToText) > 0),
      'too deep: not found, not missing');
    CheckEqualsStr('1.2', R.SourceVersion, 'header before the nesting kept');

    { severities }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', ''), 'Vergabe', '    [DP]83[end]' + CRLF), Diags);
    Check((Diags.CountOf('GAEB-DET-014') = 1) and (SeverityOf(Diags, 'GAEB-DET-014') = gsInformation),
      'missing Zeichensatz is information');
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'UNICODE'), 'Vergabe', '    [DP]83[end]' + CRLF), Diags);
    Check((Diags.CountOf('GAEB-DET-015') = 1) and (SeverityOf(Diags, 'GAEB-DET-015') = gsWarning),
      'UNICODE is a warning');
    Diags.Clear;
    R := Detect(DA2000(Info2000('2.0', 'ANSI'), 'Vergabe', '    [DP]87[end]' + CRLF), Diags);
    Check((SeverityOf(Diags, 'GAEB-DET-012') = gsWarning) and
      (SeverityOf(Diags, 'GAEB-DET-013') = gsWarning), 'unknown version and phase are warnings');
    Check(R.Accepted, 'accepted with findings');
  finally
    Diags.Free;
  end;
end;

procedure TestDA2000HeaderFindings;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    { missing Zeichensatz: information only }
    R := Detect(DA2000(Info2000('1.2', ''), 'Vergabe', '    [DP]84[end]' + CRLF), Diags);
    Check(R.SourceCharset = gcsUnknown, 'charset unknown when missing');
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'missing charset reported');
    Check(not Diags.HasErrors, 'missing charset is no error');

    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'UNICODE'), 'Vergabe', '    [DP]84[end]' + CRLF), Diags);
    Check(R.Accepted and (R.SourceCharset = gcsUnicode), 'UNICODE detected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-015'), 'UNICODE reported');

    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'EBCDIC'), 'Vergabe', '    [DP]84[end]' + CRLF), Diags);
    Check(R.SourceCharset = gcsUnknown, 'unknown charset');
    CheckEquals(1, Diags.CountOf('GAEB-DET-015'), 'unknown charset reported');

    { unknown version and phase: value kept, warning }
    Diags.Clear;
    R := Detect(DA2000(Info2000('2.0', 'ANSI'), 'Vergabe', '    [DP]87[end]' + CRLF), Diags);
    CheckEqualsStr('2.0', R.SourceVersion, 'unknown version kept');
    CheckEqualsStr('87', R.SourcePhase, 'unknown phase kept');
    CheckEquals(1, Diags.CountOf('GAEB-DET-012'), 'unknown version reported');
    CheckEquals(1, Diags.CountOf('GAEB-DET-013'), 'unknown phase reported');

    { unusable values never reach the result }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2 Beta/x', 'ANSI'), 'Vergabe',
      '    [DP]12345678901234567[end]' + CRLF), Diags);
    CheckEqualsStr('', R.SourceVersion, 'version with foreign characters dropped');
    CheckEqualsStr('', R.SourcePhase, 'overlong phase dropped');
    CheckEquals(1, Diags.CountOf('GAEB-DET-012'), 'unusable version reported');
    CheckEquals(1, Diags.CountOf('GAEB-DET-013'), 'unusable phase reported');

    { a value spanning lines is unusable, and its lines are no structure }
    Diags.Clear;
    R := Detect(DA2000('    [Version]1.2' + CRLF + '#end[GAEBInfo]' + CRLF + '[end]' + CRLF +
      '    [Zeichensatz]ANSI[end]' + CRLF, 'Vergabe', '    [DP]83[end]' + CRLF), Diags);
    CheckEqualsStr('', R.SourceVersion, 'multi-line version dropped');
    Check(R.SourceCharset = gcsAnsi, 'charset after a multi-line value');
    CheckEquals(1, Diags.CountOf('GAEB-DET-012'), 'multi-line version reported');

    { missing values; empty elements count as missing; first occurrence wins }
    Diags.Clear;
    R := Detect(DA2000('    [Version][end]' + CRLF + '    [Zeichensatz]ANSI[end]' + CRLF +
      '    [Zeichensatz]OEM[end]' + CRLF, 'Vergabe', '    #begin[LV]' + CRLF +
      '      [DP]83[end]' + CRLF + '    #end[LV]' + CRLF), Diags);
    CheckEqualsStr('', R.SourceVersion, 'empty version');
    CheckEqualsStr('', R.SourcePhase, 'DP below the main object is not the phase');
    Check(R.SourceCharset = gcsAnsi, 'first Zeichensatz counts');
    CheckEquals(1, Diags.CountOf('GAEB-DET-012'), 'missing version reported');
    CheckEquals(1, Diags.CountOf('GAEB-DET-013'), 'missing phase reported');

    { comments and a UTF-8 byte order mark }
    Diags.Clear;
    R := Detect(#$EF#$BB#$BF + DA2000('## [Version]9.9[end]' + CRLF + Info2000('1.1', 'ANSI'),
      'Vergabe', '    [DP]81[end]' + CRLF), Diags);
    CheckEqualsStr('1.1', R.SourceVersion, 'comment line ignored');
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics with BOM and comment: ' + Diags.ToText);
  finally
    Diags.Free;
  end;
end;

procedure TestDA2000HeaderPrefix;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  S: AnsiString;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    { a prefix that ends inside GAEBInfo: "not found at the beginning",
      never "missing" }
    S := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF + '    [ProgSystem]Test[end]' + CRLF +
      '    [Version]1.';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    Check(R.Accepted, 'prefix accepted');
    CheckEqualsStr('', R.SourceVersion, 'cut version not taken');
    CheckEquals(0, Diags.CountOf('GAEB-DET-014'), 'charset not reported as missing');
    CheckEquals(1, Diags.CountOf('GAEB-DET-015'), 'charset not found at the beginning');
    CheckEquals(1, Diags.CountOf('GAEB-DET-012'), 'version not found at the beginning');
    CheckEquals(1, Diags.CountOf('GAEB-DET-013'), 'phase not found at the beginning');
    Check(not Diags.HasErrors, 'prefix findings are no errors');

    { the same text as a whole input: missing }
    Diags.Clear;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'charset missing in a whole input');

    { the root ends inside the prefix: what was not seen is missing }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[PrjInfo]' + CRLF + '  #end[PrjInfo]' + CRLF + '#end[GAEB]' + CRLF +
      'more';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'charset missing after the end of the root: ' + Diags.ToText);
    CheckEquals(0, Diags.CountOf('GAEB-DET-015'), 'not only "not found at the beginning"');
    Check(Pos('DP missing', Diags.ToText) > 0, 'DP missing: ' + Diags.ToText);

    { the phase is found before the end of the root, GAEBInfo is not }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF +
      '#end[GAEB]' + CRLF + 'more';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEqualsStr('83', R.SourcePhase, 'phase found');
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'charset missing behind the phase: ' + Diags.ToText);
    CheckEquals(0, Diags.CountOf('GAEB-DET-015'), 'not "not found at the beginning" behind the phase');

    { the DP of a second main object does not count }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[Vergabe]' + CRLF + '  #end[Vergabe]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, Diags);
    CheckEqualsStr('', R.SourcePhase, 'DP of the second main object not taken');
    Check(Pos('DP missing', Diags.ToText) > 0, 'DP missing in the first main object: ' + Diags.ToText);

    { a Katalog before the Vergabe: the DP of the Vergabe counts }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[Katalog]' + CRLF + '  #end[Katalog]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, Diags);
    CheckEqualsStr('83', R.SourcePhase, 'DP of the Vergabe behind a Katalog: ' + Diags.ToText);
    { the DP of another main object does not replace the one of the Vergabe }
    S := '#begin[GAEB]' + CRLF + '  #begin[Katalog]' + CRLF + '    [DP]99[end]' + CRLF + '  #end[Katalog]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [DP]84[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    Diags.Clear;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, Diags);
    CheckEqualsStr('84', R.SourcePhase, 'DP of the Vergabe wins');
    CheckEquals(0, Diags.CountOf('GAEB-DET-013'), 'no message of the replaced DP: ' + Diags.ToText);

    { the first GAEBInfo counts }
    S := '#begin[GAEB]' + CRLF + '  #begin[GAEBInfo]' + CRLF + '    [Version]1.2[end]' + CRLF + '  #end[GAEBInfo]' + CRLF +
      '  #begin[GAEBInfo]' + CRLF + '    [Zeichensatz]OEM[end]' + CRLF + '  #end[GAEBInfo]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    Check(R.SourceCharset = gcsUnknown, 'charset of a second GAEBInfo not taken');
    { a key of the root named GAEBInfo comes first }
    S := '#begin[GAEB]' + CRLF + '  [GAEBInfo]x[end]' + CRLF + '  #begin[GAEBInfo]' + CRLF + '    [Zeichensatz]OEM[end]' + CRLF +
      '  #end[GAEBInfo]' + CRLF + '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    Check(R.SourceCharset = gcsUnknown, 'GAEBInfo object behind a key GAEBInfo not taken');
    { a prefix that ends inside the Vergabe before its DP: no DP of a Katalog }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[Katalog]' + CRLF + '    [DP]80[end]' + CRLF + '  #end[Katalog]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [Name]x[end]' + CRLF + 'more';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEqualsStr('', R.SourcePhase, 'DP of the Katalog not taken in a begun Vergabe');
    Check(Pos('DP not found at the beginning', Diags.ToText) > 0, 'DP not found at the beginning: ' + Diags.ToText);
    { the same, the prefix ending right behind #begin[Vergabe] }
    S := '#begin[GAEB]' + CRLF + '  #begin[Katalog]' + CRLF + '    [DP]80[end]' + CRLF + '  #end[Katalog]' + CRLF +
      '  #begin[Vergabe]';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, nil);
    CheckEqualsStr('', R.SourcePhase, 'DP of the Katalog not taken behind #begin[Vergabe]');
    { a prefix with a Katalog only: a Vergabe may follow }
    S := '#begin[GAEB]' + CRLF + '  #begin[Katalog]' + CRLF + '    [DP]80[end]' + CRLF + '  #end[Katalog]' + CRLF + 'more';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, nil);
    CheckEqualsStr('', R.SourcePhase, 'DP of the Katalog not taken in a prefix');
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    CheckEqualsStr('80', R.SourcePhase, 'DP of the Katalog taken in a whole input without Vergabe');
    { an empty key Vergabe of the root over two lines is no Vergabe }
    S := '#begin[GAEB]' + CRLF + '  [Vergabe]' + CRLF + '  [end]' + CRLF +
      '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF + '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    CheckEqualsStr('83', R.SourcePhase, 'Vergabe behind an empty key Vergabe');
    { a key GAEBInfo of the root over several lines with content comes first }
    S := '#begin[GAEB]' + CRLF + '  [GAEBInfo]' + CRLF + '  x' + CRLF + '  [end]' + CRLF + '  #begin[GAEBInfo]' + CRLF +
      '    [Zeichensatz]OEM[end]' + CRLF + '  #end[GAEBInfo]' + CRLF + '  #begin[Vergabe]' + CRLF + '    [DP]83[end]' + CRLF +
      '  #end[Vergabe]' + CRLF + '#end[GAEB]' + CRLF;
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    Check(R.SourceCharset = gcsUnknown, 'GAEBInfo object behind a key GAEBInfo over lines not taken');

    { a prefix that ends right behind the end of the root }
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[PrjInfo]' + CRLF + '  #end[PrjInfo]' + CRLF + '#end[GAEB]';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-014'), 'charset missing, root ended at the buffer end: ' + Diags.ToText);
    Diags.Clear;
    S := '#begin[GAEB]' + CRLF + '  #begin[PrjInfo]' + CRLF + '  #end[PrjInfo]' + CRLF + '#end[GAE';
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), True, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-015'), 'a cut #end line does not end the root');

    { diagnostics may be nil }
    S := DA2000(Info2000('1.2', 'ANSI'), 'Vergabe', '    [DP]83[end]' + CRLF);
    R := LandrixGaebDetectBuffer(Pointer(S), Length(S), False, nil);
    CheckEqualsStr('83', R.SourcePhase, 'nil diagnostics allowed');
  finally
    Diags.Free;
  end;
end;

procedure TestDA2000SizeLimitFields;
var
  R: TLandrixGaebDetection;
  Stream: TMemoryStream;
  S: AnsiString;
begin
  Stream := TMemoryStream.Create;
  try
    S := DA2000(Info2000('1.2', 'ANSI'), 'Vergabe', '    [DP]83[end]' + CRLF);
    Stream.WriteBuffer(S[1], Length(S));
    Stream.Position := 0;
    R := LandrixGaebDetectStream(Stream, nil, Int64(Length(S)) - 1);
    Check(not R.Accepted and (R.Format = gfUnknown), 'larger than the limit');
    Check((R.SourceVersion = '') and (R.SourcePhase = '') and (R.SourceCharset = gcsUnknown),
      'source fields cleared');
    R := LandrixGaebDetectStream(Stream, nil, 0);
    Check(R.Accepted and (R.SourceCharset = gcsAnsi) and (R.SourcePhase = '83'), 'stream');
  finally
    Stream.Free;
  end;
end;

{ ---- local corpus ---- }

type
  TFileVisitor = procedure(const FileName, RelName: string);

var
  ExpectedFormat: TLandrixGaebFormat;
  Failures: TStringList;
  FaultyRejected: Integer;
  Header2000, Header2000Complete: Integer;

function LocalDir: string;
begin
  Result := LocalDataDir;
end;

function IsDocument(const FileName: string): Boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(FileName));
  Result := (Ext = '.pdf') or (Ext = '.md') or (Ext = '.rtf');
end;

{ Calls Visit for every file below Dir (recursively), documents excluded. }
procedure ForEachFile(const Dir, RelPrefix: string; Visit: TFileVisitor; var Count: Integer);
var
  SR: TSearchRec;
begin
  if FindFirst(Dir + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then
        Continue;
      if (SR.Attr and faDirectory) <> 0 then
        ForEachFile(Dir + SR.Name + PathDelim, RelPrefix + SR.Name + '/', Visit, Count)
      else if not IsDocument(SR.Name) then
      begin
        Inc(Count);
        Visit(Dir + SR.Name, RelPrefix + SR.Name);
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure VisitDetect(const FileName, RelName: string);
var
  Expected: TLandrixGaebFormat;
  Ext: string;
  R: TLandrixGaebDetection;
begin
  Expected := ExpectedFormat;
  if Expected = gfUnknown then
  begin
    { gaeb-multiformat: the extension names the format }
    Ext := UpperCase(ExtractFileExt(FileName));
    if Copy(Ext, 1, 2) = '.D' then
      Expected := gfDA90
    else if Copy(Ext, 1, 2) = '.P' then
      Expected := gfDA2000
    else
      Expected := gfXml;
  end;
  try
    R := LandrixGaebDetectFile(FileName, nil, 0);
    if R.Format <> Expected then
      Failures.Add(RelName + ': detected ' + LandrixGaebFormatToStr(R.Format) +
        ', expected ' + LandrixGaebFormatToStr(Expected))
    else if R.Format = gfDA2000 then
    begin
      { header values are not printed: the files may hold customer data }
      Inc(Header2000);
      if ((R.SourceVersion = '1.0') or (R.SourceVersion = '1.1') or (R.SourceVersion = '1.2')) and
        (R.SourcePhase <> '') and (R.SourceCharset in [gcsAnsi, gcsOem]) then
        Inc(Header2000Complete);
    end;
  except
    on E: Exception do
      Failures.Add(RelName + ': ' + E.ClassName);
  end;
end;

procedure RunDetectFolder(const SubDir: string; Expected: TLandrixGaebFormat;
  var Total: Integer);
var
  Count: Integer;
begin
  if not DirectoryExists(LocalDir + SubDir) then
    Exit;
  ExpectedFormat := Expected;
  Count := 0;
  ForEachFile(LocalDir + SubDir + PathDelim, SubDir + '/', VisitDetect, Count);
  Inc(Total, Count);
end;

procedure TestLocalDetect;
var
  Total: Integer;
begin
  if not DirectoryExists(LocalDir) then
  begin
    Skip('local corpus not present');
    Exit;
  end;
  Failures := TStringList.Create;
  try
    Total := 0;
    Header2000 := 0;
    Header2000Complete := 0;
    RunDetectFolder('xml', gfXml, Total);
    RunDetectFolder('official', gfXml, Total);
    RunDetectFolder('gaeb90', gfDA90, Total);
    RunDetectFolder('gaeb2000', gfDA2000, Total);
    RunDetectFolder('gaeb-multiformat', gfUnknown, Total);
    LocalSummary('  Local.Detect: ' + IntToStr(Total) + ' file(s), ' + IntToStr(Failures.Count) + ' mismatch(es); GAEB DA 2000 ' +
      IntToStr(Header2000) + ' file(s), ' + IntToStr(Header2000Complete) + ' with version, phase and ANSI/OEM');
    if Failures.Count > 0 then
      Fail(IntToStr(Failures.Count) + ' file(s) detected wrongly:' + sLineBreak + Failures.Text);
    Check(Total > 0, 'local files found');
  finally
    Failures.Free;
    Failures := nil;
  end;
end;

procedure VisitSweep(const FileName, RelName: string);
var
  R: TLandrixGaebDetection;
  Diags: TLandrixGaebDiagnostics;
  Reader: TLandrixXmlReader;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    try
      R := LandrixGaebDetectFile(FileName, Diags, 0);
      if R.Format <> gfXml then
        Exit;
      if not R.Accepted then
      begin
        Failures.Add(RelName + ': not accepted: ' + Diags.ToText);
        Exit;
      end;
      if (R.Target.Version = gvUnknown) or (R.Target.Phase = gpUnknown) then
        Failures.Add(RelName + ': version or phase not detected: ' + Diags.ToText);
      { well-formedness of the whole file }
      Reader := TLandrixXmlReader.Create;
      try
        Reader.LoadFromFile(FileName);
        while Reader.Read do
          ;
      finally
        Reader.Free;
      end;
    except
      on E: Exception do
        Failures.Add(RelName + ': ' + E.ClassName + ': ' + E.Message);
    end;
  finally
    Diags.Free;
  end;
end;

procedure TestLocalSweep;
var
  Count: Integer;
begin
  if not DirectoryExists(LocalDir) then
  begin
    Skip('local corpus not present');
    Exit;
  end;
  Failures := TStringList.Create;
  try
    Count := 0;
    if DirectoryExists(LocalDir + 'xml') then
      ForEachFile(LocalDir + 'xml' + PathDelim, 'xml/', VisitSweep, Count);
    if DirectoryExists(LocalDir + 'official') then
      ForEachFile(LocalDir + 'official' + PathDelim, 'official/', VisitSweep, Count);
    LocalSummary('  Local.Sweep: ' + IntToStr(Count) + ' file(s), ' + IntToStr(Failures.Count) + ' problem(s)');
    if Failures.Count > 0 then
      Fail(IntToStr(Failures.Count) + ' file(s) failed:' + sLineBreak + Failures.Text);
  finally
    Failures.Free;
    Failures := nil;
  end;
end;

procedure VisitFaulty(const FileName, RelName: string);
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  try
    try
      R := LandrixGaebDetectFile(FileName, Diags, 0);
      { the not well-formed XML file with a GAEB 2000 extension
        (faulty/xml/*.p83) must be rejected with a position }
      if (Copy(RelName, 1, 11) = 'faulty/xml/') and
        (LowerCase(ExtractFileExt(FileName)) = '.p83') then
      begin
        if R.Accepted or (Diags.CountOf('GAEB-DET-008') <> 1) then
          Failures.Add(RelName + ': not rejected as not well-formed')
        else
          Inc(FaultyRejected);
      end;
    except
      on E: Exception do
        Failures.Add(RelName + ': detection raised ' + E.ClassName);
    end;
  finally
    Diags.Free;
  end;
end;

procedure TestLocalFaulty;
var
  Count: Integer;
begin
  if not DirectoryExists(LocalDir + 'faulty') then
  begin
    Skip('local corpus: faulty not present');
    Exit;
  end;
  Failures := TStringList.Create;
  try
    { detection never raises, whatever the input }
    Count := 0;
    FaultyRejected := 0;
    ForEachFile(LocalDir + 'faulty' + PathDelim, 'faulty/', VisitFaulty, Count);
    LocalSummary('  Local.Faulty: ' + IntToStr(Count) + ' file(s), ' + IntToStr(FaultyRejected) +
      ' rejected as not well-formed, ' + IntToStr(Failures.Count) + ' problem(s)');
    if Failures.Count > 0 then
      Fail(Failures.Text);
    Check(Count > 0, 'faulty files found');
  finally
    Failures.Free;
    Failures := nil;
  end;
end;

procedure TestXmlReviewCases;
var
  Diags: TLandrixGaebDiagnostics;
  R: TLandrixGaebDetection;
  S: AnsiString;
  Stream: TMemoryStream;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  Stream := TMemoryStream.Create;
  try
    { DP outside the elements that hold it does not decide the phase }
    S := Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '83');
    S := Copy(S, 1, PosBytes('</PrjInfo>', S) - 1) + '<DP>84</DP>' + Copy(S, PosBytes('</PrjInfo>', S), MaxInt);
    R := Detect(S, Diags);
    Check(R.Target.Phase = gp83, 'DP of Award decides: ' + Diags.ToText);
    { a repeated Version: the first counts, as for the reader }
    Diags.Clear;
    S := Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3</Version><Version>3.2', '2021-05', '83');
    R := Detect(S, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-DET-007'), 'first Version: ' + Diags.ToText);
    { 200706 belongs to 3.1 only }
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/200706', '3.0', '', '93'), Diags);
    Check(R.Target.Version = gv31, '200706 is 3.1');
    CheckEquals(1, Diags.CountOf('GAEB-DET-007'), 'Version 3.0 reported: ' + Diags.ToText);
    { a namespace suffix that names no phase }
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA99X/3.3', '3.3', '2021-05', '83'), Diags);
    Check(not R.Accepted, 'unknown suffix rejected');
    CheckEquals(1, Diags.CountOf('GAEB-DET-005'), 'unknown suffix reported: ' + Diags.ToText);
    { phase 61 exists from 3.3 on }
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA61/3.2', '3.2', '2013-10', '61'), Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-005'), 'DA61 in 3.2 reported: ' + Diags.ToText);
    Diags.Clear;
    R := Detect(Xml('http://www.gaeb.de/GAEB_DA_XML/DA61/3.3', '3.3', '2021-05', '61'), Diags);
    CheckEquals(0, Diags.CountOf('GAEB-DET-005'), 'DA61 in 3.3 known: ' + Diags.ToText);
    { a comment longer than the prefix before the root element }
    Diags.Clear;
    S := '<?xml version="1.0" encoding="UTF-8"?><!--' + RepeatBytes('x', DetectPrefixSize + 100) + '-->' +
      Copy(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '83'), 40, MaxInt);
    Stream.WriteBuffer(S[1], Length(S));
    Stream.Position := 0;
    R := LandrixGaebDetectStream(Stream, Diags, 0);
    Check(R.Accepted, 'long comment before the root: ' + Diags.ToText);
    Check(R.Target.Phase = gp83, 'phase found');
    CheckEquals(0, Integer(Stream.Position), 'position restored');
    { only white space in the first MiB, then a document without declaration }
    Diags.Clear;
    S := RepeatBytes(' ', DetectPrefixSize + 100) +
      Copy(Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '3.3', '2021-05', '83'), 41, MaxInt);
    Stream.Clear;
    Stream.WriteBuffer(S[1], Length(S));
    Stream.Position := 0;
    R := LandrixGaebDetectStream(Stream, Diags, 0);
    Check(R.Accepted and (R.Target.Phase = gp83), 'white space before the root: ' + Diags.ToText);
    { repetitions in GAEBInfo are not read: one message at most, and an
      empty first one counts }
    Diags.Clear;
    S := Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '<x/></Version><Version><x/></Version>' +
      '<Version><x/>', '2021-05', '83');
    R := Detect(S, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-DET-011'), 'one message: ' + Diags.ToText);
    Diags.Clear;
    S := Xml('http://www.gaeb.de/GAEB_DA_XML/DA83/3.3', '</Version><Version>3.2', '2021-05', '83');
    R := Detect(S, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-DET-007'), 'the empty first Version counts: ' + Diags.ToText);
    { GAEB DA 2000: '[end]' inside a line is text of the value, as for the parser }
    Diags.Clear;
    R := Detect(DA2000(Info2000('1.2', 'ANSI'), 'Vergabe', '    [Bez]a [end] b' + CRLF + '    [DP]84[end]' + CRLF +
      '    [DP]83[end]' + CRLF), Diags);
    CheckEqualsStr('83', R.SourcePhase, 'the line after the inner [end] belongs to the value');
  finally
    Stream.Free;
    Diags.Free;
  end;
end;

procedure Register;
begin
  RegisterTest('Detect.FormatFirstBytes', TestFormatFirstBytes);
  RegisterTest('Detect.Xml33', TestXml33);
  RegisterTest('Detect.XmlDPDecidesSubPhase', TestXmlDPDecidesSubPhase);
  RegisterTest('Detect.XmlMismatches', TestXmlMismatches);
  RegisterTest('Detect.Xml31', TestXml31);
  RegisterTest('Detect.XmlValueWithChildren', TestXmlValueWithChildren);
  RegisterTest('Detect.XmlDPLocations', TestXmlDPLocations);
  RegisterTest('Detect.XmlTruncatedPrefix', TestXmlTruncatedPrefix);
  RegisterTest('Detect.XmlRejected', TestXmlRejected);
  RegisterTest('Detect.SizeLimit', TestSizeLimit);
  RegisterTest('Detect.DA2000Header', TestDA2000Header);
  RegisterTest('Detect.DA2000HeaderFindings', TestDA2000HeaderFindings);
  RegisterTest('Detect.DA2000HeaderPrefix', TestDA2000HeaderPrefix);
  RegisterTest('Detect.DA2000HeaderRobust', TestDA2000HeaderRobust);
  RegisterTest('Detect.DA2000LineEnds', TestDA2000LineEnds);
  RegisterTest('Detect.DA2000SizeLimitFields', TestDA2000SizeLimitFields);
  RegisterTest('Detect.XmlReviewCases', TestXmlReviewCases);
  RegisterTest('Local.Detect', TestLocalDetect);
  RegisterTest('Local.Sweep', TestLocalSweep);
  RegisterTest('Local.Faulty', TestLocalFaulty);
end;

end.
