{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ The bid process X81 -> X83 -> X84 -> X86 on one synthetic project
  (tests/data/process): every document reads, checks and writes without a
  finding, the request X81 written as X83 is the X83, and the pair rules
  find nothing between request, bid and award (and do find a changed
  price). The process functions match request and bid, compute the
  totals and build the award from request and bid, which equals the
  award document but for owner and date. }

unit LandrixGaebTestProcess;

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
  LandrixGaebRules,
  LandrixGaebBoQ,
  LandrixGaebProcess,
  LandrixGaebTestXmlCompare,
  LandrixGaebTestNoValues,
  LandrixGaebTestFramework;

const
  Names: array[0..3] of string = ('request.x81', 'request.x83', 'bid.x84', 'award.x86');
  Phases: array[0..3] of TLandrixGaebPhase = (gp81, gp83, gp84, gp86);

function ProcessFile(const AName: string): TLandrixXmlUtf8;
begin
  Result := ReadFileBytes(RepositoryRoot + 'tests' + PathDelim + 'data' + PathDelim + 'process' + PathDelim + AName);
end;

function ReplaceAll(const S, APart, AWith: TLandrixXmlUtf8): TLandrixXmlUtf8;
var
  Rest: TLandrixXmlUtf8;
  P: Integer;
begin
  Result := '';
  Rest := S;
  P := Pos(APart, Rest);
  while P > 0 do
  begin
    Result := Result + Copy(Rest, 1, P - 1) + AWith;
    Rest := Copy(Rest, P + Integer(Length(APart)), MaxInt);
    P := Pos(APart, Rest);
  end;
  Result := Result + Rest;
end;

function RuleIds(ADiags: TLandrixGaebDiagnostics): string;
var
  I: TLandrixGaebListIndex;
begin
  Result := '';
  for I := 0 to ADiags.Count - 1 do
    Result := Result + ' ' + ADiags[I].RuleId;
end;

function Strict: TLandrixGaebXmlWriteOptions;
begin
  Result := LandrixGaebXmlDefaultWriteOptions;
  Result.Mode := gwmStrict;
end;

{ Reads a document of the process; the reader, the check and the rules add
  nothing, and it writes in strict mode for its own target. }
function Load(const ASource: TLandrixXmlUtf8; const AName: string; APhase: TLandrixGaebPhase;
  out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEB;
var
  Diags: TLandrixGaebDiagnostics;
  Det: TLandrixGaebDetection;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  Result := nil;
  try
    Result := LandrixGaebXmlReadBuffer(Pointer(ASource), Integer(Length(ASource)), Diags, Det);
    ATarget := Det.Target;
    Check(Det.Target.Phase = APhase, AName + ': phase');
    CheckEquals(0, Integer(Diags.Count), AName + ': read without diagnostics:' + RuleIds(Diags));
    Diags.Clear;
    Check(LandrixGaebXmlCheckBuffer(Pointer(ASource), Integer(Length(ASource)), Diags, Det),
      AName + ': the check accepts it');
    CheckEquals(0, Integer(Diags.Count), AName + ': check without diagnostics:' + RuleIds(Diags));
    Diags.Clear;
    LandrixGaebCheckRules(Result, ATarget, Diags);
    CheckEquals(0, Integer(Diags.Count), AName + ': rules without finding:' + RuleIds(Diags));
    Diags.Clear;
    LandrixGaebXmlWriteUtf8(Result, ATarget, Strict, Diags);
    CheckEquals(0, Integer(Diags.Count), AName + ': written without diagnostics:' + RuleIds(Diags));
  except
    Result.Free;
    Diags.Free;
    raise;
  end;
  Diags.Free;
end;

procedure TestChain;
var
  Docs: array[0..3] of TLandrixGaebXmlGAEB;
  Targets: array[0..3] of TLandrixGaebTarget;
  Diags: TLandrixGaebDiagnostics;
  Diffs: TStringList;
  Converted, Changed: TLandrixGaebXmlGAEB;
  ConvertedTarget, ChangedTarget: TLandrixGaebTarget;
  Output: TLandrixXmlUtf8;
  I: Integer;
begin
  for I := 0 to 3 do
    Docs[I] := nil;
  Converted := nil;
  Changed := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  Diffs := TStringList.Create;
  try
    for I := 0 to 3 do
      Docs[I] := Load(ProcessFile(Names[I]), Names[I], Phases[I], Targets[I]);

    { X81 -> X83: the request for bids is the description of the work with
      another DP; nothing is lost, the writer only reports the new DP }
    Output := LandrixGaebXmlWriteUtf8(Docs[0], LandrixGaebTarget(Targets[0].Version, Targets[0].Edition, gp83),
      Strict, Diags);
    CheckEqualsStr(' GAEB-WRT-003', RuleIds(Diags), 'request.x81 written as X83: only the DP is replaced');
    CheckNoFileValues(ProcessFile(Names[0]), Diags, 'request.x81 written as X83');
    Converted := Load(Output, 'request.x81 as X83', gp83, ConvertedTarget);
    CompareGaebModels(Docs[1], Converted, Diffs);
    CheckEqualsStr('/GAEB/GAEBInfo/Date', Trim(Diffs.Text), 'request.x81 as X83 is request.x83 but for the date');

    { X83 -> X84 and X84 -> X86: the pair rules find nothing }
    Diags.Clear;
    Check(LandrixGaebCheckPair(Docs[1], Targets[1], Docs[2], Targets[2], Diags), 'request -> bid: no error');
    CheckEquals(0, Integer(Diags.Count), 'request -> bid: no finding:' + RuleIds(Diags));
    Diags.Clear;
    Check(LandrixGaebCheckPair(Docs[2], Targets[2], Docs[3], Targets[3], Diags), 'bid -> award: no error');
    CheckEquals(0, Integer(Diags.Count), 'bid -> award: no finding:' + RuleIds(Diags));

    { an award with another price of the alternative (not in the totals):
      the award itself stays consistent, the pair rule finds the change }
    Output := ReplaceAll(ReplaceAll(ProcessFile('award.x86'), '<UP>12.00</UP>', '<UP>13.00</UP>'),
      '<IT>48.00</IT>', '<IT>52.00</IT>');
    Changed := Load(Output, 'award.x86 changed', gp86, ChangedTarget);
    Diags.Clear;
    Check(LandrixGaebCheckPair(Docs[2], Targets[2], Changed, ChangedTarget, Diags),
      'bid -> changed award: a warning, no error');
    CheckEqualsStr(' GAEB-BR-PAIR-84-86-002', RuleIds(Diags), 'bid -> changed award: the unit price');
    if Diags.Count = 1 then
      Check(Diags[0].Severity = gsWarning, 'bid -> changed award: severity warning');
  finally
    Changed.Free;
    Converted.Free;
    for I := 0 to 3 do
      Docs[I].Free;
    Diffs.Free;
    Diags.Free;
  end;
end;

function ProcessPath(const AName: string): string;
begin
  Result := RepositoryRoot + 'tests' + PathDelim + 'data' + PathDelim + 'process' + PathDelim + AName;
end;

function LoadBill(const AName: string): TLandrixGaebBillOfQuantities;
begin
  Result := TLandrixGaebBillOfQuantities.LoadFromFile(ProcessPath(AName), nil, 0);
end;

function NodeAt(ABill: TLandrixGaebBillOfQuantities; const AOZ: TLandrixGaebString;
  ACategory: Boolean): TLandrixGaebNode;
var
  C: TLandrixGaebCategory;
begin
  if ACategory then
  begin
    Check(ABill.FindCategory(AOZ, C) = gfrFound, string(AOZ) + ' found');
    Result := C;
  end
  else
    Check(ABill.FindItem(AOZ, '', Result) = gfrFound, string(AOZ) + ' found');
end;

function DecOf(const S: string): TLandrixGaebDecimal;
begin
  Result.Clear;
  Check(Result.TrySetText(LandrixXmlStringToUtf8(S)), S + ' is a decimal');
end;

procedure CheckSum(const ASum: TLandrixGaebSum; const AExpected: string; const AMsg: string);
begin
  Check(ASum.Known, AMsg + ': known');
  Check(ASum.Blocker = nil, AMsg + ': no blocker');
  Check(ASum.Value.Equals(DecOf(AExpected)), AMsg + ': ' + LandrixXmlUtf8ToString(ASum.Value.Text) + ' = ' + AExpected);
end;

function StaleRaises(AMatching: TLandrixGaebMatching; ACase: Integer): Boolean;
begin
  Result := False;
  try
    case ACase of
      0: AMatching.Count;
      1: AMatching.Entries(0);
      2: AMatching.CountOf(gmkPair);
      3: AMatching.PartnerOf(nil);
    else
      LandrixGaebComputeSum(AMatching.Right, nil, AMatching);
    end;
  except
    on ELandrixGaebError do
      Result := True;
  end;
end;

procedure TestMatching;
var
  Request, Bid: TLandrixGaebBillOfQuantities;
  M: TLandrixGaebMatching;
  E: TLandrixGaebMatch;
  N, I1, I4: TLandrixGaebNode;
  I: Integer;
begin
  Request := nil;
  Bid := nil;
  M := nil;
  try
    Request := LoadBill('request.x83');
    Bid := LoadBill('bid.x84');
    M := TLandrixGaebMatching.Create(Request, Bid);
    CheckEquals(7, M.Count, 'two categories and five items');
    CheckEquals(7, M.CountOf(gmkPair), 'all are pairs');
    for I := 0 to M.Count - 1 do
    begin
      E := M.Entries(I);
      Check(E.Left = Request.Nodes(I), 'left in document order');
      CheckEqualsGaebStr(E.Left.OZ, E.Right.OZ, 'pair with the same OZ');
      Check(E.Left.Kind = E.Right.Kind, 'pair of the same kind');
    end;
    I1 := NodeAt(Request, '01.0010', False);
    N := NodeAt(Bid, '1.10', False);
    Check(M.PartnerOf(I1) = N, 'partner of the request item');
    Check(M.PartnerOf(N) = I1, 'partner of the bid item');
    CheckEqualsGaebStr(I1.OZKey, N.OZKey, 'numeric parts by value');
    Check(NodeAt(Request, '01', True).OZKey <> '', 'a category has a key');
    M.Free;
    M := nil;

    { the bid changed: 01.0010 removed, 02.0010 twice, 02.0030 new }
    Bid.Remove(N);
    Bid.AddItem(TLandrixGaebCategory(NodeAt(Bid, '02', True)), '0010');
    Bid.AddItem(TLandrixGaebCategory(NodeAt(Bid, '02', True)), '30');
    M := TLandrixGaebMatching.Create(Request, Bid);
    CheckEquals(5, M.CountOf(gmkPair), 'pairs: two categories, three items');
    CheckEquals(1, M.CountOf(gmkOnlyLeft), 'only left: the removed item');
    CheckEquals(1, M.CountOf(gmkOnlyRight), 'only right: the new item');
    CheckEquals(3, M.CountOf(gmkAmbiguous), 'ambiguous: 02.0010 of the request and twice of the bid');
    CheckEquals(10, M.Count, 'all entries');
    Check(M.PartnerOf(I1) = nil, 'no partner of the removed item');
    I4 := NodeAt(Request, '02.0010', False);
    Check(M.PartnerOf(I4) = nil, 'no partner of an ambiguous item');
    E := M.Entries(M.Count - 1);
    Check((E.Kind = gmkOnlyRight) and (E.Left = nil) and (E.Right.OZ = '02.30'), 'the new item last');
    Check(M.PartnerOf(Request.Nodes(0)) = Bid.Nodes(0), 'categories stay pairs');

    { a structure change on either bill makes the matching stale }
    Check(not StaleRaises(M, 0), 'a current matching works');
    Request.Refresh;
    for I := 0 to 4 do
      Check(StaleRaises(M, I), 'a stale matching raises ' + IntToStr(I));
    M.Free;
    M := TLandrixGaebMatching.Create(Request, Bid);
    Bid.AddItem(TLandrixGaebCategory(NodeAt(Bid, '02', True)), '40');
    Check(StaleRaises(M, 0), 'AddItem on the right bill makes it stale');
  finally
    M.Free;
    Bid.Free;
    Request.Free;
  end;
end;

procedure TestTotals;
var
  Request, Bid, Award: TLandrixGaebBillOfQuantities;
  M: TLandrixGaebMatching;
  C1, C2: TLandrixGaebCategory;
  S: TLandrixGaebSum;
begin
  Request := nil;
  Bid := nil;
  Award := nil;
  M := nil;
  try
    Request := LoadBill('request.x83');
    Bid := LoadBill('bid.x84');
    Award := LoadBill('award.x86');
    C1 := TLandrixGaebCategory(NodeAt(Award, '01', True));
    C2 := TLandrixGaebCategory(NodeAt(Award, '02', True));
    { the alternative 01.0030 and the eventual item 02.0010 do not count }
    CheckSum(LandrixGaebComputeSum(Award, C1, nil), '65', 'award 01');
    CheckSum(LandrixGaebComputeSum(Award, C2, nil), '300', 'award 02');
    CheckSum(LandrixGaebComputeSum(Award, nil, nil), '365', 'award');

    { a bid has no kinds of its own: they come from the request }
    S := LandrixGaebComputeSum(Bid, nil, nil);
    Check(not S.Known and not S.Value.HasValue, 'bid without request: unknown');
    Check(S.Blocker = Bid.Nodes(0), 'bid without request: the first category blocks');
    M := TLandrixGaebMatching.Create(Request, Bid);
    CheckSum(LandrixGaebComputeSum(Bid, nil, M), '365', 'bid with the kinds of the request');
    try
      LandrixGaebComputeSum(Award, nil, M);
      Check(False, 'kinds of another bill raise');
    except
      on ELandrixGaebError do
        ;
    end;

    { an item without total makes the sum unknown; ApplyTotals writes the
      rest }
    TLandrixGaebItem(NodeAt(Award, '01.0010', False)).ClearIT;
    C1.Totals.ClearValue(gtfTotal);
    C2.Totals.ClearValue(gtfTotal);
    S := LandrixGaebComputeSum(Award, nil, nil);
    Check(not S.Known and (S.Blocker = NodeAt(Award, '01.0010', False)), 'the item without IT blocks');
    CheckEquals(2, LandrixGaebApplyTotals(Award, nil), 'category 01 and the bill unknown');
    Check(not C1.Totals.Value(gtfTotal).HasValue, 'unknown total not written');
    Check(C2.Totals.Value(gtfTotal).Equals(DecOf('300')), 'total of 02 written');
    TLandrixGaebItem(NodeAt(Award, '01.0010', False)).SetIT(DecOf('25.00'));
    CheckEquals(0, LandrixGaebApplyTotals(Award, nil), 'all known');
    Check(C1.Totals.Value(gtfTotal).Equals(DecOf('65')), 'total of 01 written');
    Check(Award.Totals.Value(gtfTotal).Equals(DecOf('365')), 'total of the bill');

    { a category with TotAfterDisc adds that; with a discount but without
      it the sum is unknown }
    C1.Totals.SetValue(gtfTotAfterDisc, DecOf('60.00'));
    CheckSum(LandrixGaebComputeSum(Award, nil, nil), '360', 'TotAfterDisc counts');
    C1.Totals.ClearValue(gtfTotAfterDisc);
    C1.Totals.SetValue(gtfDiscountPcnt, DecOf('5'));
    S := LandrixGaebComputeSum(Award, nil, nil);
    Check(not S.Known and (S.Blocker = C1), 'discount without TotAfterDisc blocks');
  finally
    M.Free;
    Award.Free;
    Bid.Free;
    Request.Free;
  end;
end;

procedure TestBuildAward;
var
  Request, Bid, Expected, Award: TLandrixGaebBillOfQuantities;
  Diags: TLandrixGaebDiagnostics;
  Diffs: TStringList;
  I: Integer;
  Raised: Boolean;
  Added: TFileValues;
  First: string;
begin
  Request := nil;
  Bid := nil;
  Expected := nil;
  Award := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  Diffs := TStringList.Create;
  try
    Request := LoadBill('request.x83');
    Bid := LoadBill('bid.x84');
    Expected := LoadBill('award.x86');
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(0, Integer(Diags.Count), 'built without diagnostics:' + RuleIds(Diags));
    Check(Award.Target.Phase = gp86, 'an X86');
    Check(Award.Document.Award.DP = '86', 'DP 86 in the model');
    { owner and date are not part of request and bid }
    Award.Owner.Name1 := 'Auftraggeber';
    Award.Owner.Street := 'Weg 1';
    Award.Owner.PCode := '12345';
    Award.Owner.City := 'Ort';
    Award.Document.GAEBInfo.Date := '2026-11-13';
    CompareGaebModels(Expected.Document, Award.Document, Diffs);
    CheckEqualsStr('', Trim(Diffs.Text), 'the built award is award.x86');
    Diags.Clear;
    LandrixGaebCheckRules(Award.Document, Award.Target, Diags);
    CheckEquals(0, Integer(Diags.Count), 'rules without finding:' + RuleIds(Diags));
    Diags.Clear;
    Check(LandrixGaebCheckPair(Bid.Document, Bid.Target, Award.Document, Award.Target, Diags),
      'bid -> built award: no error');
    CheckEquals(0, Integer(Diags.Count), 'bid -> built award: no finding:' + RuleIds(Diags));
    Award.Free;
    Award := nil;

    { a changed bid: what has no unique partner is reported and not taken }
    Bid.Remove(NodeAt(Bid, '01.0010', False));
    Bid.AddItem(TLandrixGaebCategory(NodeAt(Bid, '02', True)), '0010');
    TLandrixGaebItem(Bid.AddItem(TLandrixGaebCategory(NodeAt(Bid, '02', True)), '0030')).SetUP(DecOf('1.00'));
    Diags.Clear;
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    { category 02 and the bill lose the totals of the bid: 02 is computed
      from the award (02.0010 is provisional without total), the bill is
      unknown (01.0010 has no price) }
    CheckEqualsStr(' GAEB-PRC-002 GAEB-PRC-002 GAEB-PRC-001 GAEB-PRC-009 GAEB-PRC-009', RuleIds(Diags),
      'ambiguous twice, one new, totals not taken');
    CheckNoFileValues(ProcessFile('request.x83'), Diags, 'changed bid: request');
    CheckNoFileValues(ProcessFile('bid.x84'), Diags, 'changed bid: bid');
    Added := nil;
    SetLength(Added, 1);
    Added[0] := '1.00';
    CheckEquals(0, CountValueLeaks(Added, Diags, First), 'changed bid: no message contains the added price');
    Check(TLandrixGaebCategory(NodeAt(Award, '02', True)).Totals.Value(gtfTotal).Equals(DecOf('300')),
      'Total of 02 from the award');
    Check(not Award.Totals.Value(gtfTotal).HasValue, 'no Total of the bill');
    Check(not TLandrixGaebItem(NodeAt(Award, '01.0010', False)).UP.HasValue, 'no price without bid item');
    Check(not TLandrixGaebItem(NodeAt(Award, '02.0010', False)).UP.HasValue, 'no price for an ambiguous OZ');
    Check(TLandrixGaebItem(NodeAt(Award, '02.0020', False)).UP.Equals(DecOf('300')), 'the other prices');
    Check(Award.Contractor.Name1 = 'Bieter', 'contractor of the bid');

    { a Version read as empty is replaced and reported, the DP is not }
    Award.Free;
    Award := nil;
    Request.Document.GAEBInfo.Version := '';
    Request.Document.GAEBInfo.MarkEmpty('Version');
    Diags.Clear;
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-WRT-003'), 'replaced empty Version reported:' + RuleIds(Diags));
    Check(Pos('Version of the model', Diags.ToText) > 0, 'it is the Version: ' + Diags.ToText);
    for I := 0 to Integer(Diags.Count) - 1 do
      Check((Diags[I].Line = 0) and (Diags[I].Column = 0) and (Diags[I].Offset = -1),
        'no position of the internal buffer');

    { not offered, cash discount: reported, the caller decides }
    Award.Free;
    Award := nil;
    TLandrixGaebItem(NodeAt(Bid, '02.0020', False)).SetNotOffered(True);
    Bid.Document.Award.AwardInfo.CashDiscount.Add.DiscountPcnt := DecOf('2');
    Diags.Clear;
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-PRC-008'), 'not offered:' + RuleIds(Diags));
    CheckEquals(1, Diags.CountOf('GAEB-PRC-007'), 'cash discount:' + RuleIds(Diags));
    Check(TLandrixGaebItem(NodeAt(Award, '02.0020', False)).UP.HasValue, 'its price is still taken');
    for I := 0 to Integer(Diags.Count) - 1 do
      if Diags[I].RuleId = 'GAEB-PRC-008' then
      begin
        Check(Diags[I].Severity = gsWarning, 'not offered is a warning');
        CheckEqualsGaebStr(NodeAt(Award, '02.0020', False).Path, Diags[I].Path, 'at the award item');
      end
      else if Diags[I].RuleId = 'GAEB-PRC-007' then
        Check(Diags[I].Severity = gsInformation, 'cash discount is information');
    Check(not Award.Document.Award.HasAwardInfo or not Award.Document.Award.AwardInfo.HasCashDiscount,
      'the cash discount is not taken over');

    { currency and BoQID: compared as values, a difference raises }
    Award.Free;
    Award := nil;
    Request.Document.Award.AwardInfo.Cur := 'EUR';
    Bid.Document.Award.AwardInfo.Cur := 'eur'#13#10;
    Request.Document.Award.AwardInfo.BoQID := '{0A1B2C3D-4E5F-6A7B-8C9D-0E1F2A3B4C5D}';
    Bid.Document.Award.AwardInfo.BoQID := '0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d';
    Award := LandrixGaebBuildAward(Request, Bid, nil);
    Award.Free;
    Award := nil;
    { a Cur of spaces in AwardInfo counts as absent: PrjInfo/Cur decides }
    Bid.Document.Award.AwardInfo.Cur := '  ';
    Bid.Document.PrjInfo.Cur := 'CHF';
    Raised := False;
    try
      Award := LandrixGaebBuildAward(Request, Bid, nil);
    except
      on E: ELandrixGaebError do
        Raised := Pos('currency', E.Message) > 0;
    end;
    Check(Raised, 'PrjInfo/Cur behind a blank AwardInfo/Cur');
    { hyphens are part of a currency code }
    Bid.Document.Award.AwardInfo.Cur := 'EU-R';
    Raised := False;
    try
      Award := LandrixGaebBuildAward(Request, Bid, nil);
    except
      on E: ELandrixGaebError do
        Raised := Pos('currency', E.Message) > 0;
    end;
    Check(Raised, 'EU-R is no EUR');
    Bid.Document.Award.AwardInfo.Cur := 'CHF';
    Raised := False;
    try
      Award := LandrixGaebBuildAward(Request, Bid, nil);
    except
      on E: ELandrixGaebError do
        Raised := Pos('currency', E.Message) > 0;
    end;
    Check(Raised, 'another currency raises');
    Bid.Document.Award.AwardInfo.Cur := 'EUR';
    Bid.Document.Award.AwardInfo.BoQID := '0a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5e';
    Raised := False;
    try
      Award := LandrixGaebBuildAward(Request, Bid, nil);
    except
      on E: ELandrixGaebError do
        Raised := Pos('BoQID', E.Message) > 0;
    end;
    Check(Raised, 'another BoQID raises');

    { only X83 and X84 }
    Award.Free;
    Award := nil;
    try
      Award := LandrixGaebBuildAward(Bid, Request, nil);
      Check(False, 'swapped documents raise');
    except
      on ELandrixGaebError do
        ;
    end;
  finally
    Award.Free;
    Expected.Free;
    Bid.Free;
    Request.Free;
    Diffs.Free;
    Diags.Free;
  end;
end;

const
  DetailHead = '<Description><CompleteText><DetailTxt><Text><p><span>Text</span>';
  DetailTail = '</p></Text></DetailTxt></CompleteText></Description>';

function Envelope(const ADP, ABody: string): TLandrixXmlUtf8;
begin
  Result := LandrixXmlStringToUtf8('<?xml version="1.0" encoding="UTF-8"?>' +
    '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA' + ADP + '/3.3"><GAEBInfo><Version>3.3</Version>' +
    '<VersDate>2021-05</VersDate><Date>2026-11-12</Date><ProgSystem>Test</ProgSystem></GAEBInfo>' +
    '<PrjInfo><NamePrj>P</NamePrj></PrjInfo><Award><DP>' + ADP + '</DP><BoQ ID="B1"><BoQInfo><Name>LV</Name>' +
    '<BoQBkdn><Type>BoQLevel</Type><Length>2</Length><Num>Yes</Num></BoQBkdn>' +
    '<BoQBkdn><Type>Item</Type><Length>4</Length><Num>Yes</Num></BoQBkdn></BoQInfo>' +
    '<BoQBody><BoQCtgy ID="C1" RNoPart="01"><BoQBody><Itemlist>' + ABody +
    '</Itemlist></BoQBody></BoQCtgy></BoQBody></BoQ></Award></GAEB>');
end;

function BillOf(const ASource: TLandrixXmlUtf8): TLandrixGaebBillOfQuantities;
var
  Det: TLandrixGaebDetection;
  Doc: TLandrixGaebXmlGAEB;
begin
  Doc := LandrixGaebXmlReadBuffer(Pointer(ASource), Integer(Length(ASource)), nil, Det);
  Result := TLandrixGaebBillOfQuantities.Create(Doc, Det.Target, True);
end;

{ What request.x83 and bid.x84 do not have: bidder complements of items
  and sub descriptions with numbers written differently, markup items. }
procedure TestBuildAwardDetails;
var
  Request, Bid, Award: TLandrixGaebBillOfQuantities;
  Diags: TLandrixGaebDiagnostics;
  Item: TLandrixGaebItem;
  Markup: TLandrixGaebMarkupItem;
  RequestSource, BidSource: TLandrixXmlUtf8;
begin
  Request := nil;
  Bid := nil;
  Award := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  try
    RequestSource := Envelope('83',
      '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="01"><ComplBody><p><span>Typ</span></p></ComplBody></TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="3"><ComplBodyInt Value="0"/><ComplBody><p><span>0</span></p></ComplBody>' +
      '</TextComplement>' + DetailTail + '<SumDescr>Yes</SumDescr><SubDescr><SubDNo>01</SubDNo>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="002"><ComplBody><p><span>Farbe</span></p></ComplBody></TextComplement>' +
      DetailTail + '<Qty>2</Qty><QU>St</QU></SubDescr></Item>' +
      '<MarkupItem ID="M1" RNoPart="0020"><MarkupType>AllInCat</MarkupType>' + DetailHead + DetailTail +
      '</MarkupItem>' +
      '<MarkupItem ID="M2" RNoPart="0030"><MarkupType>AllInCat</MarkupType>' + DetailHead + DetailTail +
      '</MarkupItem>');
    Request := BillOf(RequestSource);
    BidSource := Envelope('84',
      '<Item ID="I1" RNoPart="0010"><UP>3.00</UP><IT>3.00</IT>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="1"><ComplBody><p><span>Typ B</span></p></ComplBody></TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="3"><ComplBodyInt Value=" 7 "/><ComplBody><p><span>7</span></p></ComplBody>' +
      '</TextComplement>' + DetailTail + '<SubDescr><SubDNo>1</SubDNo>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="2"><ComplBody><p><span>Rot</span></p></ComplBody></TextComplement>' +
      DetailTail + '<UP>1.50</UP></SubDescr></Item>' +
      '<MarkupItem ID="M1" RNoPart="0020"><ITMarkup>100.00</ITMarkup><Markup>10.000</Markup>' +
      '<DiscountPcnt>5.000</DiscountPcnt><IT>9.50</IT></MarkupItem>' +
      '<MarkupItem ID="M2" RNoPart="0030"><IT>1.00</IT></MarkupItem>');
    Bid := BillOf(BidSource);
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEqualsStr(' GAEB-PRC-004', RuleIds(Diags), 'only the markup item without Markup and ITMarkup');
    CheckNoFileValues(RequestSource, Diags, 'markup item without Markup: request');
    CheckNoFileValues(BidSource, Diags, 'markup item without Markup: bid');
    if Diags.Count = 1 then
      CheckEqualsGaebStr(Award.Nodes(3).Path, Diags[0].Path, 'at the markup item of the award');
    Item := TLandrixGaebItem(NodeAt(Award, '01.0010', False));
    Check(Item.UP.Equals(DecOf('3')), 'unit price');
    CheckEquals(2, Item.ComplementCount, 'two complements of the item');
    CheckEqualsGaebStr('Typ B', Item.Complements(0).BodyText, 'complement 01 taken from 1');
    CheckEqualsGaebStr('7', Item.Complements(1).SyntaxNode.ComplBodyInt.Value, 'integer without white space');
    CheckEqualsGaebStr('7', Item.Complements(1).BodyText, 'integer as body text');
    CheckEquals(1, Item.SubDescriptionCount, 'one sub description');
    Check(Item.SubDescriptions(0).UP.Equals(DecOf('1.5')), 'sub description 01 priced from 1');
    CheckEquals(1, Item.SubDescriptions(0).ComplementCount, 'one complement of the sub description');
    CheckEqualsGaebStr('Rot', Item.SubDescriptions(0).Complements(0).BodyText, 'complement 002 taken from 2');
    Markup := TLandrixGaebMarkupItem(NodeAt(Award, '01.0020', False));
    Check(Markup.ITMarkup.Equals(DecOf('100')) and Markup.MarkupPcnt.Equals(DecOf('10')) and
      Markup.DiscountPcnt.Equals(DecOf('5')) and Markup.IT.Equals(DecOf('9.5')), 'values of the markup item');
    Markup := TLandrixGaebMarkupItem(NodeAt(Award, '01.0030', False));
    Check(Markup.IT.Equals(DecOf('1')) and not Markup.ITMarkup.HasValue, 'what the bid has');
    Award.Free;
    Award := nil;
    Bid.Free;
    Bid := nil;
    Request.Free;
    Request := nil;
    Diags.Clear;

    { numbers of another kind: a decimal where the request asks for an
      integer is left out and reported, an integer where it asks for a
      decimal is taken }
    Request := BillOf(Envelope('83',
      '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="3"><ComplBodyInt Value="0"/><ComplBody><p><span>0</span></p></ComplBody>' +
      '</TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="4"><ComplBodyDec Value="0"/><ComplBody><p><span>0</span></p></ComplBody>' +
      '</TextComplement>' + DetailTail + '</Item>'));
    Bid := BillOf(Envelope('84',
      '<Item ID="I1" RNoPart="0010"><UP>3.00</UP><IT>3.00</IT>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl="3"><ComplBodyDec Value="2.50"/><ComplBody><p><span>2.50</span></p></ComplBody>' +
      '</TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="4"><ComplBodyInt Value="3"/><ComplBody><p><span>3</span></p></ComplBody>' +
      '</TextComplement>' + DetailTail + '</Item>'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEqualsStr(' GAEB-PRC-010', RuleIds(Diags), 'the decimal for the integer reported');
    Item := TLandrixGaebItem(NodeAt(Award, '01.0010', False));
    Check(Item.UP.Equals(DecOf('3')), 'unit price taken');
    CheckEqualsGaebStr('0', Item.Complements(0).SyntaxNode.ComplBodyInt.Value, 'integer of the request stays');
    CheckEqualsStr('3', LandrixXmlUtf8ToString(Item.Complements(1).SyntaxNode.ComplBodyDec.Value.Text),
      'integer taken as decimal');
  finally
    Award.Free;
    Bid.Free;
    Request.Free;
    Diags.Free;
  end;
end;

{ An award X86 without BoQ (the schema allows it): no bill, no totals. }
procedure TestFillWithoutBill;
var
  B: TLandrixGaebBillOfQuantities;
  Diags: TLandrixGaebDiagnostics;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  B := BillOf(LandrixXmlStringToUtf8('<?xml version="1.0" encoding="UTF-8"?>' +
    '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA86/3.3"><GAEBInfo><Version>3.3</Version>' +
    '<VersDate>2021-05</VersDate><Date>2026-11-12</Date><ProgSystem>Test</ProgSystem></GAEBInfo>' +
    '<PrjInfo><NamePrj>P</NamePrj></PrjInfo><Award><DP>86</DP></Award></GAEB>'));
  try
    CheckEquals(0, LandrixGaebFillMissingTotals(B, nil, Diags), 'nothing written');
    CheckEquals(0, LandrixGaebApplyTotals(B, nil), 'ApplyTotals: nothing to sum');
    Check(not B.Document.Award.HasBoQ, 'no BoQ created');
    Check(not B.Totals.Exists, 'no totals of the bill');
    CheckEquals(0, Integer(Diags.Count), 'no message');
  finally
    B.Free;
    Diags.Free;
  end;
end;

{ ApplyTotals leaves an X83 alone; a sum too large for Total is not
  written; zero and a missing number of complements are different keys. }
{ Twenty amounts that each fit a decimal of GAEB; their sum does not. }
function OverflowItems: string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to 20 do
    Result := Result + '<Item ID="I' + IntToStr(I) + '" RNoPart="' + IntToStr(1000 + I) +
      '"><Qty>1</Qty><QU>St</QU><IT>900000000000000000</IT></Item>';
end;

procedure TestTotalsAndNumbers;
var
  Request, Bid, Award, B: TLandrixGaebBillOfQuantities;
  Diags: TLandrixGaebDiagnostics;
  Item: TLandrixGaebItem;
begin
  Request := nil;
  Bid := nil;
  Award := nil;
  B := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  try
    B := BillOf(Envelope('83', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU></Item>'));
    CheckEquals(0, LandrixGaebApplyTotals(B, nil), 'X83: nothing');
    Check(not B.Totals.Exists, 'no totals in an X83');
    B.Free;
    B := nil;
    { 2 x 60000000000.01 = 120000000000.02: 14 digits, too many for Total;
      2 x 50000000000.00 = 100000000000: 12 digits, fits }
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>60000000000.01</IT>' +
      '</Item><Item ID="I2" RNoPart="0020"><Qty>1</Qty><QU>St</QU><IT>60000000000.01</IT></Item>'));
    CheckEquals(0, LandrixGaebFillMissingTotals(B, nil, Diags), 'too large: nothing written');
    CheckEquals(1, Diags.CountOf('GAEB-PRC-006'), 'reported as missing');
    if Diags.Count = 1 then
      Check(Pos('does not fit', Diags[0].Message) > 0, 'too large, not unknown: ' + Diags[0].Message);
    Check(not B.Totals.Value(gtfTotal).HasValue, 'no Total of the bill');
    CheckEquals(2, LandrixGaebApplyTotals(B, nil), 'ApplyTotals: category and bill unwritten');
    B.Free;
    B := nil;
    { category 01 too large, category 02 and the bill unknown: two messages }
    Diags.Clear;
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>60000000000.01</IT>' +
      '</Item><Item ID="I2" RNoPart="0020"><Qty>1</Qty><QU>St</QU><IT>60000000000.01</IT></Item>' +
      '</Itemlist></BoQBody></BoQCtgy><BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' +
      '<Item ID="I3" RNoPart="0010"><Qty>1</Qty><QU>St</QU></Item>'));
    CheckEquals(0, LandrixGaebFillMissingTotals(B, nil, Diags), 'nothing written');
    CheckEquals(2, Diags.CountOf('GAEB-PRC-006'), 'unknown and too large apart');
    CheckEquals(2, Integer(Diags.Count), 'no other message');
    if Diags.Count = 2 then
    begin
      Check(Pos('1 total(s) left missing: the sum does not fit', Diags[0].Message + Diags[1].Message) > 0,
        'one too large');
      Check(Pos('2 total(s) left missing: the sum is unknown', Diags[0].Message + Diags[1].Message) > 0,
        'two unknown');
    end;
    B.Free;
    B := nil;
    { the exact sum overflows the decimal: too large, not unknown }
    Diags.Clear;
    B := BillOf(Envelope('86', OverflowItems));
    CheckEquals(0, LandrixGaebFillMissingTotals(B, nil, Diags), 'overflow: nothing written');
    CheckEquals(1, Diags.CountOf('GAEB-PRC-006'), 'overflow reported once');
    CheckEquals(1, Integer(Diags.Count), 'only the overflow');
    if Diags.Count = 1 then
      Check(Pos('does not fit', Diags[0].Message) > 0, 'overflow is too large: ' + Diags[0].Message);
    B.Free;
    B := nil;
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>50000000000.00</IT>' +
      '</Item><Item ID="I2" RNoPart="0020"><Qty>1</Qty><QU>St</QU><IT>50000000000.00</IT></Item>'));
    CheckEquals(2, LandrixGaebFillMissingTotals(B, nil, nil), 'trailing zeros do not count');
    Check(B.Totals.Value(gtfTotal).Equals(DecOf('100000000000')), 'Total of the bill');
    B.Free;
    B := nil;
    { 13 digits with one fraction digit fit; a third fraction digit does not }
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>-123456789012.3</IT></Item>'));
    CheckEquals(0, LandrixGaebApplyTotals(B, nil), '13 digits written');
    Check(B.Totals.Value(gtfTotal).Equals(DecOf('-123456789012.3')), 'negative Total with 13 digits');
    B.Free;
    B := nil;
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>1.001</IT>' +
      '</Item><Item ID="I2" RNoPart="0020"><Qty>1</Qty><QU>St</QU><IT>0.009</IT></Item>'));
    CheckEquals(0, LandrixGaebApplyTotals(B, nil), '1.010 has two fraction digits');
    Check(B.Totals.Value(gtfTotal).Equals(DecOf('1.01')), 'Total 1.01');
    B.Free;
    B := nil;
    B := BillOf(Envelope('86', '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU><IT>1.001</IT></Item>'));
    CheckEquals(2, LandrixGaebApplyTotals(B, nil), 'three fraction digits not written');
    Check(not B.Totals.Value(gtfTotal).HasValue, 'no Total 1.001');
    { complements: an empty MarkLbl takes nothing, 00 takes -0 }
    Request := BillOf(Envelope('83',
      '<Item ID="I1" RNoPart="0010"><Qty>1</Qty><QU>St</QU>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl=""><ComplBody><p><span>A</span></p></ComplBody></TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="00"><ComplBody><p><span>B</span></p></ComplBody></TextComplement>' +
      DetailTail + '<SumDescr>Yes</SumDescr><SubDescr><SubDNo> </SubDNo>' + DetailHead + DetailTail +
      '<Qty>2</Qty><QU>St</QU></SubDescr></Item>'));
    Bid := BillOf(Envelope('84',
      '<Item ID="I1" RNoPart="0010"><UP>1.00</UP><IT>1.00</IT>' + DetailHead +
      '<TextComplement Kind="Bidder" MarkLbl=""><ComplBody><p><span>Leer</span></p></ComplBody></TextComplement>' +
      '<TextComplement Kind="Bidder" MarkLbl="-0"><ComplBody><p><span>Null</span></p></ComplBody></TextComplement>' +
      DetailTail + '<SubDescr><SubDNo> </SubDNo>' + DetailHead + DetailTail + '<UP>4.00</UP></SubDescr></Item>'));
    Award := LandrixGaebBuildAward(Request, Bid, nil);
    Item := TLandrixGaebItem(NodeAt(Award, '01.0010', False));
    CheckEqualsGaebStr('A', Item.Complements(0).BodyText, 'no number takes nothing');
    CheckEqualsGaebStr('Null', Item.Complements(1).BodyText, '00 takes -0');
    CheckEquals(1, Item.SubDescriptionCount, 'one sub description');
    if Item.SubDescriptionCount = 1 then
      Check(not Item.SubDescriptions(0).UP.HasValue, 'a blank SubDNo takes no unit price');
  finally
    Award.Free;
    Bid.Free;
    Request.Free;
    B.Free;
    Diags.Free;
  end;
end;

function PricedItem(const APart, AIT: string): string;
begin
  Result := '<Item ID="P' + APart + '" RNoPart="' + APart + '"><UP>' + AIT + '</UP><IT>' + AIT + '</IT></Item>';
end;

function CountedItem(const APart: string): string;
begin
  Result := '<Item ID="Q' + APart + '" RNoPart="' + APart + '"><Qty>1</Qty><QU>St</QU></Item>';
end;

{ As Envelope, with two category levels: ABody is the item list of
  category 01.01. }
function Envelope2(const ADP, ABody: string): TLandrixXmlUtf8;
begin
  Result := LandrixXmlStringToUtf8('<?xml version="1.0" encoding="UTF-8"?>' +
    '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA' + ADP + '/3.3"><GAEBInfo><Version>3.3</Version>' +
    '<VersDate>2021-05</VersDate><Date>2026-11-12</Date><ProgSystem>Test</ProgSystem></GAEBInfo>' +
    '<PrjInfo><NamePrj>P</NamePrj></PrjInfo><Award><DP>' + ADP + '</DP><BoQ ID="B1"><BoQInfo><Name>LV</Name>' +
    '<BoQBkdn><Type>BoQLevel</Type><Length>2</Length><Num>Yes</Num></BoQBkdn>' +
    '<BoQBkdn><Type>BoQLevel</Type><Length>2</Length><Num>Yes</Num></BoQBkdn>' +
    '<BoQBkdn><Type>Item</Type><Length>4</Length><Num>Yes</Num></BoQBkdn></BoQInfo>' +
    '<BoQBody><BoQCtgy ID="C1" RNoPart="01"><BoQBody><BoQCtgy ID="C11" RNoPart="01"><BoQBody><Itemlist>' + ABody +
    '</Itemlist></BoQBody></BoQCtgy></BoQBody></BoQCtgy></BoQBody></BoQ></Award></GAEB>');
end;

function CtgyAt(ABill: TLandrixGaebBillOfQuantities; const AOZ: TLandrixGaebString): TLandrixGaebCategory;
begin
  Result := TLandrixGaebCategory(NodeAt(ABill, AOZ, True));
end;

{ Totals of the award where the bid has elements the award leaves out,
  and a category only in the request. }
procedure TestAwardTotals;
var
  Request, Bid, Award: TLandrixGaebBillOfQuantities;
  Diags: TLandrixGaebDiagnostics;
  Ctgy: TLandrixGaebCategory;
  LotGrp: TLandrixGaebXmlLotGrp;
  I, N: Integer;

  procedure Reset;
  begin
    Award.Free;
    Award := nil;
    Bid.Free;
    Bid := nil;
    Request.Free;
    Request := nil;
    Diags.Clear;
  end;

begin
  Request := nil;
  Bid := nil;
  Award := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  try
    { 0030 and category 03 only in the bid: the bid says 170.00 and
      175.00, the award holds 120.00 }
    Request := BillOf(Envelope('83', CountedItem('0010') + CountedItem('0020')));
    Bid := BillOf(Envelope('84', PricedItem('0010', '100.00') + PricedItem('0020', '20.00') +
      PricedItem('0030', '50.00') + '</Itemlist></BoQBody><Totals><Total>170.00</Total></Totals></BoQCtgy>' +
      '<BoQCtgy ID="C3" RNoPart="03"><BoQBody><Itemlist>' + PricedItem('0010', '5.00')));
    Bid.Totals.SetValue(gtfTotal, DecOf('175.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(3, Diags.CountOf('GAEB-PRC-001'), 'left out:' + RuleIds(Diags));
    CheckEquals(2, Diags.CountOf('GAEB-PRC-009'), 'category and bill recomputed:' + RuleIds(Diags));
    Ctgy := TLandrixGaebCategory(NodeAt(Award, '01', True));
    Check(Ctgy.Totals.Value(gtfTotal).Equals(DecOf('120')), 'Total of 01 from the award');
    Check(Award.Totals.Value(gtfTotal).Equals(DecOf('120')), 'Total of the bill from the award');
    Reset;
    { category 02 only in the request: no price, no Total (also not the
      one the request brought), reported; 01 and the bill keep the totals
      of the bid }
    Request := BillOf(Envelope('83', CountedItem('0010') + '</Itemlist></BoQBody></BoQCtgy>' +
      '<BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' + CountedItem('0010')));
    CtgyAt(Request, '02').Totals.SetValue(gtfTotal, DecOf('77.00'));
    { prices the request brings along (an imported P83 keeps them) }
    TLandrixGaebItem(NodeAt(Request, '02.0010', False)).SetUP(DecOf('77.00'));
    TLandrixGaebItem(NodeAt(Request, '02.0010', False)).SetIT(DecOf('77.00'));
    TLandrixGaebXmlItem(NodeAt(Request, '02.0010', False).SyntaxNode).UP110 := DecOf('77.00');
    TLandrixGaebXmlItem(NodeAt(Request, '02.0010', False).SyntaxNode).VAT := DecOf('7.00');
    Bid := BillOf(Envelope('84', PricedItem('0010', '100.00')));
    Ctgy := TLandrixGaebCategory(NodeAt(Bid, '01', True));
    Ctgy.Totals.SetValue(gtfTotal, DecOf('100.00'));
    Ctgy.Totals.SetValue(gtfTotAfterDisc, DecOf('90.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-PRC-009'), 'category only in the request:' + RuleIds(Diags));
    Ctgy := TLandrixGaebCategory(NodeAt(Award, '01', True));
    Check(Ctgy.Totals.Value(gtfTotAfterDisc).Equals(DecOf('90')), 'totals of 01 from the bid');
    Ctgy := TLandrixGaebCategory(NodeAt(Award, '02', True));
    Check(not Ctgy.Totals.Value(gtfTotal).HasValue, 'no Total of 02');
    Check(not TLandrixGaebItem(NodeAt(Award, '02.0010', False)).IT.HasValue, 'no IT of the request');
    Check(not TLandrixGaebItem(NodeAt(Award, '02.0010', False)).UP.HasValue, 'no UP of the request');
    Check(not TLandrixGaebXmlItem(NodeAt(Award, '02.0010', False).SyntaxNode).UP110.HasValue,
      'no UP110 of the request');
    Check(TLandrixGaebXmlItem(NodeAt(Award, '02.0010', False).SyntaxNode).VAT.Equals(DecOf('7')),
      'the VAT rate of the request stays');
    Reset;

    { a category only in the request whose sum is known: 0 }
    Request := BillOf(Envelope('83', CountedItem('0010') + '</Itemlist></BoQBody></BoQCtgy>' +
      '<BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' +
      '<Item ID="Q2" RNoPart="0010"><Provis>WithoutTotal</Provis><Qty>1</Qty><QU>St</QU></Item>'));
    Bid := BillOf(Envelope('84', PricedItem('0010', '100.00')));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-PRC-009'), 'known sum reported:' + RuleIds(Diags));
    Check(CtgyAt(Award, '02').Totals.Value(gtfTotal).Equals(DecOf('0')), 'Total 0 of 02');
    Reset;

    { only an ambiguous OZ in the bid: 01 recomputed (unknown) }
    Request := BillOf(Envelope('83', CountedItem('0010') + CountedItem('0020')));
    Bid := BillOf(Envelope('84', PricedItem('0010', '1.00') + '<Item ID="X" RNoPart="0010"><IT>2.00</IT></Item>' +
      PricedItem('0020', '3.00')));
    CtgyAt(Bid, '01').Totals.SetValue(gtfTotal, DecOf('6.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-PRC-001'), 'nothing only in the bid:' + RuleIds(Diags));
    Check(Diags.CountOf('GAEB-PRC-002') > 0, 'ambiguous:' + RuleIds(Diags));
    CheckEquals(2, Diags.CountOf('GAEB-PRC-009'), 'ambiguous: 01 and the bill:' + RuleIds(Diags));
    Check(not CtgyAt(Award, '01').Totals.Value(gtfTotal).HasValue, 'not the 6.00 of the bid');
    Reset;

    { only an item against a markup item: 01 recomputed (unknown) }
    Request := BillOf(Envelope('83', CountedItem('0010') + CountedItem('0020')));
    Bid := BillOf(Envelope('84', '<MarkupItem ID="M" RNoPart="0010"><IT>2.00</IT></MarkupItem>' +
      PricedItem('0020', '3.00')));
    CtgyAt(Bid, '01').Totals.SetValue(gtfTotal, DecOf('5.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-PRC-001'), 'nothing only in the bid:' + RuleIds(Diags));
    CheckEquals(1, Diags.CountOf('GAEB-PRC-003'), 'item against markup item:' + RuleIds(Diags));
    CheckEquals(2, Diags.CountOf('GAEB-PRC-009'), 'kinds: 01 and the bill:' + RuleIds(Diags));
    Check(not CtgyAt(Award, '01').Totals.Value(gtfTotal).HasValue, 'not the 5.00 of the bid');
    Reset;

    { nested: 01.01.0020 only in the bid; 01.01 and 01 recomputed }
    Request := BillOf(Envelope2('83', CountedItem('0010')));
    Bid := BillOf(Envelope2('84', PricedItem('0010', '10.00') + PricedItem('0020', '5.00')));
    CtgyAt(Bid, '01.01').Totals.SetValue(gtfTotal, DecOf('15.00'));
    CtgyAt(Bid, '01').Totals.SetValue(gtfTotal, DecOf('15.00'));
    { totals the request brings along do not count }
    CtgyAt(Request, '01.01').Totals.SetValue(gtfTotalLSUM, DecOf('77.00'));
    CtgyAt(Request, '01.01').Totals.SetValue(gtfVATAmount, DecOf('7.00'));
    CtgyAt(Request, '01.01').Totals.SyntaxNode.VATPart.Add.VATAmount := DecOf('7.00');
    CtgyAt(Request, '01.01').Totals.SyntaxNode.TotalNetUpComp.UpComp1 := DecOf('3.00');
    Request.Totals.SetValue(gtfTotal, DecOf('77.00'));
    Request.Totals.SyntaxNode.VATPart.Add.VATAmount := DecOf('7.00');
    LotGrp := Request.Document.Award.BoQ.LotGrp.Add;
    LotGrp.LotGrNo := '1';
    LotGrp.Totals.Total := DecOf('77.00');
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(3, Diags.CountOf('GAEB-PRC-009'), 'nested: 01.01, 01 and the bill:' + RuleIds(Diags));
    Check(CtgyAt(Award, '01.01').Totals.Value(gtfTotal).Equals(DecOf('10')), 'Total of 01.01');
    Check(CtgyAt(Award, '01').Totals.Value(gtfTotal).Equals(DecOf('10')), 'Total of 01, not 15');
    Check(Award.Totals.Value(gtfTotal).Equals(DecOf('10')), 'Total of the bill');
    Check(not CtgyAt(Award, '01.01').Totals.Value(gtfTotalLSUM).HasValue, 'no TotalLSUM of the request');
    Check(not CtgyAt(Award, '01.01').Totals.Value(gtfVATAmount).HasValue, 'no VATAmount of the request');
    Check(not CtgyAt(Award, '01.01').Totals.SyntaxNode.HasVATPart, 'no VATPart of the request');
    Check(not CtgyAt(Award, '01.01').Totals.SyntaxNode.HasTotalNetUpComp, 'no TotalNetUpComp of the request');
    Check((Award.Totals.SyntaxNode = nil) or not Award.Totals.SyntaxNode.HasVATPart,
      'no VATPart of the bill of the request');
    CheckEquals(1, Integer(Award.Document.Award.BoQ.LotGrp.Count), 'the lot group stays');
    if Award.Document.Award.BoQ.LotGrp.Count = 1 then
      Check(not Award.Document.Award.BoQ.LotGrp[0].HasTotals, 'no totals of the lot group of the request');
    Reset;

    { a top-level category only in the bid: only the bill is recomputed,
      01 keeps the totals of the bid and counts with TotAfterDisc }
    Request := BillOf(Envelope('83', CountedItem('0010')));
    Bid := BillOf(Envelope('84', PricedItem('0010', '10.00') + '</Itemlist></BoQBody></BoQCtgy>' +
      '<BoQCtgy ID="C3" RNoPart="03"><BoQBody><Itemlist>'));
    CtgyAt(Bid, '01').Totals.SetValue(gtfTotal, DecOf('10.00'));
    CtgyAt(Bid, '01').Totals.SetValue(gtfTotAfterDisc, DecOf('9.00'));
    Bid.Totals.SetValue(gtfTotal, DecOf('99.00'));
    CtgyAt(Request, '01').Totals.SetValue(gtfTotalLSUM, DecOf('77.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-PRC-001'), 'category 03:' + RuleIds(Diags));
    CheckEquals(1, Diags.CountOf('GAEB-PRC-009'), 'only the bill:' + RuleIds(Diags));
    Check(CtgyAt(Award, '01').Totals.Value(gtfTotAfterDisc).Equals(DecOf('9')), 'TotAfterDisc of 01 kept');
    Check(Award.Totals.Value(gtfTotal).Equals(DecOf('9')), 'Total of the bill, not 99 or 77');
    Check(not CtgyAt(Award, '01').Totals.Value(gtfTotalLSUM).HasValue, 'no TotalLSUM of the request');
    Reset;

    { category 02 twice in the request and not in the bid: both get their
      known sum 0 }
    Request := BillOf(Envelope('83', CountedItem('0010') + '</Itemlist></BoQBody></BoQCtgy>' +
      '<BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' +
      '<Item ID="Q2" RNoPart="0010"><Provis>WithoutTotal</Provis><Qty>1</Qty><QU>St</QU></Item>' +
      '</Itemlist></BoQBody></BoQCtgy><BoQCtgy ID="C3" RNoPart="02"><BoQBody><Itemlist>' +
      '<Item ID="Q3" RNoPart="0010"><Provis>WithoutTotal</Provis><Qty>1</Qty><QU>St</QU></Item>'));
    Bid := BillOf(Envelope('84', PricedItem('0010', '100.00')));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(2, Diags.CountOf('GAEB-PRC-009'), 'both ambiguous categories:' + RuleIds(Diags));
    N := 0;
    for I := 0 to Award.NodeCount - 1 do
      if (Award.Nodes(I) is TLandrixGaebCategory) and
        TLandrixGaebCategory(Award.Nodes(I)).Totals.Value(gtfTotal).Equals(DecOf('0')) then
        Inc(N);
    CheckEquals(2, N, 'both categories 02 with Total 0');
    Reset;

    { nothing left out: the bill totals of the bid are copied }
    Request := BillOf(Envelope('83', CountedItem('0010')));
    Bid := BillOf(Envelope('84', PricedItem('0010', '10.00')));
    { not the sum of the items: copied as the bid says, not recomputed }
    Bid.Totals.SetValue(gtfTotal, DecOf('12.00'));
    Request.Totals.SetValue(gtfTotal, DecOf('77.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(0, Diags.CountOf('GAEB-PRC-009'), 'nothing left out:' + RuleIds(Diags));
    Check(Award.Totals.Value(gtfTotal).Equals(DecOf('12')), 'bill total of the bid');
    Reset;

    { 10 % markup on the category; 0030 (50.00) only in the bid: the
      amounts of the markup item (150.00, 15.00) are not taken }
    Request := BillOf(Envelope('83', CountedItem('0010') +
      '<MarkupItem ID="M1" RNoPart="0020"><MarkupType>AllInCat</MarkupType>' + DetailHead + DetailTail +
      '</MarkupItem>'));
    Bid := BillOf(Envelope('84', PricedItem('0010', '100.00') + PricedItem('0030', '50.00') +
      '<MarkupItem ID="M1" RNoPart="0020"><ITMarkup>150.00</ITMarkup><Markup>10.000</Markup>' +
      '<IT>15.00</IT></MarkupItem>'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    Check(TLandrixGaebMarkupItem(NodeAt(Award, '01.0020', False)).MarkupPcnt.Equals(DecOf('10')), 'the rate');
    Check(not TLandrixGaebMarkupItem(NodeAt(Award, '01.0020', False)).ITMarkup.HasValue, 'no ITMarkup');
    Check(not TLandrixGaebMarkupItem(NodeAt(Award, '01.0020', False)).IT.HasValue, 'no IT of the markup');
    CheckEquals(1, Diags.CountOf('GAEB-PRC-004'), 'reported:' + RuleIds(Diags));
    Check(not CtgyAt(Award, '01').Totals.Value(gtfTotal).HasValue, 'not 115.00');
    Reset;

    { 01.0020 only in the bid, a markup item in 02: its amount is not
      taken, so the totals of 02 (with the markup) are not either }
    Request := BillOf(Envelope('83', CountedItem('0010') + '</Itemlist></BoQBody></BoQCtgy>' +
      '<BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' + '<Item ID="Q2" RNoPart="0010"><Qty>1</Qty><QU>St</QU></Item>' +
      '<MarkupItem ID="M2" RNoPart="0020"><MarkupType>AllInCat</MarkupType>' + DetailHead + DetailTail +
      '</MarkupItem>'));
    Bid := BillOf(Envelope('84', PricedItem('0010', '10.00') + PricedItem('0020', '5.00') +
      '</Itemlist></BoQBody></BoQCtgy><BoQCtgy ID="C2" RNoPart="02"><BoQBody><Itemlist>' +
      '<Item ID="P2" RNoPart="0010"><UP>100.00</UP><IT>100.00</IT></Item>' +
      '<MarkupItem ID="M2" RNoPart="0020"><ITMarkup>100.00</ITMarkup><Markup>10.000</Markup>' +
      '<IT>10.00</IT></MarkupItem>'));
    CtgyAt(Bid, '02').Totals.SetValue(gtfTotal, DecOf('110.00'));
    CtgyAt(Bid, '02').Totals.SetValue(gtfTotAfterDisc, DecOf('110.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    CheckEquals(1, Diags.CountOf('GAEB-PRC-001'), 'left out:' + RuleIds(Diags));
    Check(not TLandrixGaebMarkupItem(NodeAt(Award, '02.0020', False)).IT.HasValue, 'no IT of the markup in 02');
    Check(not CtgyAt(Award, '02').Totals.Value(gtfTotal).HasValue, 'no Total of 02');
    Check(not CtgyAt(Award, '02').Totals.Value(gtfTotAfterDisc).HasValue, 'no TotAfterDisc of 02');
    Check(not Award.Totals.Value(gtfTotal).HasValue, 'no Total of the bill, not 120.00');
    CheckEquals(3, Diags.CountOf('GAEB-PRC-009'), '01, 02 and the bill:' + RuleIds(Diags));
    Reset;

    { a request without a bill: no bill, no totals in the award }
    Request := BillOf(LandrixXmlStringToUtf8('<?xml version="1.0" encoding="UTF-8"?>' +
      '<GAEB xmlns="http://www.gaeb.de/GAEB_DA_XML/DA83/3.3"><GAEBInfo><Version>3.3</Version>' +
      '<VersDate>2021-05</VersDate><Date>2026-11-12</Date><ProgSystem>Test</ProgSystem></GAEBInfo>' +
      '<PrjInfo><NamePrj>P</NamePrj></PrjInfo><Award><DP>83</DP></Award></GAEB>'));
    Bid := BillOf(Envelope('84', ''));
    Bid.Remove(CtgyAt(Bid, '01'));
    Bid.Totals.SetValue(gtfTotal, DecOf('10.00'));
    Award := LandrixGaebBuildAward(Request, Bid, Diags);
    Check(not Award.Document.Award.HasBoQ, 'no BoQ created');
    Check(not Award.Totals.Exists, 'no totals');
  finally
    Award.Free;
    Bid.Free;
    Request.Free;
    Diags.Free;
  end;
end;

function GaebToStr(const S: TLandrixGaebString): string;
begin
  Result := LandrixXmlUtf8ToString(LandrixXmlWideToUtf8(S));
end;

function ItemXml(const APart, AIndex: string): string;
begin
  Result := '<Item ID="I' + IntToStr(Length(APart)) + '_' + IntToStr(Length(AIndex)) + Copy(AIndex, Length(AIndex), 1) + '" RNoPart="' + APart + '"';
  if AIndex <> '' then
    Result := Result + ' RNoIndex="' + AIndex + '"';
  Result := Result + '><Qty>1</Qty><QU>St</QU></Item>';
end;

{ Parts and indexes far longer than the schema allows: the keys stay
  short, equal parts still match (numeric ones by value), a part that looks
  like a shortened key does not, and the rules see the parts unchanged. }
procedure TestLongParts;
var
  Request, Bid, Other: TLandrixGaebBillOfQuantities;
  N, M: TLandrixGaebNode;
  Doc: TLandrixGaebXmlGAEB;
  Det: TLandrixGaebDetection;
  Diags: TLandrixGaebDiagnostics;
  Source: TLandrixXmlUtf8;
  Long, Hashed, IndexX, IndexY: TLandrixGaebString;
  I: Integer;
begin
  Long := LandrixXmlUtf8ToWide(RepeatUtf8('A', 100));
  IndexX := LandrixXmlUtf8ToWide(RepeatUtf8('x', 300));
  IndexY := LandrixXmlUtf8ToWide(RepeatUtf8('x', 299) + 'y');
  Request := nil;
  Bid := nil;
  Other := nil;
  Doc := nil;
  Diags := TLandrixGaebDiagnostics.Create;
  try
    Request := BillOf(Envelope('83', ItemXml(StringOfChar('0', 70) + '10', '') + ItemXml(GaebToStr(Long), '') +
      ItemXml('0020', GaebToStr(IndexX)) + ItemXml('0020', GaebToStr(IndexY))));
    Bid := BillOf(Envelope('84', ItemXml('0010', '') + ItemXml(GaebToStr(Long), '')));
    for I := 0 to Request.NodeCount - 1 do
      Check(Length(Request.Nodes(I).OZKey) <= 258, 'bounded key ' + IntToStr(I));
    Check(Request.FindItem('01.0010', '', N) = gfrFound, 'leading zeros by value');
    Check(Bid.FindItem('01.0010', '', M) = gfrFound, 'the item of the bid');
    CheckEqualsGaebStr(N.OZKey, M.OZKey, 'numeric parts match by value');
    Check(Request.FindItem('01.' + Long, '', N) = gfrFound, 'the long part is found as it is');
    Check(Bid.FindItem('01.' + Long, '', M) = gfrFound, 'the long part of the bid');
    CheckEqualsGaebStr(N.OZKey, M.OZKey, 'equal long parts match');
    CheckEqualsGaebStr(Long, Copy(N.OZ, 4, MaxInt), 'the OZ keeps the part');
    Check(Request.FindItem('01.0020', IndexX, N) = gfrFound, 'long index found');
    Check(Request.FindItem('01.0020', IndexY, M) = gfrFound, 'other long index found');
    Check(N <> M, 'two items');
    Check(N.OZKey <> M.OZKey, 'different long indexes give different keys');
    { the shortened form of the long part, written as a part }
    Check(Request.FindItem('01.' + Long, '', N) = gfrFound, 'long part');
    Hashed := Copy(N.OZKey, 5, MaxInt);
    CheckEquals(65, Length(Hashed), 'shortened part');
    Other := BillOf(Envelope('84', ItemXml(GaebToStr(Hashed), '')));
    Check(Other.FindItem('01.' + Hashed, '', M) = gfrFound, 'the literal part is found');
    Check(N.OZKey <> M.OZKey, 'a literal part is no shortened part');
    Other.Free;
    Other := nil;
    { a short part with '.' and '~' is found by its OZ as before }
    Other := BillOf(Envelope('84', ItemXml('A.~', '')));
    Check(Other.FindItem(Other.AllItems[0].OZ, '', M) = gfrFound, 'a short part with a tilde');
    { GAEB-BR-OZ-006 on the part as it is }
    Source := Envelope('83', ItemXml(StringOfChar('0', 65), ''));
    Doc := LandrixGaebXmlReadBuffer(Pointer(Source), Integer(Length(Source)), nil, Det);
    LandrixGaebCheckRules(Doc, Det.Target, Diags);
    Check(Diags.CountOf('GAEB-BR-OZ-006') > 0, 'a long part of zeros only:' + RuleIds(Diags));
  finally
    Doc.Free;
    Other.Free;
    Bid.Free;
    Request.Free;
    Diags.Free;
  end;
end;

procedure Register;
begin
  RegisterTest('Process.Chain', TestChain);
  RegisterTest('Process.Matching', TestMatching);
  RegisterTest('Process.Totals', TestTotals);
  RegisterTest('Process.BuildAward', TestBuildAward);
  RegisterTest('Process.BuildAwardDetails', TestBuildAwardDetails);
  RegisterTest('Process.TotalsAndNumbers', TestTotalsAndNumbers);
  RegisterTest('Process.AwardTotals', TestAwardTotals);
  RegisterTest('Process.FillWithoutBill', TestFillWithoutBill);
  RegisterTest('Process.LongParts', TestLongParts);
end;

end.
