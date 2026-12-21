{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Tests of the generated writer (LandrixGaebXmlWriter): target values,
  decimals, modes, text blocks, read-write-read stability, and the local
  corpus (skipped when missing; prints counts only, never file content). }

unit LandrixGaebTestXmlWriter;

{$I LandrixGaeb.inc}

interface

procedure Register;

implementation

uses
  SysUtils,
  Classes,
  LandrixXmlBase,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebDetect,
  LandrixGaebXmlModel,
  LandrixGaebXmlReader,
  LandrixGaebXmlWriter,
  LandrixGaebRules,
  LandrixGaebTestNoValues,
  LandrixGaebTestFramework;

const
  CRLF = #13#10;

function Doc33(const ABody: TLandrixXmlUtf8): TLandrixXmlUtf8;
begin
  Result := '<?xml version="1.0" encoding="UTF-8"?>' + CRLF +
    '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3">' + CRLF +
    '  <GAEBInfo><Version>3.3</Version><VersDate>2021-05</VersDate>' +
    '<Date>2026-10-21</Date><ProgSystem>Test</ProgSystem></GAEBInfo>' + CRLF +
    '  <PrjInfo><NamePrj>P</NamePrj></PrjInfo>' + CRLF +
    '  <Award><DP>83</DP>' + ABody + '</Award>' + CRLF +
    '</GAEB>' + CRLF;
end;

const
  Body =
    '<BoQ ID="B1"><BoQInfo><Name>LV</Name><LblBoQ>Test</LblBoQ><OutlCompl>AllTxt</OutlCompl>' +
    '<BoQBkdn><Type>Item</Type><Length>4</Length><Num>Yes</Num></BoQBkdn></BoQInfo>' +
    '<BoQBody><Itemlist><Item ID="I1" RNoPart="0010"><Qty>12.5</Qty><QU>m</QU>' +
    '<Description><CompleteText><DetailTxt><Text><p><span>a</span><br/><span>b</span></p>' +
    '</Text></DetailTxt><OutlineText><OutlTxt><TextOutlTxt><p><span>Kurz</span></p></TextOutlTxt>' +
    '</OutlTxt></OutlineText></CompleteText></Description></Item></Itemlist></BoQBody></BoQ>';

function Read(const S: TLandrixXmlUtf8): TLandrixGaebXmlGAEB;
var
  Det: TLandrixGaebDetection;
begin
  Result := LandrixGaebXmlReadBuffer(Pointer(S), Length(S), nil, Det);
end;

{ Default options without the check, for documents that are incomplete on
  purpose. }
function Unchecked: TLandrixGaebXmlWriteOptions;
begin
  Result := LandrixGaebXmlDefaultWriteOptions;
  Result.Check := False;
end;

function Contains(const S, Part: TLandrixXmlUtf8): Boolean;
begin
  Result := Pos(Part, S) > 0;
end;

procedure TestWriteBasics;
var
  G: TLandrixGaebXmlGAEB;
  Out1: TLandrixXmlUtf8;
  Diags: TLandrixGaebDiagnostics;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  G := Read(Doc33(Body));
  try
    Out1 := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      LandrixGaebXmlDefaultWriteOptions, Diags);
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
    Check(Contains(Out1, '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3">'), 'namespace of the target');
    Check(Contains(Out1, '<Qty>12.500</Qty>'), 'decimal normalized to three fraction digits');
    Check(Contains(Out1, '<p><span>a</span><br/><span>b</span></p>'), 'text block not indented');
    Check(Contains(Out1, '<Item ID="I1" RNoPart="0010">'), 'attributes');
    Check(Copy(Out1, 1, 5) = '<?xml', 'declaration, no BOM');
  finally
    G.Free;
    Diags.Free;
  end;
end;

procedure TestStableRoundTrip;
var
  G, G2: TLandrixGaebXmlGAEB;
  Out1, Out2: TLandrixXmlUtf8;
  Target: TLandrixGaebTarget;
begin
  Target := LandrixGaebTarget(gv33, ge2021_05, gp83);
  G := Read(Doc33(Body));
  G2 := nil;
  try
    Out1 := LandrixGaebXmlWriteUtf8(G, Target, LandrixGaebXmlDefaultWriteOptions, nil);
    G2 := Read(Out1);
    Out2 := LandrixGaebXmlWriteUtf8(G2, Target, LandrixGaebXmlDefaultWriteOptions, nil);
    Check(Out1 = Out2, 'write - read - write gives the same bytes');
  finally
    G2.Free;
    G.Free;
  end;
end;

procedure TestTargetValues;
var
  G: TLandrixGaebXmlGAEB;
  S: TLandrixXmlUtf8;
  Diags: TLandrixGaebDiagnostics;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  G := TLandrixGaebXmlGAEB.Create;
  try
    G.GAEBInfo.Version := '3.1';
    G.GAEBInfo.ProgSystem := 'Test';
    G.Award.BoQ.ID := 'B1';
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv32, ge2013_10, gp84),
      Unchecked, Diags);
    Check(Contains(S, 'DA84/3.2'), 'namespace of the target');
    Check(Contains(S, '<Version>3.2</Version>'), 'Version from the target');
    Check(Contains(S, '<VersDate>2013-10</VersDate>'), 'VersDate from the target');
    Check(Contains(S, '<DP>84</DP>'), 'DP from the target');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-003'), 'replaced model version reported');
  finally
    G.Free;
    Diags.Free;
  end;

  { elements marked empty (<Version/>, <DP/>) replaced by the target values }
  Diags := TLandrixGaebDiagnostics.Create;
  G := TLandrixGaebXmlGAEB.Create;
  try
    G.GAEBInfo.MarkEmpty('Version');
    G.GAEBInfo.MarkEmpty('VersDate');
    G.GAEBInfo.ProgSystem := 'Test';
    G.Award.MarkEmpty('DP');
    G.Award.BoQ.ID := 'B1';
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv32, ge2013_10, gp84),
      Unchecked, Diags);
    Check(Contains(S, '<Version>3.2</Version>') and Contains(S, '<DP>84</DP>'), 'target values written');
    CheckEquals(3, Diags.CountOf('GAEB-WRT-003'), 'replaced empty elements reported: ' + Diags.ToText);
  finally
    G.Free;
    Diags.Free;
  end;
end;

procedure TestDecimalTooPrecise;
var
  G, G2: TLandrixGaebXmlGAEB;
  Diags: TLandrixGaebDiagnostics;
  Options: TLandrixGaebXmlWriteOptions;
  S: TLandrixXmlUtf8;
  Raised: Boolean;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  G := Read(Doc33(Body));
  try
    Check((G.Award.BoQ.BoQBody.Itemlist.Children[0] as TLandrixGaebXmlItem).Qty.TrySetText('1.2345'),
      'four fraction digits');
    Raised := False;
    try
      LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
        LandrixGaebXmlDefaultWriteOptions, Diags);
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, 'never rounded: normal mode aborts');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-002'), 'reported');
    Options := LandrixGaebXmlDefaultWriteOptions;
    Options.PreserveScale := True;
    { four fraction digits are invalid in the target: without the check }
    Options.Check := False;
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83), Options, nil);
    Check(Contains(S, '<Qty>1.2345</Qty>'), 'PreserveScale writes the value as it is');
  finally
    G.Free;
    Diags.Free;
  end;
  Diags := TLandrixGaebDiagnostics.Create;
  G := Read(Doc33(Body));
  G2 := nil;
  try
    with G.Award.AwardInfo.CtlgAssign.Add do
    begin
      CtlgID := 'K1';
      CtlgCode := 'C1';
      Quantity.Present := True;
      Check(Quantity.Value.TrySetText('1234567890123'), 'thirteen digits');
    end;
    { padding to the six fraction digits of the slot would make 19 digits,
      which the reader rejects: the value is written with its own scale }
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      LandrixGaebXmlDefaultWriteOptions, Diags);
    Check(Contains(S, '>1234567890123</Quantity>'), 'not padded beyond 18 digits');
    G2 := Read(S);
    CheckEqualsStr('1234567890123', LandrixXmlUtf8ToString(G2.Award.AwardInfo.CtlgAssign[0].Quantity.Value.Text),
      'read back');
    { content that does not fit: best effort leaves the element out instead
      of writing it empty }
    Check(G.Award.AwardInfo.CtlgAssign[0].Quantity.Value.TrySetText('1.0000001'), 'seven digits');
    Options := LandrixGaebXmlDefaultWriteOptions;
    Options.Mode := gwmBestEffort;
    Diags.Clear;
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83), Options, Diags);
    Check(not Contains(S, '<Quantity'), 'element left out');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-002'), 'loss reported: ' + Diags.ToText);
  finally
    G2.Free;
    G.Free;
    Diags.Free;
  end;
end;

procedure TestModes;
var
  G: TLandrixGaebXmlGAEB;
  Diags: TLandrixGaebDiagnostics;
  Options: TLandrixGaebXmlWriteOptions;
  S: TLandrixXmlUtf8;
  Raised: Boolean;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  G := Read(Doc33(Body));
  try
    { AwardInfo/CtlgAssign exists in 3.3, not in 3.2 }
    with G.Award.AwardInfo.CtlgAssign.Add do
    begin
      CtlgID := 'K1';
      CtlgCode := 'C1';
    end;
    Options := LandrixGaebXmlDefaultWriteOptions;
    Raised := False;
    try
      LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv32, ge2013_10, gp83), Options, Diags);
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, 'element not in the target aborts in normal mode');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-001'), 'reported as error: ' + Diags.ToText);
    Diags.Clear;
    Options.Mode := gwmBestEffort;
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv32, ge2013_10, gp83), Options, Diags);
    Check(not Contains(S, 'CtlgAssign'), 'best effort leaves it out');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-001'), 'loss reported');
    Check(not Diags.HasErrors, 'as warning, not as error');
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      LandrixGaebXmlDefaultWriteOptions, nil);
    Check(Contains(S, '<CtlgID>K1</CtlgID>'), 'written where allowed');
    Check(Pos('/GAEB[1]/Award[1]/AwardInfo[1]', string(Diags[Integer(Diags.Count) - 1].Path)) = 1,
      'loss reported with element path and index');
    Raised := False;
    try
      LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp89),
        LandrixGaebXmlDefaultWriteOptions, nil);
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, 'X89 has no profile');
  finally
    G.Free;
    Diags.Free;
  end;
end;

procedure TestEmptyValuesSurvive;
var
  G: TLandrixGaebXmlGAEB;
  S: TLandrixXmlUtf8;
begin
  G := Read(Doc33('<OWN><Address><Name1/><Street></Street><PCode/><City/></Address></OWN>'));
  try
    Check(G.Award.OWN.Address.Name1 = '', 'empty value reads as ''''');
    Check(G.Award.OWN.Address.IsMarkedEmpty('Name1'), 'but carries an empty mark');
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      Unchecked, nil);
    Check(Contains(S, '<Name1/>') and Contains(S, '<Street/>') and Contains(S, '<City/>'),
      'empty mandatory elements written back');
    G.Award.OWN.Address.Name1 := 'Owner';
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      Unchecked, nil);
    Check(Contains(S, '<Name1>Owner</Name1>'), 'a value wins over the mark');
    G.Award.OWN.Address.Clear;
    Check(not G.Award.OWN.Address.IsMarkedEmpty('Street'), 'Clear removes the marks');
  finally
    G.Free;
  end;
  G := TLandrixGaebXmlGAEB.Create;
  try
    G.Award.OWN.Address.City := 'X';
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp83),
      Unchecked, nil);
    Check(not Contains(S, '<Name1'), 'no placeholders for values never set');
  finally
    G.Free;
  end;
end;

{ ---- local corpus ---- }

var
  CorpusWritten, CorpusStable, CorpusFailed: Integer;
  CorpusFailures: TStringList;
  { when build/written exists, the written files are stored there for an
    external check (build/ is git-ignored; the files may hold customer data) }
  CorpusDumpDir: string;

procedure Dump(const RelName: string; const S: TLandrixXmlUtf8);
var
  Name: string;
  I: Integer;
  Stream: TFileStream;
begin
  if CorpusDumpDir = '' then
    Exit;
  Name := RelName;
  for I := 1 to Length(Name) do
    if Name[I] = '/' then
      Name[I] := '_';
  Stream := TFileStream.Create(CorpusDumpDir + Name, fmCreate);
  try
    if S <> '' then
      Stream.WriteBuffer(S[1], Length(S));
  finally
    Stream.Free;
  end;
end;

procedure CorpusFile(const FileName, RelName: string);
var
  Det: TLandrixGaebDetection;
  G, G2: TLandrixGaebXmlGAEB;
  Options: TLandrixGaebXmlWriteOptions;
  Out1, Out2: TLandrixXmlUtf8;
begin
  Det := LandrixGaebDetectFile(FileName, nil, 0);
  if (Det.Format <> gfXml) or not Det.Accepted or not (Det.Target.Phase in [gp80, gp81, gp82, gp83, gp84, gp85, gp86, gp87]) or
    not ((Det.Target.Version = gv32) or (Det.Target.Version = gv33)) or
    not LandrixGaebTargetIsSupported(Det.Target, True) then
    Exit;
  Options := LandrixGaebXmlDefaultWriteOptions;
  Options.Mode := gwmBestEffort;
  Options.PreserveScale := True;
  G := nil;
  G2 := nil;
  try
    try
      G := LandrixGaebXmlReadFile(FileName, nil, 0, Det);
      Out1 := LandrixGaebXmlWriteUtf8(G, Det.Target, Options, nil);
      Inc(CorpusWritten);
      Dump(RelName, Out1);
      G2 := LandrixGaebXmlReadBuffer(Pointer(Out1), Length(Out1), nil, Det);
      Out2 := LandrixGaebXmlWriteUtf8(G2, Det.Target, Options, nil);
      if Out1 = Out2 then
        Inc(CorpusStable)
      else
        CorpusFailures.Add(RelName + ': second write differs');
    except
      on E: Exception do
      begin
        Inc(CorpusFailed);
        CorpusFailures.Add(RelName + ': ' + E.ClassName);
      end;
    end;
  finally
    G2.Free;
    G.Free;
  end;
end;

procedure CorpusDir(const Dir, Rel: string);
var
  SR: TSearchRec;
begin
  if FindFirst(Dir + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then
        Continue;
      if (SR.Attr and faDirectory) <> 0 then
        CorpusDir(Dir + SR.Name + PathDelim, Rel + SR.Name + '/')
      else
        CorpusFile(Dir + SR.Name, Rel + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TestLocalWrite;
var
  Local: string;
begin
  Local := LocalDataDir;
  if not DirectoryExists(Local) then
  begin
    Skip('local corpus not present');
    Exit;
  end;
  CorpusWritten := 0;
  CorpusStable := 0;
  CorpusFailed := 0;
  CorpusDumpDir := RepositoryRoot + 'build' + PathDelim + 'written' + PathDelim;
  if not DirectoryExists(CorpusDumpDir) then
    CorpusDumpDir := '';
  CorpusFailures := TStringList.Create;
  try
    CorpusDir(Local + 'xml' + PathDelim, 'xml/');
    CorpusDir(Local + 'official' + PathDelim, 'official/');
    LocalSummary('  Local.Write: ' + IntToStr(CorpusWritten) + ' file(s) written, ' + IntToStr(CorpusStable) + ' stable, ' +
      IntToStr(CorpusFailed) + ' failed');
    if CorpusFailures.Count > 0 then
      Fail(IntToStr(CorpusFailures.Count) + ' problem(s):' + sLineBreak + CorpusFailures.Text);
    Check(CorpusWritten > 0, 'local files written');
  finally
    CorpusFailures.Free;
    CorpusFailures := nil;
  end;
end;

function PairFile(const ARule, ACase, AName: string): TLandrixXmlUtf8;
begin
  Result := ReadFileBytes(RepositoryRoot + 'tests' + PathDelim + 'data' + PathDelim + 'rules' + PathDelim +
    ARule + PathDelim + ACase + PathDelim + AName);
end;

{ Unit prices get UPFracDig digits with the option, the digits of the
  schema type without it; output padded to three digits passes the pair
  rule of a request with UPFracDig 2. }
procedure TestUPFracDig;
const
  Rule = 'GAEB-BR-PAIR-83-84-003';
var
  Request, Bid, Bid2: TLandrixGaebXmlGAEB;
  Target83, Target84: TLandrixGaebTarget;
  Options: TLandrixGaebXmlWriteOptions;
  Diags: TLandrixGaebDiagnostics;
  Out1: TLandrixXmlUtf8;
  Errors, Warnings: Integer;
begin
  Target83 := LandrixGaebTarget(gv33, ge2021_05, gp83);
  Target84 := LandrixGaebTarget(gv33, ge2021_05, gp84);
  Diags := TLandrixGaebDiagnostics.Create;
  Request := Read(PairFile(Rule, 'pair-valid-1', 'first.x83'));
  Bid := Read(PairFile(Rule, 'pair-valid-1', 'second.x84'));
  Bid2 := nil;
  try
    Options := LandrixGaebXmlDefaultWriteOptions;
    Out1 := LandrixGaebXmlWriteUtf8(Bid, Target84, Options, Diags);
    Check(Contains(Out1, '<UP>2.500</UP>'), 'without the option: digits of the schema type');
    Bid2 := Read(Out1);
    Diags.Clear;
    LandrixGaebCheckPair(Request, Target83, Bid2, Target84, Diags);
    CheckEquals(0, Diags.CountOf(Rule), 'padded zeros are not significant: ' + Diags.ToText);

    Options.UPFracDig := 2;
    Diags.Clear;
    Out1 := LandrixGaebXmlWriteUtf8(Bid, Target84, Options, Diags);
    CheckEquals(0, Integer(Diags.Count), 'no diagnostics: ' + Diags.ToText);
    Check(Contains(Out1, '<UP>2.50</UP>') and Contains(Out1, '<UP>1.00</UP>'), 'UP with two digits');
    Check(Contains(Out1, '<Qty>4.000</Qty>'), 'other decimals keep the digits of their type');
    Options.UPFracDig := 3;
    Out1 := LandrixGaebXmlWriteUtf8(Bid, Target84, Options, Diags);
    Check(Contains(Out1, '<UP>2.500</UP>'), 'UP with three digits');
    FreeAndNil(Bid);

    Bid := Read(PairFile('GAEB-BR-PAIR-83-84-005', 'pair-valid-1', 'second.x84'));
    Options.UPFracDig := 2;
    Out1 := LandrixGaebXmlWriteUtf8(Bid, Target84, Options, Diags);
    Check(Contains(Out1, '<UPComp1>1.50</UPComp1>') and Contains(Out1, '<UPComp2>1.00</UPComp2>'),
      'unit price components with two digits');
    FreeAndNil(Bid);

    Bid := Read(PairFile(Rule, 'pair-invalid-1', 'second.x84'));
    Diags.Clear;
    Out1 := LandrixGaebXmlWriteCollect(Bid, Target84, Options, Diags, Errors, Warnings);
    CheckEquals(1, Diags.CountOf('GAEB-WRT-002'), 'a price with three significant digits is a loss: ' +
      Diags.ToText);
    Check(not Contains(Out1, '<UP>2.50</UP>') and not Contains(Out1, '<UP>2.51</UP>'), 'never rounded');
  finally
    Bid2.Free;
    Bid.Free;
    Request.Free;
    Diags.Free;
  end;
end;

{ GAEB DA XML 3.4/2026-09: sustainability values written as read (xs:float
  text), TimeQu with three fraction digits; both are losses for 3.3. }
procedure TestVersion34;
var
  G, G2: TLandrixGaebXmlGAEB;
  It: TLandrixGaebXmlItem;
  Ind: TLandrixGaebXmlSustainabilityIndicator;
  St: TLandrixGaebXmlLifeCycleStage;
  Diags: TLandrixGaebDiagnostics;
  Options: TLandrixGaebXmlWriteOptions;
  S: TLandrixXmlUtf8;
  Raised: Boolean;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  G := Read(Doc33(Body));
  G2 := nil;
  try
    It := G.Award.BoQ.BoQBody.Itemlist.Children[0] as TLandrixGaebXmlItem;
    Check(It.TimeQu.TrySetText('1.125'), 'TimeQu with three fraction digits');
    Ind := It.Sustainability.Indicator.Add;
    Ind.Key := 'GWP';
    Ind.Value := '4.7650';
    Ind.UoM := 'kg';
    St := Ind.Stage.Add;
    St.Key := 'A1-A3';
    St.Value := '1E3';
    It.HoldOutType := 'DismantleUseItem';
    Check(It.UseDur.TrySetText('2.00'), 'duration of the hold-out item');
    It.UseDurLblTime := 'day';
    { TimeQu is not part of X83: written as X81 }
    try
      S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv34, ge2026_09, gp81),
        LandrixGaebXmlDefaultWriteOptions, Diags);
    except
      on ELandrixGaebError do
      begin
        Check(False, '3.4 written: ' + Diags.ToText);
        Exit;
      end;
    end;
    Check(not Diags.HasErrors and (Diags.CountOf('GAEB-WRT-001') + Diags.CountOf('GAEB-WRT-002') = 0),
      '3.4: no error, no loss: ' + Diags.ToText);
    Check(Contains(S, '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA81/3.4">'), 'namespace of 3.4');
    Check(Contains(S, '<Version>3.4</Version>') and Contains(S, '<VersDate>2026-09</VersDate>'), 'Version and VersDate');
    Check(Contains(S, '<TimeQu>1.125</TimeQu>'), 'TimeQu keeps three fraction digits');
    Check(Contains(S, '<HoldOutType>DismantleUseItem</HoldOutType>'), 'hold-out type of 3.4');
    Check(Contains(S, '<Indicator Key="GWP" Value="4.7650" UoM="kg">'), 'float text written as it is');
    Check(Contains(S, '<Stage Key="A1-A3" Value="1E3"/>'), 'exponent form written as it is');
    G2 := Read(S);
    It := G2.Award.BoQ.BoQBody.Itemlist.Children[0] as TLandrixGaebXmlItem;
    Check(It.HasSustainability, 'read back');
    CheckEqualsGaebStr('4.7650', It.Sustainability.Indicator[0].Value, 'value read back as text');
    { 3.3 has neither Sustainability nor a third fraction digit in TimeQu
      nor the hold-out type DismantleUseItem }
    Diags.Clear;
    Raised := False;
    try
      LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp81), Unchecked, Diags);
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, '3.3: normal mode aborts');
    Options := Unchecked;
    Options.Mode := gwmBestEffort;
    Diags.Clear;
    S := LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp81), Options, Diags);
    Check(not Contains(S, 'Sustainability') and not Contains(S, 'TimeQu'), '3.3: both left out');
    CheckEquals(1, Diags.CountOf('GAEB-WRT-001'), 'Sustainability reported as loss: ' + Diags.ToText);
    CheckEquals(1, Diags.CountOf('GAEB-WRT-002'), 'TimeQu reported as loss: ' + Diags.ToText);
    { the value is written; the check of the output rejects it }
    Diags.Clear;
    Options := LandrixGaebXmlDefaultWriteOptions;
    Options.Mode := gwmBestEffort;
    LandrixGaebXmlWriteUtf8(G, LandrixGaebTarget(gv33, ge2021_05, gp81), Options, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-CHK-006'), 'DismantleUseItem reported by the check: ' + Diags.ToText);
  finally
    G2.Free;
    G.Free;
    Diags.Free;
  end;
end;

procedure Register;
begin
  RegisterTest('XmlWriter.Basics', TestWriteBasics);
  RegisterTest('XmlWriter.StableRoundTrip', TestStableRoundTrip);
  RegisterTest('XmlWriter.TargetValues', TestTargetValues);
  RegisterTest('XmlWriter.DecimalTooPrecise', TestDecimalTooPrecise);
  RegisterTest('XmlWriter.Modes', TestModes);
  RegisterTest('XmlWriter.EmptyValuesSurvive', TestEmptyValuesSurvive);
  RegisterTest('XmlWriter.UPFracDig', TestUPFracDig);
  RegisterTest('XmlWriter.Version34', TestVersion34);
  RegisterTest('Local.Write', TestLocalWrite);
end;

end.
