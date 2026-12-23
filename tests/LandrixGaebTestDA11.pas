{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Tests of LandrixGaebDA11Reader and of the detection of DA11 (REB-VB
  23.003): the synthetic file tests/data/legacy-formats/takeoff.d11,
  records built here, and the local corpus (skipped when missing; counts
  only, never values). }

unit LandrixGaebTestDA11;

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
  LandrixGaebXmlCheck,
  LandrixGaebBoQ,
  LandrixGaebDA11Reader,
  LandrixGaebTestXmlCompare,
  LandrixGaebTestFramework;

const
  CRLF = #13#10;

function Pad(const S: AnsiString; ALength: Integer): AnsiString;
begin
  Result := S;
  while Length(Result) < ALength do
    Result := Result + ' ';
end;

{ Record 00 of edition AEdition with the OZ mask AMask. }
function R00(const AEdition, AMask: AnsiString): AnsiString;
begin
  Result := '00' + Pad('ORDER', 8) + '23.003' + Pad(AEdition, 4) + Pad('Heading', 51) + Pad(AMask, 9) + CRLF;
end;

{ Record 11 with the OZ AOZ (nine columns) and the columns 12 to 80. }
function R11(const AOZ, ARest: AnsiString): AnsiString;
begin
  Result := '11' + Pad(AOZ, 9) + Pad(ARest, 69) + CRLF;
end;

function SampleFile: string;
begin
  Result := RepositoryRoot + 'tests' + PathDelim + 'data' + PathDelim + 'legacy-formats' + PathDelim +
    'takeoff.d11';
end;

function ReadSource(const ASource: AnsiString; ADiags: TLandrixGaebDiagnostics): TLandrixGaebXmlGAEBQD;
var
  Det: TLandrixGaebDetection;
  Target: TLandrixGaebTarget;
begin
  Result := LandrixGaebDA11ReadBuffer(Pointer(ASource), Integer(Length(ASource)),
    LandrixGaebDA11DefaultReadOptions, ADiags, Det, Target);
end;

function Raises(const ASource: AnsiString; const APart: string): Boolean;
var
  G: TLandrixGaebXmlGAEBQD;
begin
  Result := False;
  try
    G := ReadSource(ASource, nil);
    G.Free;
  except
    on E: ELandrixGaebError do
      Result := Pos(APart, E.Message) > 0;
  end;
end;

function Blanks(ACount: Integer): TLandrixGaebString;
begin
  Result := '';
  while Length(Result) < ACount do
    Result := Result + ' ';
end;

{ ---- detection ---- }

procedure TestDetect;
var
  S: AnsiString;
  Det: TLandrixGaebDetection;
begin
  S := R00('2009', '11PPPP000') + R11('01  10', 'row');
  Det := LandrixGaebDetectBuffer(Pointer(S), Integer(Length(S)), False, nil);
  Check(Det.Format = gfDA11, 'DA11 detected');
  Check(Det.Accepted, 'accepted');
  CheckEqualsStr('2009', Det.SourceVersion, 'edition of the REB-VB');
  CheckEqualsStr('', Det.SourcePhase, 'no phase');
  Check(Det.Target.Phase = gpUnknown, 'no XML target');
  CheckEqualsStr('DA11 (REB 23.003)', LandrixGaebFormatToStr(gfDA11), 'name of the format');
  S := #$EF#$BB#$BF + CRLF + S;
  Check(LandrixGaebDetectFormat(Pointer(S), Integer(Length(S))) = gfDA11,
    'after a byte order mark and an empty line');
  S := R00('1979', '');
  Det := LandrixGaebDetectBuffer(Pointer(S), Integer(Length(S)), False, nil);
  Check(Det.Format = gfDA11, 'another edition is still DA11');
  CheckEqualsStr('1979', Det.SourceVersion, 'edition as found');
  S := '00' + Pad('ORDER', 8) + '23.004' + '2009' + Pad('', 60) + CRLF;
  Check(LandrixGaebDetectFormat(Pointer(S), Integer(Length(S))) <> gfDA11, 'another REB-VB is no DA11');
  S := R11('01  10', 'row') + R00('2009', '');
  Check(LandrixGaebDetectFormat(Pointer(S), Integer(Length(S))) <> gfDA11, 'record 00 must come first');
  Det := LandrixGaebDetectFile(SampleFile, nil, 0);
  Check(Det.Format = gfDA11, 'the sample file is DA11');
end;

{ ---- the sample file ---- }

procedure TestSample;
var
  G, G2: TLandrixGaebXmlGAEBQD;
  Det, Det2: TLandrixGaebDetection;
  Target: TLandrixGaebTarget;
  Diags: TLandrixGaebDiagnostics;
  Lines: TStringList;
  BoQ: TLandrixGaebXmlBoQQD;
  Item: TLandrixGaebXmlItemQD;
  Output: TLandrixXmlUtf8;
  Row: TLandrixGaebString;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  Lines := TStringList.Create;
  G := nil;
  G2 := nil;
  try
    G := LandrixGaebDA11ReadFile(SampleFile, LandrixGaebDA11DefaultReadOptions, Diags, Det, Target);
    Check(Det.Format = gfDA11, 'format of the input');
    Check((Target.Version = gv33) and (Target.Edition = ge2021_05) and (Target.Phase = gp31),
      'target 3.3/2021-05 X31');
    CheckEquals(1, Diags.CountOf('GAEB-D11-001'), 'the missing date is reported');
    CheckEquals(0, Diags.CountOf('GAEB-D11-002'), 'record 99 is accepted');
    CheckEquals(0, Diags.CountOf('GAEB-D11-003'), 'every OZ fits');
    CheckEquals(0, Diags.CountOf('GAEB-BR-D90-002'), 'no record numbers in DA11');
    Check(not Diags.HasErrors, 'no error: ' + Diags.ToText);
    CheckEqualsGaebStr('3.3', G.GAEBInfo.Version, 'Version');
    CheckEqualsGaebStr('2021-05', G.GAEBInfo.VersDate, 'VersDate');
    CheckEqualsGaebStr('', G.GAEBInfo.Date, 'Date stays missing');
    CheckEqualsGaebStr('31', G.QtyDeterm.DP, 'DP');
    CheckEqualsGaebStr('REB23003-2009', G.QtyDeterm.QtyDetermInfo.MethodDescription, 'MethodDescription');
    CheckEqualsGaebStr('A-4711', G.QtyDeterm.QtyDetermInfo.OrdDescr, 'OrdDescr');
    CheckEqualsGaebStr('Synthetic take-off, section 1', G.QtyDeterm.QtyDetermInfo.ProjDescr, 'ProjDescr');
    BoQ := G.QtyDeterm.BoQ;
    CheckEquals(4, Integer(BoQ.BoQBkdn.Count), 'four parts of the mask');
    CheckEqualsGaebStr('BoQLevel', BoQ.BoQBkdn[0].TypeElement, 'level 1');
    CheckEqualsGaebStr('2', BoQ.BoQBkdn[1].LengthElement, 'length of level 2');
    CheckEqualsGaebStr('Item', BoQ.BoQBkdn[2].TypeElement, 'item');
    CheckEqualsGaebStr('4', BoQ.BoQBkdn[2].LengthElement, 'length of the item number');
    CheckEqualsGaebStr('Index', BoQ.BoQBkdn[3].TypeElement, 'index');
    CheckEquals(2, Integer(BoQ.BoQBody.BoQCtgy.Count), 'two categories of level 1');
    CheckEqualsGaebStr('01', BoQ.BoQBody.BoQCtgy[0].RNoPart, 'first category');
    CheckEquals(2, Integer(BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy.Count), 'two categories below 01');
    Check(not BoQ.BoQBody.HasItemlist, 'no item list beside categories');
    CheckEquals(2, Integer(BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item.Count),
      'two items in 01.01');
    Item := BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0];
    CheckEqualsGaebStr('0010', Item.RNoPart, 'item number with zeros');
    CheckEqualsGaebStr('', Item.RNoIndex, 'no index');
    CheckEquals(2, Integer(Item.QtyDeterm.QDetermItem.Count),
      'the OZ written with blanks and with zeros is one item');
    Row := Item.QtyDeterm.QDetermItem[0].QTakeoff.Row;
    CheckEquals(80, Integer(Length(Row)), 'a row has 80 characters');
    CheckEqualsGaebStr(Blanks(11), Copy(Row, 1, 11), 'record type and OZ are blanks');
    Lines.LoadFromFile(SampleFile);
    CheckEqualsStr(Copy(Lines[1], 12, 69), string(Copy(Row, 12, 69)), 'columns 12 to 80 as in the file');
    Item := BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy[1].BoQBody.Itemlist.Item[0];
    CheckEquals(2, Integer(Item.QtyDeterm.QDetermItem.Count), 'two rows of 01.02.0010');
    Item := BoQ.BoQBody.BoQCtgy[1].BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0];
    CheckEqualsGaebStr('A', Item.RNoIndex, 'index');
    { with a date the document is a valid X31 and survives the round trip }
    Check(not LandrixGaebXmlCheckModelQD(G, Target, nil), 'without Date the content model check fails');
    G.GAEBInfo.Date := '2026-12-23';
    Diags.Clear;
    Check(LandrixGaebXmlCheckModelQD(G, Target, Diags), 'with Date the content model check passes: ' +
      Diags.ToText);
    Output := LandrixGaebXmlWriteQDUtf8(G, Target, LandrixGaebXmlDefaultWriteOptions, nil);
    G2 := LandrixGaebXmlReadQDBuffer(Pointer(Output), Integer(Length(Output)), nil, Det2);
    Lines.Clear;
    CompareGaebModelsQD(G, G2, Lines);
    CheckEquals(0, Lines.Count, 'the model survives writing and reading: ' + Lines.Text);
  finally
    G2.Free;
    G.Free;
    Lines.Free;
    Diags.Free;
  end;
end;

{ ---- masks ---- }

procedure TestMasks;
var
  G: TLandrixGaebXmlGAEBQD;
begin
  { an empty mask is the standard structure 1122PPPPI }
  G := ReadSource(R00('2009', '') + R11('0102  34B', 'row'), nil);
  try
    CheckEquals(4, Integer(G.QtyDeterm.BoQ.BoQBkdn.Count), 'standard mask: four parts');
    CheckEqualsGaebStr('02', G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy[0].RNoPart, 'level 2');
    CheckEqualsGaebStr('B',
      G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].RNoIndex, 'index');
  finally
    G.Free;
  end;
  { one level, no index, three columns not used }
  G := ReadSource(R00('2009', '11PPPP000') + R11(' 1  10', 'row') + R11('01001000', 'row'), nil);
  try
    CheckEquals(2, Integer(G.QtyDeterm.BoQ.BoQBkdn.Count), 'two parts');
    CheckEquals(1, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy.Count), 'one category');
    CheckEquals(1, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item.Count), 'one item');
    CheckEquals(2, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem.Count),
      'zeros in the columns not used are the same OZ');
  finally
    G.Free;
  end;
  { no level: the items lie in the body }
  G := ReadSource(R00('2009', 'PPPPPPPPI') + R11('      12', 'row'), nil);
  try
    CheckEquals(0, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy.Count), 'no category');
    CheckEqualsGaebStr('00000012', G.QtyDeterm.BoQ.BoQBody.Itemlist.Item[0].RNoPart, 'item number');
  finally
    G.Free;
  end;
  { records of one OZ that do not follow each other are one item, with its
    rows in file order; the item stands in its category, a category at the
    place of its first record }
  G := ReadSource(R00('2009', '11PPPP000') + R11('01  10', 'first') + R11('02  10', 'other') +
    R11('01  20', 'second item') + R11('01  10', 'later'), nil);
  try
    CheckEquals(2, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy.Count), 'two categories');
    CheckEqualsGaebStr('01', G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].RNoPart, 'category of the first record first');
    CheckEquals(2, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item.Count), 'two items in 01');
    CheckEqualsGaebStr('0010', G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].RNoPart, 'item 0010 first');
    CheckEquals(2,
      Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem.Count),
      'both rows of 01.0010');
    CheckEqualsGaebStr('first',
      Copy(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem[0].QTakeoff.Row, 12, 5),
      'the earlier row first');
    CheckEqualsGaebStr('later',
      Copy(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem[1].QTakeoff.Row, 12, 5),
      'the later row second');
    CheckEquals(1, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[1].BoQBody.Itemlist.Item.Count), 'one item in 02');
  finally
    G.Free;
  end;
  Check(Raises(R00('2009', '2211PPPPI'), 'OZ mask'), 'levels out of order');
  Check(Raises(R00('2009', '1122IPPPP'), 'OZ mask'), 'index before the item number');
  Check(Raises(R00('2009', '112200000'), 'OZ mask'), 'no item number');
  Check(Raises(R00('2009', '11PPPPxxx'), 'OZ mask'), 'other characters');
  Check(Raises(R00('2009', '11PPPP'), 'OZ mask'), 'columns not used must be zeros');
end;

{ ---- faults ---- }

procedure TestFaults;
var
  G: TLandrixGaebXmlGAEBQD;
  Diags: TLandrixGaebDiagnostics;
  S: AnsiString;
  Stream: TStringStream;
  Bill: TLandrixGaebBillOfQuantities;
  X: TLandrixGaebXmlGAEB;
  Det: TLandrixGaebDetection;
  Raised: Boolean;
begin
  Check(Raises(R00('1979', ''), 'edition 2009'), 'edition 1979 is not read');
  Check(Raises(R00('    ', ''), 'edition 2009'), 'no edition is not read');
  Check(Raises(R00('2009', '') + R11('0101  10', 'row') + R00('2009', ''), 'more than one record 00'),
    'a second record 00');
  Check(Raises('<GAEB/>', 'not a readable DA11'), 'XML is no DA11');
  Diags := TLandrixGaebDiagnostics.Create;
  try
    S := R00('2009', '11PPPP000') +
      R11('', 'blank OZ') +
      R11('0A  10', 'letter in a level') +
      R11('01  10001', 'columns not used') +
      R11('01  10', 'good' + #9 + 'tab') +
      Pad('12 another record', 80) + CRLF +
      '99' + CRLF;
    G := ReadSource(S, Diags);
    try
      CheckEquals(3, Diags.CountOf('GAEB-D11-003'), 'three records with an unusable OZ');
      CheckEquals(1, Diags.CountOf('GAEB-D11-002'), 'records of another type reported once');
      CheckEquals(1, Diags.CountOf('GAEB-D11-004'), 'control characters reported once');
      CheckEquals(1, Integer(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item.Count), 'one item kept');
      { 'good' stands in columns 12 to 15, the tab in column 16 }
      CheckEqualsGaebStr('good tab',
        Copy(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem[0].QTakeoff.Row, 12, 8),
        'the tab is a blank');
      CheckEquals(80,
        Integer(Length(G.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].QtyDeterm.QDetermItem[0].QTakeoff.Row)),
        'the row keeps its columns');
    finally
      G.Free;
    end;
  finally
    Diags.Free;
  end;
  { the bill of quantities and the XML reader name the DA11 reader or reject }
  S := R00('2009', '') + R11('0101  10', 'row');
  Stream := TStringStream.Create(S);
  try
    Raised := False;
    try
      Bill := TLandrixGaebBillOfQuantities.LoadFromStream(Stream, nil, 0);
      Bill.Free;
    except
      on E: ELandrixGaebError do
        Raised := Pos('LandrixGaebDA11ReadFile', E.Message) > 0;
    end;
    Check(Raised, 'the bill of quantities names the DA11 reader');
  finally
    Stream.Free;
  end;
  Raised := False;
  try
    X := LandrixGaebXmlReadBuffer(Pointer(S), Integer(Length(S)), nil, Det);
    X.Free;
  except
    on ELandrixGaebError do
      Raised := True;
  end;
  Check(Raised, 'the XML reader rejects DA11');
end;

{ ---- local corpus: counts only ---- }

var
  LocalFiles, LocalRead, LocalValid, LocalRows, LocalItems, LocalErrors: Integer;

procedure CountBody(ABody: TLandrixGaebXmlBoQBodyQD);
var
  I: TLandrixGaebListIndex;
begin
  for I := 0 to ABody.BoQCtgy.Count - 1 do
    CountBody(ABody.BoQCtgy[I].BoQBody);
  if ABody.HasItemlist then
    for I := 0 to ABody.Itemlist.Item.Count - 1 do
    begin
      Inc(LocalItems);
      Inc(LocalRows, Integer(ABody.Itemlist.Item[I].QtyDeterm.QDetermItem.Count));
    end;
end;

procedure WalkLocal(const ADir: string);
var
  SR: TSearchRec;
  G: TLandrixGaebXmlGAEBQD;
  Det: TLandrixGaebDetection;
  Target: TLandrixGaebTarget;
  Diags: TLandrixGaebDiagnostics;
  I: TLandrixGaebListIndex;
begin
  if FindFirst(ADir + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then
        Continue;
      if (SR.Attr and faDirectory) <> 0 then
      begin
        WalkLocal(ADir + SR.Name + PathDelim);
        Continue;
      end;
      { messages of exceptions may quote the file: nothing of them is kept }
      try
        if LandrixGaebDetectFile(ADir + SR.Name, nil, 0).Format <> gfDA11 then
          Continue;
        Inc(LocalFiles);
        Diags := TLandrixGaebDiagnostics.Create;
        try
          G := LandrixGaebDA11ReadFile(ADir + SR.Name, LandrixGaebDA11DefaultReadOptions, Diags, Det, Target);
          try
            Inc(LocalRead);
            for I := 0 to Diags.Count - 1 do
              if Diags[I].Severity >= gsError then
                Inc(LocalErrors);
            CountBody(G.QtyDeterm.BoQ.BoQBody);
            G.GAEBInfo.Date := '2026-12-23';
            if LandrixGaebXmlCheckModelQD(G, Target, nil) then
              Inc(LocalValid);
          finally
            G.Free;
          end;
        finally
          Diags.Free;
        end;
      except
        on Exception do
          ;
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TestLocal;
begin
  if not DirectoryExists(LocalDataDir) then
  begin
    Skip('local corpus not present');
    Exit;
  end;
  LocalFiles := 0;
  LocalRead := 0;
  LocalValid := 0;
  LocalRows := 0;
  LocalItems := 0;
  LocalErrors := 0;
  WalkLocal(LocalDataDir);
  LocalSummary('  Local.DA11: ' + IntToStr(LocalFiles) + ' file(s), ' + IntToStr(LocalRead) + ' read (' +
    IntToStr(LocalItems) + ' items, ' + IntToStr(LocalRows) + ' rows, ' + IntToStr(LocalErrors) +
    ' error(s)), ' + IntToStr(LocalValid) + ' valid against the content model with a date set');
  CheckEquals(LocalFiles, LocalRead, 'every local DA11 file is read');
  CheckEquals(LocalRead, LocalValid, 'every local DA11 file gives a valid X31');
end;

procedure Register;
begin
  RegisterTest('DA11.Detect', TestDetect);
  RegisterTest('DA11.Sample', TestSample);
  RegisterTest('DA11.Masks', TestMasks);
  RegisterTest('DA11.Faults', TestFaults);
  RegisterTest('Local.DA11', TestLocal);
end;

end.
