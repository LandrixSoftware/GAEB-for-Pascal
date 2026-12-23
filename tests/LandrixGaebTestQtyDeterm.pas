{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Tests of LandrixGaebQtyDeterm, the facade over the quantity determination:
  the synthetic X31 and DA11 files, records built here matched against a
  synthetic bill of quantities, and the local corpus (skipped when missing;
  counts only, never values). }

unit LandrixGaebTestQtyDeterm;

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
  LandrixGaebBoQ,
  LandrixGaebQtyDeterm,
  LandrixGaebTestFramework;

const
  CRLF = #13#10;

function Pad(const S: AnsiString; ALength: Integer): AnsiString;
begin
  Result := S;
  while Length(Result) < ALength do
    Result := Result + ' ';
end;

{ Record 00 of edition 2009 with the OZ mask AMask. }
function R00(const AMask: AnsiString): AnsiString;
begin
  Result := '00' + Pad('ORDER', 8) + '23.003' + '2009' + Pad('Heading', 51) + Pad(AMask, 9) + CRLF;
end;

{ Record 11 with the OZ AOZ (nine columns) and the columns 12 to 80. }
function R11(const AOZ, ARest: AnsiString): AnsiString;
begin
  Result := '11' + Pad(AOZ, 9) + Pad(ARest, 69) + CRLF;
end;

function DataFile(const AFolder, AName: string): string;
begin
  Result := RepositoryRoot + 'tests' + PathDelim + 'data' + PathDelim + AFolder + PathDelim + AName;
end;

function LoadSource(const ASource: AnsiString; ADiags: TLandrixGaebDiagnostics): TLandrixGaebQuantityDetermination;
var
  Stream: TMemoryStream;
begin
  Stream := TMemoryStream.Create;
  try
    Stream.WriteBuffer(Pointer(ASource)^, Length(ASource));
    Stream.Position := 0;
    Result := TLandrixGaebQuantityDetermination.LoadFromStream(Stream, ADiags, 0);
  finally
    Stream.Free;
  end;
end;

{ ---- an X31 file ---- }

procedure TestXml;
var
  QD, QD2: TLandrixGaebQuantityDetermination;
  Item, Found: TLandrixGaebTakeoffItem;
  Qty: TLandrixGaebDecimal;
  Stream: TMemoryStream;
  Raised: Boolean;
begin
  QD := TLandrixGaebQuantityDetermination.LoadFromFile(DataFile('coverage', '3.3-2021-05-31-full-01.x31'), nil, 0);
  QD2 := nil;
  Stream := TMemoryStream.Create;
  try
    Check(QD.Source.Format = gfXml, 'loaded from XML');
    Check((QD.Target.Version = gv33) and (QD.Target.Edition = ge2021_05) and (QD.Target.Phase = gp31),
      'target of the file');
    Check((QD.OutputTarget.Edition = ge2021_05) and (QD.OutputTarget.Phase = gp31), 'written as read');
    Check(QD.Date <> '', 'the file has a date');
    CheckEquals(1, QD.ItemCount, 'one item');
    Item := QD[0];
    CheckEqualsGaebStr('1.1', Item.OZ, 'OZ from the RNoPart of category and item');
    CheckEqualsGaebStr('A', Item.RNoIndex, 'index');
    Check(Item.SyntaxNode = QD.Document.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0],
      'the item of the syntax model');
    Check(Item.HasQty, 'the item has a quantity');
    Qty := Item.Qty;
    CheckEqualsStr('1.111', LandrixXmlUtf8ToString(Qty.Text), 'quantity of the document');
    CheckEquals(1, Item.RowCount, 'one row');
    CheckEquals(80, Integer(Length(Item.RawRows[0])), 'the raw row has 80 characters');
    CheckEquals(69, Integer(Length(Item.Rows[0])), 'the row has 69 characters');
    CheckEqualsGaebStr(Copy(Item.RawRows[0], 12, 69), Item.Rows[0], 'the row is the raw row from character 12');
    Raised := False;
    try
      Item.Rows[1];
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, 'a row that does not exist raises');
    Check(QD.FindItem('1.1', 'A', Found) = gfrFound, 'found by OZ and index');
    Check(Found = Item, 'the item found');
    Check(QD.FindItem('01.0001', 'A', Found) = gfrFound, 'parts of digits compare by value');
    Check(QD.FindItem('1.1', '', Found) = gfrNotFound, 'the index is part of the key');
    Check(Found = nil, 'nothing found');
    Check(QD.FindItem('1.2', 'A', Found) = gfrNotFound, 'another OZ');
    { saving and loading again }
    QD.Date := '2026-12-23';
    QD.ProjectDescription := 'Project';
    QD.SaveToStream(Stream, nil);
    Stream.Position := 0;
    QD2 := TLandrixGaebQuantityDetermination.LoadFromStream(Stream, nil, 0);
    CheckEqualsGaebStr('2026-12-23', QD2.Date, 'the date is written');
    CheckEqualsGaebStr('Project', QD2.ProjectDescription, 'ProjDescr is written');
    CheckEqualsGaebStr(QD.MethodDescription, QD2.MethodDescription, 'MethodDescription');
    CheckEqualsGaebStr(QD.OrderDescription, QD2.OrderDescription, 'OrdDescr');
    CheckEqualsGaebStr(QD.RefBoQName, QD2.RefBoQName, 'RefBoQName');
    CheckEquals(1, QD2.ItemCount, 'one item again');
    CheckEqualsGaebStr(Item.OZKey, QD2[0].OZKey, 'the same key');
    CheckEqualsGaebStr(Item.RawRows[0], QD2[0].RawRows[0], 'the same row');
    { Refresh follows a change of the structure }
    QD.Document.QtyDeterm.BoQ.BoQBody.BoQCtgy[0].BoQBody.Itemlist.Item[0].RNoPart := '7';
    QD.Refresh;
    CheckEqualsGaebStr('1.7', QD[0].OZ, 'the OZ after Refresh');
    Check(QD.FindItem('1.7', 'A', Found) = gfrFound, 'found by the new OZ');
  finally
    Stream.Free;
    QD2.Free;
    QD.Free;
  end;
end;

{ ---- targets and other input ---- }

procedure TestTargets;
var
  QD: TLandrixGaebQuantityDetermination;
  Doc: TLandrixGaebXmlGAEBQD;
  Stream: TMemoryStream;
  Raised: Boolean;
begin
  { 3.3 edition 2019-11 is read only: it is written as edition 2021-05 }
  QD := TLandrixGaebQuantityDetermination.LoadFromFile(DataFile('coverage', '3.3-2019-11-31-full-01.x31'), nil, 0);
  Stream := TMemoryStream.Create;
  try
    Check(QD.Target.Edition = ge2019_11, 'read as edition 2019-11');
    Check((QD.OutputTarget.Version = gv33) and (QD.OutputTarget.Edition = ge2021_05) and
      (QD.OutputTarget.Phase = gp31), 'written as edition 2021-05');
    QD.SaveToStream(Stream, nil);
    Check(Stream.Size > 0, 'saved');
  finally
    Stream.Free;
    QD.Free;
  end;
  QD := TLandrixGaebQuantityDetermination.LoadFromFile(DataFile('coverage', '3.4-2026-09-31-minimal.x31'), nil, 0);
  try
    Check((QD.OutputTarget.Version = QD.Target.Version) and (QD.OutputTarget.Edition = QD.Target.Edition),
      'a written target stays');
    CheckEquals(0, QD.ItemCount, 'the minimal file has no item');
  finally
    QD.Free;
  end;
  { a bill of quantities is no quantity determination }
  Raised := False;
  try
    QD := TLandrixGaebQuantityDetermination.LoadFromFile(DataFile('process', 'request.x83'), nil, 0);
    QD.Free;
  except
    on ELandrixGaebError do
      Raised := True;
  end;
  Check(Raised, 'a bill of quantities is rejected');
  { a document of the caller }
  Doc := TLandrixGaebXmlGAEBQD.Create;
  try
    QD := TLandrixGaebQuantityDetermination.Create(Doc, LandrixGaebTarget(gv33, ge2021_05, gp31), False);
    try
      Check(QD.Source.Format = gfUnknown, 'not loaded');
      CheckEquals(0, QD.ItemCount, 'an empty document has no item');
      CheckEqualsGaebStr('', QD.Date, 'no date');
      CheckEqualsGaebStr('', QD.MethodDescription, 'no method');
      QD.Date := '2026-12-23';
      CheckEqualsGaebStr('2026-12-23', Doc.GAEBInfo.Date, 'the date is set in the document');
    finally
      QD.Free;
    end;
  finally
    Doc.Free;
  end;
end;

{ ---- DA11 and the bill of quantities ---- }

procedure TestDA11;
var
  QD: TLandrixGaebQuantityDetermination;
  Diags: TLandrixGaebDiagnostics;
  Item: TLandrixGaebTakeoffItem;
  Lines: TStringList;
  Stream: TMemoryStream;
  Raised: Boolean;
begin
  Diags := TLandrixGaebDiagnostics.Create;
  Lines := TStringList.Create;
  Stream := TMemoryStream.Create;
  QD := nil;
  try
    QD := TLandrixGaebQuantityDetermination.LoadFromFile(DataFile('legacy-formats', 'takeoff.d11'), Diags, 0);
    Check(QD.Source.Format = gfDA11, 'loaded from DA11');
    CheckEqualsStr('2009', QD.Source.SourceVersion, 'edition of the REB-VB');
    CheckEquals(1, Diags.CountOf('GAEB-D11-001'), 'the missing date is reported');
    Check((QD.Target.Version = gv33) and (QD.Target.Edition = ge2021_05) and (QD.Target.Phase = gp31),
      'target 3.3/2021-05 X31');
    CheckEqualsGaebStr('', QD.Date, 'DA11 has no date');
    CheckEqualsGaebStr('REB23003-2009', QD.MethodDescription, 'MethodDescription');
    CheckEqualsGaebStr('A-4711', QD.OrderDescription, 'OrdDescr');
    CheckEqualsGaebStr('Synthetic take-off, section 1', QD.ProjectDescription, 'ProjDescr');
    CheckEquals(4, QD.ItemCount, 'four items');
    CheckEqualsGaebStr('01.01.0010', QD[0].OZ, 'first OZ');
    CheckEqualsGaebStr('01.01.0020', QD[1].OZ, 'second OZ');
    CheckEqualsGaebStr('01.02.0010', QD[2].OZ, 'third OZ');
    CheckEqualsGaebStr('02.01.0010', QD[3].OZ, 'fourth OZ');
    CheckEqualsGaebStr('A', QD[3].RNoIndex, 'index of the fourth');
    Check(not QD[0].HasQty, 'DA11 carries no quantity');
    Check(not QD[0].Qty.HasValue, 'the quantity has no value');
    CheckEquals(2, QD[0].RowCount, 'two rows of the first item');
    Lines.LoadFromFile(DataFile('legacy-formats', 'takeoff.d11'));
    CheckEqualsStr(Copy(Lines[1], 12, 69), string(QD[0].Rows[0]), 'columns 12 to 80 as in the file');
    CheckEqualsStr(Copy(Lines[2], 12, 69), string(QD[0].Rows[1]), 'the second row');
    Check(QD.FindItem('1.1.10', '', Item) = gfrFound, 'found without the leading zeros');
    Check(Item = QD[0], 'the first item');
    Check(QD.FindItem('02.01.0010', 'A', Item) = gfrFound, 'found with the index');
    Check(QD.FindItem('02.01.0010', '', Item) = gfrNotFound, 'not found without the index');
    { without a date the schema check of the writer refuses the document }
    Raised := False;
    try
      QD.SaveToStream(Stream, nil);
    except
      on ELandrixGaebError do
        Raised := True;
    end;
    Check(Raised, 'saving without a date raises');
    QD.Date := '2026-12-23';
    Stream.Clear;
    QD.SaveToStream(Stream, nil);
    Stream.Position := 0;
    QD.Free;
    QD := nil;
    QD := TLandrixGaebQuantityDetermination.LoadFromStream(Stream, nil, 0);
    Check(QD.Source.Format = gfXml, 'loaded again from XML');
    CheckEquals(4, QD.ItemCount, 'four items again');
    CheckEqualsGaebStr('02.01.0010', QD[3].OZ, 'the OZ survives');
  finally
    QD.Free;
    Stream.Free;
    Lines.Free;
    Diags.Free;
  end;
end;

procedure TestBill;
var
  QD: TLandrixGaebQuantityDetermination;
  Bill: TLandrixGaebBillOfQuantities;
  Item: TLandrixGaebTakeoffItem;
  Node, Other: TLandrixGaebNode;
  S: AnsiString;
  I, Matched: Integer;
begin
  { the bill has 01.0010, 01.0020, 01.0030, 02.0010 and 02.0020 }
  S := R00('11PPPP000') + R11('01  10', 'row 1') + R11('01  20', 'row 2') + R11(' 1  10', 'row 3') +
    R11('02  20', 'row 4') + R11('03  10', 'row 5');
  QD := LoadSource(S, nil);
  Bill := TLandrixGaebBillOfQuantities.LoadFromFile(DataFile('process', 'request.x83'), nil, 0);
  try
    CheckEquals(4, QD.ItemCount, 'four items');
    Matched := 0;
    for I := 0 to QD.ItemCount - 1 do
      if QD[I].FindInBill(Bill, Node) = gfrFound then
      begin
        Inc(Matched);
        CheckEqualsGaebStr(QD[I].OZKey, Node.OZKey, 'the keys of both sides are equal');
        CheckEqualsGaebStr(QD[I].OZ, Node.OZ, 'the OZ of both sides are equal');
        Check(QD.FindItemOf(Node, Item) = gfrFound, 'and back from the bill');
        Check(Item = QD[I], 'the same item');
      end;
    CheckEquals(3, Matched, 'three items are in the bill');
    Check(QD[3].FindInBill(Bill, Node) = gfrNotFound, '03.0010 is not in the bill');
    Check(Node = nil, 'no node');
    { from the bill: the rows of an item }
    Check(Bill.FindItem('01.0010', '', Node) = gfrFound, 'the item of the bill');
    Check(QD.FindItemOf(Node, Item) = gfrFound, 'its rows');
    CheckEquals(2, Item.RowCount, 'two rows, written with zeros and with a blank');
    Check(Bill.FindItem('01.0030', '', Node) = gfrFound, 'an item without take-off');
    Check(QD.FindItemOf(Node, Item) = gfrNotFound, 'has no rows');
    Check(Item = nil, 'no item');
    Other := Node.Parent;
    Check(QD.FindItemOf(Other, Item) = gfrNotFound, 'a category is no item');
    Check(QD.FindItemOf(nil, Item) = gfrNotFound, 'nil is no item');
  finally
    Bill.Free;
    QD.Free;
  end;
end;

{ ---- local corpus ---- }

var
  LocalFiles, LocalLoaded, LocalItems, LocalRows, LocalFound: Integer;

procedure WalkLocal(const ADir: string);
var
  SR: TSearchRec;
  QD: TLandrixGaebQuantityDetermination;
  Det: TLandrixGaebDetection;
  Item: TLandrixGaebTakeoffItem;
  I: Integer;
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
        Det := LandrixGaebDetectFile(ADir + SR.Name, nil, 0);
        if not ((Det.Format = gfDA11) or ((Det.Format = gfXml) and (Det.Target.Phase = gp31))) then
          Continue;
        Inc(LocalFiles);
        QD := TLandrixGaebQuantityDetermination.LoadFromFile(ADir + SR.Name, nil, 0);
        try
          Inc(LocalLoaded);
          Inc(LocalItems, QD.ItemCount);
          for I := 0 to QD.ItemCount - 1 do
          begin
            Inc(LocalRows, QD[I].RowCount);
            if (QD.FindItem(QD[I].OZ, QD[I].RNoIndex, Item) = gfrFound) and (Item = QD[I]) then
              Inc(LocalFound);
          end;
        finally
          QD.Free;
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
  LocalLoaded := 0;
  LocalItems := 0;
  LocalRows := 0;
  LocalFound := 0;
  WalkLocal(LocalDataDir);
  LocalSummary('  Local.QtyDeterm: ' + IntToStr(LocalFiles) + ' file(s), ' + IntToStr(LocalLoaded) +
    ' loaded (' + IntToStr(LocalItems) + ' items, ' + IntToStr(LocalRows) + ' rows), ' + IntToStr(LocalFound) +
    ' item(s) found by their OZ');
  CheckEquals(LocalFiles, LocalLoaded, 'every local quantity determination is loaded');
  CheckEquals(LocalItems, LocalFound, 'every item is found by its OZ');
end;

procedure Register;
begin
  RegisterTest('QtyDeterm.Xml', TestXml);
  RegisterTest('QtyDeterm.Targets', TestTargets);
  RegisterTest('QtyDeterm.DA11', TestDA11);
  RegisterTest('QtyDeterm.Bill', TestBill);
  RegisterTest('Local.QtyDeterm', TestLocal);
end;

end.
