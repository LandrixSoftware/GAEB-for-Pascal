{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Business facade of the quantity determination (GAEB DA XML exchange
  phase 31, and DA11 of REB-VB 23.003 read into the same model): the items
  in document order with their OZ and their take-off rows, the header
  fields, and the way to the items of a bill of quantities. The rows are
  text: they are not evaluated. Since 1.7.0.

  DE: Fachliche Fassade der Mengenermittlung (GAEB DA XML Austauschphase
  31, und DA11 nach REB-VB 23.003, in dasselbe Modell gelesen): die
  Positionen in Dokumentreihenfolge mit ihrer OZ und ihren Aufmasszeilen,
  die Kopffelder und der Weg zu den Positionen eines
  Leistungsverzeichnisses. Die Zeilen sind Text: sie werden nicht
  ausgerechnet. Seit 1.7.0. }

{ API: stable. Covered by semantic versioning from release 1.7 on.
  DE: API stabil, ab Release 1.7 von der semantischen Versionierung
  abgedeckt. }

unit LandrixGaebQtyDeterm;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  Contnrs,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebDetect,
  LandrixGaebXmlModel,
  LandrixGaebXmlWriter,
  LandrixGaebDA11Reader,
  LandrixGaebBoQ;

type
  TLandrixGaebQuantityDetermination = class;

  { An item of the quantity determination with its take-off rows. A view on
    the document: it is owned by the quantity determination and valid until
    its Refresh or end.
    DE: Eine Position der Mengenermittlung mit ihren Aufmasszeilen. Eine
    Sicht auf das Dokument: sie gehoert der Mengenermittlung und gilt bis zu
    deren Refresh oder Ende. }
  TLandrixGaebTakeoffItem = class(TObject)
  private
    FOwner: TLandrixGaebQuantityDetermination;
    FNode: TLandrixGaebXmlItemQD;
    FOZ: TLandrixGaebString;
    FKey: TLandrixGaebString;
    function GetOZKey: TLandrixGaebString;
    function GetRNoIndex: TLandrixGaebString;
    function GetRowCount: Integer;
    function GetRows(Index: Integer): TLandrixGaebString;
    function GetRawRows(Index: Integer): TLandrixGaebString;
    function GetHasQty: Boolean;
    function GetQty: TLandrixGaebDecimal;
  public
    { The OZ: the RNoPart of the categories above and of the item, joined
      with '.', as TLandrixGaebNode.OZ of a bill of quantities.
      DE: Die OZ: die RNoPart der Bereiche darueber und der Position, mit
      '.' verbunden, wie TLandrixGaebNode.OZ eines LV. }
    property OZ: TLandrixGaebString read FOZ;
    { Key of OZ and index, equal to TLandrixGaebNode.OZKey of the item with
      the same OZ in a bill of quantities (parts of digits only compare by
      value: '0010' and '10' are the same).
      DE: Schluessel aus OZ und Index, gleich TLandrixGaebNode.OZKey der
      Position mit derselben OZ in einem LV (Teile nur aus Ziffern zaehlen
      nach ihrem Wert: '0010' und '10' sind gleich). }
    property OZKey: TLandrixGaebString read GetOZKey;
    { Attribute RNoIndex, '' if absent. DE: Attribut RNoIndex, '' wenn es
      fehlt. }
    property RNoIndex: TLandrixGaebString read GetRNoIndex;
    { Number of take-off rows (QtyDeterm/QDetermItem). DE: Anzahl der
      Aufmasszeilen (QtyDeterm/QDetermItem). }
    property RowCount: Integer read GetRowCount;
    { Take-off row Index (from 0) without the eleven leading blanks:
      characters 12 to 80 of QTakeoff/@Row, the columns 12 to 80 of a
      record of REB-VB 23.003.
      DE: Aufmasszeile Index (ab 0) ohne die elf fuehrenden Leerzeichen:
      Zeichen 12 bis 80 von QTakeoff/@Row, die Spalten 12 bis 80 eines
      Satzes der REB-VB 23.003. }
    property Rows[Index: Integer]: TLandrixGaebString read GetRows;
    { QTakeoff/@Row of row Index as it stands in the document (80
      characters in a valid document).
      DE: QTakeoff/@Row der Zeile Index, wie es im Dokument steht (80
      Zeichen in einem gueltigen Dokument). }
    property RawRows[Index: Integer]: TLandrixGaebString read GetRawRows;
    { True if the item carries a quantity (QtyDeterm/Qty). DE: True, wenn
      die Position eine Menge traegt (QtyDeterm/Qty). }
    property HasQty: Boolean read GetHasQty;
    { The quantity of the item (QtyDeterm/Qty, three decimals); without
      value if absent. It is the value of the document: the library does
      not compute it from the rows.
      DE: Die Menge der Position (QtyDeterm/Qty, drei Nachkommastellen);
      ohne Wert, wenn sie fehlt. Es ist der Wert des Dokuments: die
      Bibliothek berechnet ihn nicht aus den Zeilen. }
    property Qty: TLandrixGaebDecimal read GetQty;
    { The item of the syntax model (not owned). DE: Die Position des
      Syntaxmodells (nicht im Besitz). }
    property SyntaxNode: TLandrixGaebXmlItemQD read FNode;
    { The item of ABill with the same OZ and index
      (TLandrixGaebBillOfQuantities.FindItem): gfrFound with ANode,
      gfrNotFound, or gfrAmbiguous when the bill has several.
      DE: Die Position von ABill mit derselben OZ und demselben Index
      (TLandrixGaebBillOfQuantities.FindItem): gfrFound mit ANode,
      gfrNotFound oder gfrAmbiguous, wenn das LV mehrere hat. }
    function FindInBill(ABill: TLandrixGaebBillOfQuantities; out ANode: TLandrixGaebNode): TLandrixGaebFindResult;
  end;

  { A quantity determination: a document of the syntax model
    (TLandrixGaebXmlGAEBQD) with its items as a flat list.
    DE: Eine Mengenermittlung: ein Dokument des Syntaxmodells
    (TLandrixGaebXmlGAEBQD) mit seinen Positionen als flache Liste. }
  TLandrixGaebQuantityDetermination = class(TObject)
  private
    FDocument: TLandrixGaebXmlGAEBQD;
    FOwnsDocument: Boolean;
    FTarget: TLandrixGaebTarget;
    FOutputTarget: TLandrixGaebTarget;
    FWriteOptions: TLandrixGaebXmlWriteOptions;
    FSource: TLandrixGaebDetection;
    FItems: TObjectList;
    procedure Walk(ABody: TLandrixGaebXmlBoQBodyQD; const AOZ, AKey: TLandrixGaebString; ADepth: Integer);
    function GetItemCount: Integer;
    function GetItems(Index: Integer): TLandrixGaebTakeoffItem;
    function GetDate: TLandrixGaebString;
    procedure SetDate(const AValue: TLandrixGaebString);
    function GetMethodDescription: TLandrixGaebString;
    procedure SetMethodDescription(const AValue: TLandrixGaebString);
    function GetOrderDescription: TLandrixGaebString;
    procedure SetOrderDescription(const AValue: TLandrixGaebString);
    function GetProjectDescription: TLandrixGaebString;
    procedure SetProjectDescription(const AValue: TLandrixGaebString);
    function GetRefBoQName: TLandrixGaebString;
    procedure SetRefBoQName(const AValue: TLandrixGaebString);
  public
    { A quantity determination over ADocument, read or built for ATarget
      (phase 31). With AOwnsDocument the document is freed with it.
      OutputTarget starts as ATarget, or as GAEB DA XML 3.3 edition
      2021-05 when ATarget is read but not written (3.3 edition 2019-11).
      DE: Eine Mengenermittlung ueber ADocument, gelesen oder gebaut fuer
      ATarget (Phase 31). Mit AOwnsDocument wird das Dokument mit ihr
      freigegeben. OutputTarget beginnt als ATarget, oder als GAEB DA XML
      3.3 Ausgabe 2021-05, wenn ATarget gelesen, aber nicht geschrieben
      wird (3.3 Ausgabe 2019-11). }
    constructor Create(ADocument: TLandrixGaebXmlGAEBQD; const ATarget: TLandrixGaebTarget;
      AOwnsDocument: Boolean);
    { Frees the item views and, if owned, the document.
      DE: Gibt die Positionssichten und, wenn im Besitz, das Dokument frei. }
    destructor Destroy; override;
    { Loads a quantity determination: GAEB DA XML of phase 31
      (LandrixGaebXmlReadQDFile) or DA11 (LandrixGaebDA11ReadFile with the
      default options), told apart by the content. AMaxSize <= 0 means
      LandrixGaebDefaultMaxSize. ADiagnostics may be nil. Raises
      ELandrixGaebError for any other input (also a bill of quantities)
      and what the readers raise.
      DE: Laedt eine Mengenermittlung: GAEB DA XML der Phase 31
      (LandrixGaebXmlReadQDFile) oder DA11 (LandrixGaebDA11ReadFile mit den
      Standardoptionen), am Inhalt unterschieden. AMaxSize <= 0 bedeutet
      LandrixGaebDefaultMaxSize. ADiagnostics darf nil sein. Loest
      ELandrixGaebError aus fuer jede andere Eingabe (auch ein LV) und was
      die Leser ausloesen. }
    class function LoadFromFile(const AFileName: string; ADiagnostics: TLandrixGaebDiagnostics;
      AMaxSize: Int64): TLandrixGaebQuantityDetermination;
    { As LoadFromFile, from the position of AStream to its end; AStream
      must know its Size (a seekable stream) and is left at its end.
      DE: Wie LoadFromFile, ab der Position von AStream bis zu seinem Ende;
      AStream muss seine Groesse kennen (ein positionierbarer Stream) und
      steht danach an seinem Ende. }
    class function LoadFromStream(AStream: TStream; ADiagnostics: TLandrixGaebDiagnostics;
      AMaxSize: Int64): TLandrixGaebQuantityDetermination;
    { Loads a DA11 file with AOptions (character set, size limit), see
      LandrixGaebDA11ReadFile. GAEBInfo/Date stays missing: set Date before
      saving.
      DE: Laedt eine DA11-Datei mit AOptions (Zeichensatz, Groessengrenze),
      siehe LandrixGaebDA11ReadFile. GAEBInfo/Date bleibt fehlend: Date vor
      dem Speichern setzen. }
    class function LoadFromDA11File(const AFileName: string; const AOptions: TLandrixGaebDA11ReadOptions;
      ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebQuantityDetermination;
    { As LoadFromDA11File for a stream, see LandrixGaebDA11ReadStream.
      DE: Wie LoadFromDA11File fuer einen Stream, siehe
      LandrixGaebDA11ReadStream. }
    class function LoadFromDA11Stream(AStream: TStream; const AOptions: TLandrixGaebDA11ReadOptions;
      ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebQuantityDetermination;
    { Writes the document as GAEB DA XML for OutputTarget with WriteOptions
      (LandrixGaebXmlWriteQDFile): by default checked against the schema,
      raising ELandrixGaebError for what the target does not allow. The
      document is written as it is; nothing is converted.
      DE: Schreibt das Dokument als GAEB DA XML fuer OutputTarget mit
      WriteOptions (LandrixGaebXmlWriteQDFile): im Standard gegen das
      Schema geprueft, mit ELandrixGaebError fuer das, was das Ziel nicht
      erlaubt. Das Dokument wird geschrieben, wie es ist; es wird nichts
      konvertiert. }
    procedure SaveToFile(const AFileName: string; ADiagnostics: TLandrixGaebDiagnostics);
    { As SaveToFile, written to AStream at its position
      (LandrixGaebXmlWriteQDStream).
      DE: Wie SaveToFile, nach AStream an dessen Position geschrieben
      (LandrixGaebXmlWriteQDStream). }
    procedure SaveToStream(AStream: TStream; ADiagnostics: TLandrixGaebDiagnostics);
    { Builds the items again after the structure of Document was changed
      (categories or items added or removed, RNoPart or RNoIndex changed).
      Frees the item views handed out before.
      DE: Baut die Positionen neu auf, nachdem die Struktur von Document
      geaendert wurde (Bereiche oder Positionen ergaenzt oder entfernt,
      RNoPart oder RNoIndex geaendert). Gibt die vorher ausgegebenen
      Positionssichten frei. }
    procedure Refresh;
    { The item with the OZ AOZ (parts joined with '.') and the index
      ARNoIndex ('' for none), compared by key as in a bill of quantities:
      gfrFound with AItem, gfrNotFound, or gfrAmbiguous with the first one
      when several items have it.
      DE: Die Position mit der OZ AOZ (Teile mit '.' verbunden) und dem
      Index ARNoIndex ('' fuer keinen), ueber den Schluessel verglichen wie
      in einem LV: gfrFound mit AItem, gfrNotFound oder gfrAmbiguous mit
      der ersten, wenn mehrere Positionen sie haben. }
    function FindItem(const AOZ, ARNoIndex: TLandrixGaebString;
      out AItem: TLandrixGaebTakeoffItem): TLandrixGaebFindResult;
    { The item for an item of a bill of quantities, by OZKey: the take-off
      rows of that item. Results as FindItem; gfrNotFound for a node that
      is no item.
      DE: Die Position zu einer Position eines LV, ueber OZKey: die
      Aufmasszeilen dieser Position. Ergebnisse wie FindItem; gfrNotFound
      fuer einen Knoten, der keine Position ist. }
    function FindItemOf(ANode: TLandrixGaebNode; out AItem: TLandrixGaebTakeoffItem): TLandrixGaebFindResult;
    { The document (owned if the quantity determination was loaded or
      created with AOwnsDocument). DE: Das Dokument (im Besitz, wenn die
      Mengenermittlung geladen oder mit AOwnsDocument angelegt wurde). }
    property Document: TLandrixGaebXmlGAEBQD read FDocument;
    { The target the document was read or built for. DE: Das Ziel, fuer das
      das Dokument gelesen oder gebaut wurde. }
    property Target: TLandrixGaebTarget read FTarget;
    { The target SaveToFile and SaveToStream write for.
      DE: Das Ziel, fuer das SaveToFile und SaveToStream schreiben. }
    property OutputTarget: TLandrixGaebTarget read FOutputTarget write FOutputTarget;
    { The options of SaveToFile and SaveToStream (default
      LandrixGaebXmlDefaultWriteOptions). DE: Die Optionen von SaveToFile
      und SaveToStream (Standard LandrixGaebXmlDefaultWriteOptions). }
    property WriteOptions: TLandrixGaebXmlWriteOptions read FWriteOptions write FWriteOptions;
    { The detection of the input the quantity determination was loaded
      from: Format gfXml with its target, or gfDA11 with the edition of the
      REB-VB in SourceVersion. Made with Create: Format gfUnknown.
      DE: Die Erkennung der Eingabe, aus der die Mengenermittlung geladen
      wurde: Format gfXml mit seinem Ziel, oder gfDA11 mit der Ausgabe der
      REB-VB in SourceVersion. Mit Create angelegt: Format gfUnknown. }
    property Source: TLandrixGaebDetection read FSource;
    { Date of the file (GAEBInfo/Date, YYYY-MM-DD), required by the schema;
      '' after loading DA11, which has none.
      DE: Datum der Datei (GAEBInfo/Date, JJJJ-MM-TT), vom Schema verlangt;
      '' nach dem Laden von DA11, das keines hat. }
    property Date: TLandrixGaebString read GetDate write SetDate;
    { The REB-VB the rows follow (QtyDetermInfo/MethodDescription):
      'REB23003-1979' or 'REB23003-2009'.
      DE: Die REB-VB, der die Zeilen folgen
      (QtyDetermInfo/MethodDescription): 'REB23003-1979' oder
      'REB23003-2009'. }
    property MethodDescription: TLandrixGaebString read GetMethodDescription write SetMethodDescription;
    { Description of the order (QtyDetermInfo/OrdDescr). DE: Bezeichnung
      des Auftrags (QtyDetermInfo/OrdDescr). }
    property OrderDescription: TLandrixGaebString read GetOrderDescription write SetOrderDescription;
    { Description of the project (QtyDetermInfo/ProjDescr). DE: Bezeichnung
      der Baumassnahme (QtyDetermInfo/ProjDescr). }
    property ProjectDescription: TLandrixGaebString read GetProjectDescription write SetProjectDescription;
    { Name of the bill of quantities the document refers to
      (BoQ/RefBoQName). DE: Name des LV, auf das sich das Dokument bezieht
      (BoQ/RefBoQName). }
    property RefBoQName: TLandrixGaebString read GetRefBoQName write SetRefBoQName;
    { Number of items. DE: Anzahl der Positionen. }
    property ItemCount: Integer read GetItemCount;
    { The items in document order, from 0; also items without rows.
      DE: Die Positionen in Dokumentreihenfolge, ab 0; auch Positionen ohne
      Zeilen. }
    property Items[Index: Integer]: TLandrixGaebTakeoffItem read GetItems; default;
  end;

implementation

uses
  LandrixGaebXmlReader,
  LandrixGaebBoQTree;

const
  { QTakeoff/@Row: characters 1 to 11 are blanks, the row follows }
  RowStart = 12;
  RowLength = 69;

{ ---- TLandrixGaebTakeoffItem ---- }

function TLandrixGaebTakeoffItem.GetOZKey: TLandrixGaebString;
begin
  { as LandrixGaebMatchKey gives it for an item of a bill }
  Result := 'I:' + FKey;
end;

function TLandrixGaebTakeoffItem.GetRNoIndex: TLandrixGaebString;
begin
  Result := FNode.RNoIndex;
end;

function TLandrixGaebTakeoffItem.GetRowCount: Integer;
begin
  Result := 0;
  if FNode.HasQtyDeterm then
    Result := Integer(FNode.QtyDeterm.QDetermItem.Count);
end;

function TLandrixGaebTakeoffItem.GetRawRows(Index: Integer): TLandrixGaebString;
begin
  if (Index < 0) or (Index >= GetRowCount) then
    raise ELandrixGaebError.Create('take-off row ' + IntToStr(Index) + ' does not exist');
  Result := FNode.QtyDeterm.QDetermItem[Index].QTakeoff.Row;
end;

function TLandrixGaebTakeoffItem.GetRows(Index: Integer): TLandrixGaebString;
begin
  Result := Copy(GetRawRows(Index), RowStart, RowLength);
end;

function TLandrixGaebTakeoffItem.GetHasQty: Boolean;
begin
  Result := FNode.HasQtyDeterm and FNode.QtyDeterm.Qty.HasValue;
end;

function TLandrixGaebTakeoffItem.GetQty: TLandrixGaebDecimal;
begin
  Result.Clear;
  if FNode.HasQtyDeterm then
    Result := FNode.QtyDeterm.Qty;
end;

function TLandrixGaebTakeoffItem.FindInBill(ABill: TLandrixGaebBillOfQuantities;
  out ANode: TLandrixGaebNode): TLandrixGaebFindResult;
begin
  Result := ABill.FindItem(FOZ, FNode.RNoIndex, ANode);
end;

{ ---- TLandrixGaebQuantityDetermination ---- }

constructor TLandrixGaebQuantityDetermination.Create(ADocument: TLandrixGaebXmlGAEBQD;
  const ATarget: TLandrixGaebTarget; AOwnsDocument: Boolean);
begin
  inherited Create;
  FDocument := ADocument;
  FOwnsDocument := AOwnsDocument;
  FTarget := ATarget;
  FOutputTarget := ATarget;
  { GAEB DA XML 3.3 edition 2019-11 is read only; edition 2021-05 has the
    same namespace
    DE: GAEB DA XML 3.3 Ausgabe 2019-11 wird nur gelesen; die Ausgabe
    2021-05 hat denselben Namespace }
  if LandrixGaebTargetIsSupportedQD(ATarget, False) and not LandrixGaebTargetIsSupportedQD(ATarget, True) then
    FOutputTarget := LandrixGaebTarget(gv33, ge2021_05, gp31);
  FWriteOptions := LandrixGaebXmlDefaultWriteOptions;
  FSource := LandrixGaebDetectBuffer(nil, 0, False, nil);
  FItems := TObjectList.Create;
  Refresh;
end;

destructor TLandrixGaebQuantityDetermination.Destroy;
begin
  FItems.Free;
  if FOwnsDocument then
    FDocument.Free;
  inherited Destroy;
end;

procedure TLandrixGaebQuantityDetermination.Walk(ABody: TLandrixGaebXmlBoQBodyQD;
  const AOZ, AKey: TLandrixGaebString; ADepth: Integer);
var
  I: TLandrixGaebListIndex;
  Ctgy: TLandrixGaebXmlBoQCtgyQD;
  Node: TLandrixGaebXmlItemQD;
  Item: TLandrixGaebTakeoffItem;
  Prefix: TLandrixGaebString;
begin
  Prefix := AOZ;
  if ADepth > 0 then
    Prefix := Prefix + '.';
  for I := 0 to ABody.BoQCtgy.Count - 1 do
  begin
    Ctgy := ABody.BoQCtgy[I];
    if Ctgy.HasBoQBody then
      Walk(Ctgy.BoQBody, Prefix + Ctgy.RNoPart, LandrixGaebJoinKey(AKey, Ctgy.RNoPart, ADepth = 0), ADepth + 1);
  end;
  if ABody.HasItemlist then
    for I := 0 to ABody.Itemlist.Item.Count - 1 do
    begin
      Node := ABody.Itemlist.Item[I];
      Item := TLandrixGaebTakeoffItem.Create;
      FItems.Add(Item);
      Item.FOwner := Self;
      Item.FNode := Node;
      Item.FOZ := Prefix + Node.RNoPart;
      { the key as the tree of a bill of quantities builds it }
      Item.FKey := LandrixGaebIndexKey(LandrixGaebJoinKey(AKey, Node.RNoPart, ADepth = 0), Node.RNoIndex);
    end;
end;

procedure TLandrixGaebQuantityDetermination.Refresh;
begin
  FItems.Clear;
  if FDocument.HasQtyDeterm and FDocument.QtyDeterm.HasBoQ and FDocument.QtyDeterm.BoQ.HasBoQBody then
    Walk(FDocument.QtyDeterm.BoQ.BoQBody, '', '', 0);
end;

function TLandrixGaebQuantityDetermination.GetItemCount: Integer;
begin
  Result := Integer(FItems.Count);
end;

function TLandrixGaebQuantityDetermination.GetItems(Index: Integer): TLandrixGaebTakeoffItem;
begin
  if (Index < 0) or (Index >= Integer(FItems.Count)) then
    raise ELandrixGaebError.Create('item ' + IntToStr(Index) + ' does not exist');
  Result := TLandrixGaebTakeoffItem(FItems[Index]);
end;

function TLandrixGaebQuantityDetermination.FindItem(const AOZ, ARNoIndex: TLandrixGaebString;
  out AItem: TLandrixGaebTakeoffItem): TLandrixGaebFindResult;
var
  Key: TLandrixGaebString;
  I, Start: Integer;
  V: TLandrixGaebTakeoffItem;
begin
  Key := '';
  Start := 1;
  for I := 1 to Length(AOZ) + 1 do
    if (I > Length(AOZ)) or (AOZ[I] = '.') then
    begin
      Key := LandrixGaebJoinKey(Key, Copy(AOZ, Start, I - Start), Start = 1);
      Start := I + 1;
    end;
  Key := LandrixGaebIndexKey(Key, ARNoIndex);
  AItem := nil;
  Result := gfrNotFound;
  for I := 0 to Integer(FItems.Count) - 1 do
  begin
    V := TLandrixGaebTakeoffItem(FItems[I]);
    if V.FKey <> Key then
      Continue;
    if AItem = nil then
    begin
      AItem := V;
      Result := gfrFound;
    end
    else
    begin
      Result := gfrAmbiguous;
      Exit;
    end;
  end;
end;

function TLandrixGaebQuantityDetermination.FindItemOf(ANode: TLandrixGaebNode;
  out AItem: TLandrixGaebTakeoffItem): TLandrixGaebFindResult;
var
  Key: TLandrixGaebString;
  I: Integer;
  V: TLandrixGaebTakeoffItem;
begin
  AItem := nil;
  Result := gfrNotFound;
  if (ANode = nil) or not (ANode.Kind in [gnkItem, gnkMarkupItem]) then
    Exit;
  Key := ANode.OZKey;
  for I := 0 to Integer(FItems.Count) - 1 do
  begin
    V := TLandrixGaebTakeoffItem(FItems[I]);
    if V.GetOZKey <> Key then
      Continue;
    if AItem = nil then
    begin
      AItem := V;
      Result := gfrFound;
    end
    else
    begin
      Result := gfrAmbiguous;
      Exit;
    end;
  end;
end;

function TLandrixGaebQuantityDetermination.GetDate: TLandrixGaebString;
begin
  Result := '';
  if FDocument.HasGAEBInfo then
    Result := FDocument.GAEBInfo.Date;
end;

procedure TLandrixGaebQuantityDetermination.SetDate(const AValue: TLandrixGaebString);
begin
  FDocument.GAEBInfo.Date := AValue;
end;

function TLandrixGaebQuantityDetermination.GetMethodDescription: TLandrixGaebString;
begin
  Result := '';
  if FDocument.HasQtyDeterm and FDocument.QtyDeterm.HasQtyDetermInfo then
    Result := FDocument.QtyDeterm.QtyDetermInfo.MethodDescription;
end;

procedure TLandrixGaebQuantityDetermination.SetMethodDescription(const AValue: TLandrixGaebString);
begin
  FDocument.QtyDeterm.QtyDetermInfo.MethodDescription := AValue;
end;

function TLandrixGaebQuantityDetermination.GetOrderDescription: TLandrixGaebString;
begin
  Result := '';
  if FDocument.HasQtyDeterm and FDocument.QtyDeterm.HasQtyDetermInfo then
    Result := FDocument.QtyDeterm.QtyDetermInfo.OrdDescr;
end;

procedure TLandrixGaebQuantityDetermination.SetOrderDescription(const AValue: TLandrixGaebString);
begin
  FDocument.QtyDeterm.QtyDetermInfo.OrdDescr := AValue;
end;

function TLandrixGaebQuantityDetermination.GetProjectDescription: TLandrixGaebString;
begin
  Result := '';
  if FDocument.HasQtyDeterm and FDocument.QtyDeterm.HasQtyDetermInfo then
    Result := FDocument.QtyDeterm.QtyDetermInfo.ProjDescr;
end;

procedure TLandrixGaebQuantityDetermination.SetProjectDescription(const AValue: TLandrixGaebString);
begin
  FDocument.QtyDeterm.QtyDetermInfo.ProjDescr := AValue;
end;

function TLandrixGaebQuantityDetermination.GetRefBoQName: TLandrixGaebString;
begin
  Result := '';
  if FDocument.HasQtyDeterm and FDocument.QtyDeterm.HasBoQ then
    Result := FDocument.QtyDeterm.BoQ.RefBoQName;
end;

procedure TLandrixGaebQuantityDetermination.SetRefBoQName(const AValue: TLandrixGaebString);
begin
  FDocument.QtyDeterm.BoQ.RefBoQName := AValue;
end;

class function TLandrixGaebQuantityDetermination.LoadFromFile(const AFileName: string;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebQuantityDetermination;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LoadFromStream(Stream, ADiagnostics, AMaxSize);
  finally
    Stream.Free;
  end;
end;

class function TLandrixGaebQuantityDetermination.LoadFromStream(AStream: TStream;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebQuantityDetermination;
var
  Doc: TLandrixGaebXmlGAEBQD;
  Det: TLandrixGaebDetection;
  Options: TLandrixGaebDA11ReadOptions;
begin
  { the detection restores the position of the stream }
  Det := LandrixGaebDetectStream(AStream, nil, AMaxSize);
  if Det.Format = gfDA11 then
  begin
    Options := LandrixGaebDA11DefaultReadOptions;
    Options.MaxSize := AMaxSize;
    Result := LoadFromDA11Stream(AStream, Options, ADiagnostics);
    Exit;
  end;
  Doc := LandrixGaebXmlReadQDStream(AStream, ADiagnostics, AMaxSize, Det);
  try
    Result := TLandrixGaebQuantityDetermination.Create(Doc, Det.Target, True);
  except
    Doc.Free;
    raise;
  end;
  Result.FSource := Det;
end;

class function TLandrixGaebQuantityDetermination.LoadFromDA11File(const AFileName: string;
  const AOptions: TLandrixGaebDA11ReadOptions;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebQuantityDetermination;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LoadFromDA11Stream(Stream, AOptions, ADiagnostics);
  finally
    Stream.Free;
  end;
end;

class function TLandrixGaebQuantityDetermination.LoadFromDA11Stream(AStream: TStream;
  const AOptions: TLandrixGaebDA11ReadOptions;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebQuantityDetermination;
var
  Doc: TLandrixGaebXmlGAEBQD;
  Det: TLandrixGaebDetection;
  Target: TLandrixGaebTarget;
begin
  Doc := LandrixGaebDA11ReadStream(AStream, AOptions, ADiagnostics, Det, Target);
  try
    Result := TLandrixGaebQuantityDetermination.Create(Doc, Target, True);
  except
    Doc.Free;
    raise;
  end;
  Result.FSource := Det;
end;

procedure TLandrixGaebQuantityDetermination.SaveToFile(const AFileName: string;
  ADiagnostics: TLandrixGaebDiagnostics);
begin
  LandrixGaebXmlWriteQDFile(FDocument, FOutputTarget, AFileName, FWriteOptions, ADiagnostics);
end;

procedure TLandrixGaebQuantityDetermination.SaveToStream(AStream: TStream;
  ADiagnostics: TLandrixGaebDiagnostics);
begin
  LandrixGaebXmlWriteQDStream(FDocument, FOutputTarget, AStream, FWriteOptions, ADiagnostics);
end;

end.
