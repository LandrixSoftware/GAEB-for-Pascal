{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Process functions on bills of quantities of the business facade:
  matching the nodes of two documents by OZ, computing the totals of
  categories and of the bill with the counting rule, and building the
  award (X86) from request (X83) and bid (X84).

  DE: Prozessfunktionen auf Leistungsverzeichnissen der fachlichen Fassade:
  Zuordnung der Knoten zweier Dokumente ueber die OZ, Berechnung der Summen
  von Bereichen und LV mit der Zaehlregel und Zusammensetzen des Auftrags
  (X86) aus Anfrage (X83) und Angebot (X84). }

{ API: stable. Covered by semantic versioning from release 1.0 on.
  DE: API: stabil. Ab Version 1.0 durch die semantische Versionierung
  abgedeckt. }

unit LandrixGaebProcess;

{$I LandrixGaeb.inc}

interface

uses
  Contnrs,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebBoQ;

type
  { How a node was matched: a pair (one node with the key on each side),
    only in the left or only in the right document, or ambiguous (the key
    occurs more than once on a side; such nodes are never paired).
    DE: Wie ein Knoten zugeordnet wurde: ein Paar (auf jeder Seite ein
    Knoten mit dem Schluessel), nur im linken oder nur im rechten Dokument,
    oder mehrdeutig (der Schluessel kommt auf einer Seite mehrfach vor;
    solche Knoten werden nie gepaart). }
  TLandrixGaebMatchKind = (gmkPair, gmkOnlyLeft, gmkOnlyRight, gmkAmbiguous);

  { One entry of a matching. Left and Right are set for a pair; otherwise
    only the node of its side. A pair can join an item and a markup item
    with the same OZ: compare Kind.
    DE: Ein Eintrag einer Zuordnung. Bei einem Paar sind Left und Right
    gesetzt, sonst nur der Knoten seiner Seite. Ein Paar kann eine Position
    und eine Zuschlagsposition mit gleicher OZ verbinden: Kind vergleichen. }
  TLandrixGaebMatch = record
    Kind: TLandrixGaebMatchKind;
    Left: TLandrixGaebNode;
    Right: TLandrixGaebNode;
  end;

  { The categories, items and markup items of two bills matched by
    TLandrixGaebNode.OZKey, the rule of the pair rules. Entries: the nodes
    of the left bill in document order, then the right nodes without a
    pair in document order. Remarks and execution descriptions are not
    matched. The matching holds views of both bills: AddCategory, AddItem,
    Remove or Refresh on either bill make it stale (see StructureVersion),
    and every method then raises ELandrixGaebError; create a new one.
    DE: Die Bereiche, Positionen und Zuschlagspositionen zweier LV,
    zugeordnet ueber TLandrixGaebNode.OZKey, die Regel der Paarregeln.
    Eintraege: die Knoten des linken LV in Dokumentreihenfolge, dann die
    rechten Knoten ohne Paar in Dokumentreihenfolge. Bemerkungen und
    Ausfuehrungsbeschreibungen werden nicht zugeordnet. Die Zuordnung haelt
    Sichten beider LV: AddCategory, AddItem, Remove oder Refresh an einem
    der beiden machen sie ungueltig (siehe StructureVersion), und jede
    Methode loest dann ELandrixGaebError aus; dann eine neue anlegen. }
  TLandrixGaebMatching = class(TObject)
  private
    FLeft: TLandrixGaebBillOfQuantities;
    FRight: TLandrixGaebBillOfQuantities;
    FLeftKeys: TObject;
    FRightKeys: TObject;
    FCarriers: TObjectList;
    FEntries: array of TLandrixGaebMatch;
    FCount: Integer;
    FLeftVersion: Integer;
    FRightVersion: Integer;
    procedure CheckCurrent;
    procedure Fill(ABill: TLandrixGaebBillOfQuantities; AKeys: TObject);
    procedure AddEntry(AKind: TLandrixGaebMatchKind; ALeft, ARight: TLandrixGaebNode);
  public
    { Matches ALeft and ARight (neither owned; both must outlive the
      matching). DE: Ordnet ALeft und ARight einander zu (nicht im Besitz;
      beide muessen die Zuordnung ueberleben). }
    constructor Create(ALeft, ARight: TLandrixGaebBillOfQuantities);
    { Frees the matching, not the bills. DE: Gibt die Zuordnung frei, nicht
      die LV. }
    destructor Destroy; override;
    { The two bills. DE: Die beiden LV. }
    property Left: TLandrixGaebBillOfQuantities read FLeft;
    property Right: TLandrixGaebBillOfQuantities read FRight;
    { Number of entries and the entry at AIndex (from 0).
      DE: Anzahl der Eintraege und der Eintrag an AIndex (ab 0). }
    function Count: Integer;
    function Entries(AIndex: Integer): TLandrixGaebMatch;
    { Number of entries of a kind. DE: Anzahl der Eintraege einer Art. }
    function CountOf(AKind: TLandrixGaebMatchKind): Integer;
    { The partner of ANode (a node of either bill) if it is part of a pair,
      else nil. DE: Der Partner von ANode (ein Knoten eines der beiden LV),
      wenn er Teil eines Paares ist, sonst nil. }
    function PartnerOf(ANode: TLandrixGaebNode): TLandrixGaebNode;
  end;

  { A computed sum: Known with the value, or not known with the node that
    makes it unknown (Blocker; nil only if the sum does not fit a
    TLandrixGaebDecimal).
    DE: Eine berechnete Summe: Known mit dem Wert, oder nicht bekannt mit
    dem Knoten, der sie unbekannt macht (Blocker; nil nur, wenn die Summe
    nicht in ein TLandrixGaebDecimal passt). }
  TLandrixGaebSum = record
    Known: Boolean;
    Value: TLandrixGaebDecimal;
    Blocker: TLandrixGaebNode;
  end;

{ Sum of the children of ACategory (nil: the top level of ABill) that
  count, by the counting rule of the pair rules. Whether a child counts
  comes from its own kinds (AKinds nil) or from its partner in AKinds,
  whose Right must be ABill (a bid takes the kinds of its request). A
  child that does not count is skipped; a child with unknown status, a
  child without partner in AKinds, an item or markup item without IT
  (unless not offered) and a category with a discount but without
  TotAfterDisc make the sum unknown. An item adds IT; a category adds
  TotAfterDisc, else TotalLSUM, else its own computed sum. Never rounds.
  DE: Summe der zaehlenden Kinder von ACategory (nil: oberste Ebene von
  ABill) nach der Zaehlregel der Paarregeln. Ob ein Kind zaehlt, ergibt
  sich aus seinen eigenen Kennzeichen (AKinds nil) oder aus seinem Partner
  in AKinds, dessen Right ABill sein muss (ein Angebot nimmt die
  Kennzeichen seiner Anfrage). Ein nicht zaehlendes Kind wird
  uebersprungen; ein Kind mit unbestimmtem Status, ein Kind ohne Partner
  in AKinds, eine Position oder Zuschlagsposition ohne IT (ausser nicht
  angeboten) und ein Bereich mit Nachlass ohne TotAfterDisc machen die
  Summe unbekannt. Eine Position traegt IT bei, ein Bereich TotAfterDisc,
  sonst TotalLSUM, sonst seine eigene berechnete Summe. Rundet nie. }
function LandrixGaebComputeSum(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching): TLandrixGaebSum;

{ Writes the computed sum (LandrixGaebComputeSum) as Total of every
  category and of the bill where it is known; other values of the totals
  blocks stay: a TotAfterDisc present is not recomputed, and the sum of
  a parent takes it as given. Returns the number of totals left unwritten
  because the sum is unknown or does not fit Total (at most 13 digits,
  at most two of them fraction digits). A bill whose OutputTarget is an X83 (no totals
  in that phase) and a document without a bill are left unchanged; the
  result is then 0.
  DE: Schreibt die berechnete Summe (LandrixGaebComputeSum) als Total
  jedes Bereichs und des LV, wo sie bekannt ist; andere Werte der
  Summenbloecke bleiben: ein vorhandenes TotAfterDisc wird nicht neu
  berechnet, und die Summe eines Elternteils nimmt es als gegeben.
  Liefert die Anzahl der nicht geschriebenen Summen, weil die Summe
  unbekannt ist oder nicht in Total passt (hoechstens 13 Stellen, davon
  hoechstens zwei Nachkommastellen). Ein LV, dessen OutputTarget ein X83 ist (diese Phase
  hat keine Summen), und ein Dokument ohne LV bleiben unveraendert; das
  Ergebnis ist dann 0. }
function LandrixGaebApplyTotals(ABill: TLandrixGaebBillOfQuantities; AKinds: TLandrixGaebMatching): Integer;

{ Writes the computed sum (LandrixGaebComputeSum with AKinds) as Total of
  every category and of the bill that has no Total; a Total present
  stays, also where it differs from the sum. A missing Total whose sum is
  unknown (e.g. an item without IT, or a bid X84 without AKinds, whose
  count status is unknown) or too large for Total stays missing. Returns the number of totals
  written and reports it as information GAEB-PRC-005; the totals left
  missing are reported as information GAEB-PRC-006. A bill whose
  OutputTarget is an X83 is left unchanged: that phase has no totals; so
  is a document without a bill (an award X86 without BoQ), whose sum
  would be no known 0. ADiagnostics may be nil. LoadFromFile, LoadFromStream and the LoadFromDA2000 and
  LoadFromDA90 functions of TLandrixGaebBillOfQuantities call it for GAEB DA 2000 and GAEB 90 files,
  which often leave the totals out (not for a GAEB 90 bid with items
  without kind, GAEB-BOQ-004). Since 1.3.0.
  DE: Schreibt die berechnete Summe (LandrixGaebComputeSum mit AKinds) als
  Total jedes Bereichs und des LV, das kein Total hat; ein vorhandenes
  Total bleibt, auch wo es von der Summe abweicht. Ein fehlendes Total mit
  unbekannter Summe (etwa eine Position ohne IT oder ein Angebot X84 ohne
  AKinds, dessen Zaehlstatus unbestimmt ist) oder einer fuer Total zu
  grossen Summe bleibt fehlend. Liefert die
  Anzahl der geschriebenen Summen und meldet sie als Hinweis
  GAEB-PRC-005; die fehlend gebliebenen meldet der Hinweis GAEB-PRC-006.
  Ein LV, dessen OutputTarget ein X83 ist, bleibt unveraendert: diese
  Phase hat keine Summen; ebenso ein Dokument ohne LV (ein Auftrag X86
  ohne BoQ), dessen Summe keine bekannte 0 waere. ADiagnostics darf nil
  sein. LoadFromFile, LoadFromStream und die LoadFromDA2000- und
  LoadFromDA90-Funktionen von TLandrixGaebBillOfQuantities rufen sie fuer
  Dateien in GAEB DA 2000 und GAEB 90 auf, die die Summen oft auslassen
  (nicht fuer ein GAEB-90-Angebot mit Positionen ohne Art, GAEB-BOQ-004). Seit 1.3.0. }
function LandrixGaebFillMissingTotals(ABill: TLandrixGaebBillOfQuantities; AKinds: TLandrixGaebMatching;
  ADiagnostics: TLandrixGaebDiagnostics): Integer;

{ Builds the award (X86, version and edition of the request; for a
  request whose version cannot be written, such as GAEB DA XML 3.0/3.1,
  those of its OutputTarget) from a
  request (X83) and a bid (X84): the request written as X86 and read back
  (texts, quantities, structure, owner; what an X86 does not allow, such
  as OpenDate, is dropped with the writer's GAEB-WRT-001), then from the
  bid, matched by OZ: unit prices and their components, discount, item
  totals, quantities of items with QtyTBD, the same values of sub
  descriptions (by number), the bidder's text complements of items and
  sub descriptions (by number; a text body becomes one paragraph), markup,
  ITMarkup, discount and total of markup items, the values of the totals
  blocks of categories and of the bill (TLandrixGaebTotalField) and the
  address of the contractor (CTR). Prices and totals blocks the request
  brings along (an imported bill keeps what its phase does not allow)
  are removed. Where an element of the bid is left out (GAEB-PRC-001 to
  003), the totals of the categories above it and of the bill are not
  taken, nor ITMarkup and IT of the markup items (their base may hold
  the element; GAEB-PRC-004 reports them), nor the totals of the
  categories above them; like a category only in the
  request or with an ambiguous OZ they get the Total computed from the
  award where it is known and fits, and the warning GAEB-PRC-009. Not taken: bidder comments, VAT parts,
  totals of unit price components and other parts of the bid.
  ADiagnostics (may be nil) gets the findings of writing and reading back
  with their severity (but the replaced DP) and the warnings GAEB-PRC-001
  (element of the bid not in the request), GAEB-PRC-002 (OZ ambiguous),
  GAEB-PRC-003 (item and markup item with the same OZ), such elements
  take nothing over, and GAEB-PRC-004 (markup item of the award without
  Markup or ITMarkup, which an X86 requires), the information
  GAEB-PRC-007 (the bid has a cash discount, not taken over) and the
  warnings GAEB-PRC-008 (item marked as not offered), GAEB-PRC-009
  (Total computed from the award or missing) and GAEB-PRC-010 (a decimal
  in a bidder's text complement where the request asks for an integer,
  left out; an integer where it asks for a decimal is taken). Findings of the
  internal copy carry no line or column. ELandrixGaebError if the
  request is no X83 or the bid no X84, if both name a currency and they
  differ, or if both carry an AwardInfo/BoQID and they differ. The result
  owns its document.
  DE: Setzt den Auftrag (X86, Version und Ausgabe der Anfrage; bei einer
  Anfrage, deren Version nicht geschrieben werden kann, etwa GAEB DA
  XML 3.0/3.1, die ihres OutputTarget) aus einer
  Anfrage (X83) und einem Angebot (X84) zusammen: die Anfrage als X86
  geschrieben und zurueckgelesen (Texte, Mengen, Struktur, Auftraggeber;
  was eine X86 nicht erlaubt, etwa OpenDate, entfaellt mit GAEB-WRT-001
  des Schreibers), dann aus dem Angebot, zugeordnet ueber die OZ:
  Einheitspreise und ihre Anteile, Nachlass, Gesamtbetraege, Mengen von
  Positionen mit QtyTBD, dieselben Werte der Unterbeschreibungen (nach
  Nummer), die Bieterergaenzungen von Positionen und
  Unterbeschreibungen (nach Nummer; ein Textinhalt wird ein Absatz),
  Zuschlag, ITMarkup, Nachlass und Gesamtbetrag der Zuschlagspositionen,
  die Werte der Summenbloecke von Bereichen und LV
  (TLandrixGaebTotalField) und die Anschrift des Auftragnehmers (CTR).
  Preise und Summenbloecke, die die Anfrage mitbringt (ein importiertes
  LV behaelt, was seine Phase nicht erlaubt), werden entfernt. Wo ein
  Element des Angebots ausgelassen wird (GAEB-PRC-001 bis 003), werden
  die Summen der Bereiche darueber und des LV nicht uebernommen, auch
  nicht ITMarkup und IT der Zuschlagspositionen (ihre Basis kann das
  Element enthalten; GAEB-PRC-004 meldet sie), und nicht die Summen der
  Bereiche darueber; wie ein
  Bereich nur in der Anfrage oder mit mehrdeutiger OZ erhalten sie die
  aus dem Auftrag berechnete Summe als Total, wo sie bekannt ist und
  passt, und die Warnung GAEB-PRC-009. Nicht uebernommen: Bieterkommentare, Mehrwertsteueranteile, Summen der
  EP-Anteile und andere Teile des Angebots. ADiagnostics (darf nil sein)
  erhaelt die Meldungen von Schreiben und Zurueckliesen mit ihrer Schwere
  (ausser dem ersetzten DP) und die Warnungen GAEB-PRC-001 (Element des
  Angebots nicht in der Anfrage), GAEB-PRC-002 (OZ mehrdeutig),
  GAEB-PRC-003 (Position und Zuschlagsposition mit gleicher OZ), solche
  Elemente uebernehmen nichts, und GAEB-PRC-004 (Zuschlagsposition des
  Auftrags ohne Markup oder ITMarkup, die eine X86 verlangt), den Hinweis
  GAEB-PRC-007 (das Angebot hat ein Skonto, nicht uebernommen) und die
  Warnungen GAEB-PRC-008 (Position als nicht angeboten gekennzeichnet),
  GAEB-PRC-009 (Total aus dem Auftrag berechnet oder fehlend) und
  GAEB-PRC-010 (eine Dezimalzahl in einer Bieterergaenzung, wo die
  Anfrage eine Ganzzahl verlangt, ausgelassen; eine Ganzzahl, wo sie
  eine Dezimalzahl verlangt, wird uebernommen).
  Meldungen der internen Kopie tragen keine Zeile und Spalte.
  ELandrixGaebError, wenn die Anfrage keine X83 oder das Angebot keine X84
  ist, wenn beide eine Waehrung nennen und diese abweichen oder wenn beide
  eine AwardInfo/BoQID tragen und diese abweichen. Das Ergebnis besitzt
  sein Dokument. }
function LandrixGaebBuildAward(ARequest, ABid: TLandrixGaebBillOfQuantities;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebBillOfQuantities;

implementation

uses
  SysUtils,
  Classes,
  LandrixXmlBase,
  LandrixXmlDecimal,
  LandrixGaebDetect,
  LandrixGaebXmlModel,
  LandrixGaebXmlWriter,
  LandrixGaebXmlReader,
  LandrixGaebBoQTree;

{ TLandrixGaebMatching }

constructor TLandrixGaebMatching.Create(ALeft, ARight: TLandrixGaebBillOfQuantities);
var
  LeftKeys, RightKeys: TLandrixGaebKeyIndex;
  I, NL, NR: Integer;
  N: TLandrixGaebNode;
  Key: TLandrixGaebString;

  function KeyCount(AKeys: TLandrixGaebKeyIndex; const AKey: TLandrixGaebString): Integer;
  var
    K: Integer;
  begin
    Result := 0;
    K := AKeys.IndexOf(AKey);
    if K < 0 then
      Exit;
    while (K < AKeys.Count) and (AKeys.Key(K) = AKey) do
    begin
      Inc(Result);
      Inc(K);
    end;
  end;

begin
  inherited Create;
  FLeft := ALeft;
  FRight := ARight;
  FLeftVersion := ALeft.StructureVersion;
  FRightVersion := ARight.StructureVersion;
  FCarriers := TObjectList.Create(True);
  LeftKeys := TLandrixGaebKeyIndex.Create;
  FLeftKeys := LeftKeys;
  RightKeys := TLandrixGaebKeyIndex.Create;
  FRightKeys := RightKeys;
  Fill(ALeft, LeftKeys);
  Fill(ARight, RightKeys);
  for I := 0 to ALeft.NodeCount - 1 do
  begin
    N := ALeft.Nodes(I);
    Key := N.OZKey;
    if Key = '' then
      Continue;
    NL := KeyCount(LeftKeys, Key);
    NR := KeyCount(RightKeys, Key);
    if (NL > 1) or (NR > 1) then
      AddEntry(gmkAmbiguous, N, nil)
    else if NR = 1 then
      AddEntry(gmkPair, N, ARight.Nodes(RightKeys.Find(Key).Order))
    else
      AddEntry(gmkOnlyLeft, N, nil);
  end;
  for I := 0 to ARight.NodeCount - 1 do
  begin
    N := ARight.Nodes(I);
    Key := N.OZKey;
    if Key = '' then
      Continue;
    NL := KeyCount(LeftKeys, Key);
    NR := KeyCount(RightKeys, Key);
    if (NL > 1) or (NR > 1) then
      AddEntry(gmkAmbiguous, nil, N)
    else if NL = 0 then
      AddEntry(gmkOnlyRight, nil, N);
  end;
end;

destructor TLandrixGaebMatching.Destroy;
begin
  FLeftKeys.Free;
  FRightKeys.Free;
  FCarriers.Free;
  inherited Destroy;
end;

{ The nodes with a key; a carrier tree node holds the position of the node
  in the bill (Order). }
procedure TLandrixGaebMatching.Fill(ABill: TLandrixGaebBillOfQuantities; AKeys: TObject);
var
  I: Integer;
  Key: TLandrixGaebString;
  Carrier: TLandrixGaebTreeNode;
begin
  for I := 0 to ABill.NodeCount - 1 do
  begin
    Key := ABill.Nodes(I).OZKey;
    if Key = '' then
      Continue;
    Carrier := TLandrixGaebTreeNode.Create;
    FCarriers.Add(Carrier);
    Carrier.Order := I;
    TLandrixGaebKeyIndex(AKeys).Add(Key, Carrier);
  end;
  TLandrixGaebKeyIndex(AKeys).Sort;
end;

procedure TLandrixGaebMatching.AddEntry(AKind: TLandrixGaebMatchKind; ALeft, ARight: TLandrixGaebNode);
begin
  if FCount = Length(FEntries) then
    SetLength(FEntries, 2 * FCount + 16);
  FEntries[FCount].Kind := AKind;
  FEntries[FCount].Left := ALeft;
  FEntries[FCount].Right := ARight;
  Inc(FCount);
end;

{ The views the matching holds are gone once a bill changed its
  structure. }
procedure TLandrixGaebMatching.CheckCurrent;
begin
  if (FLeft.StructureVersion <> FLeftVersion) or (FRight.StructureVersion <> FRightVersion) then
    raise ELandrixGaebError.Create('the matching is stale: a bill changed its structure; create a new matching');
end;

function TLandrixGaebMatching.Count: Integer;
begin
  CheckCurrent;
  Result := FCount;
end;

function TLandrixGaebMatching.Entries(AIndex: Integer): TLandrixGaebMatch;
begin
  CheckCurrent;
  if (AIndex < 0) or (AIndex >= FCount) then
    raise ELandrixGaebError.Create('match index out of range');
  Result := FEntries[AIndex];
end;

function TLandrixGaebMatching.CountOf(AKind: TLandrixGaebMatchKind): Integer;
var
  I: Integer;
begin
  CheckCurrent;
  Result := 0;
  for I := 0 to FCount - 1 do
    if FEntries[I].Kind = AKind then
      Inc(Result);
end;

function TLandrixGaebMatching.PartnerOf(ANode: TLandrixGaebNode): TLandrixGaebNode;
var
  Own, Other: TLandrixGaebKeyIndex;
  OtherBill: TLandrixGaebBillOfQuantities;
  Key: TLandrixGaebString;
  K: Integer;
begin
  CheckCurrent;
  Result := nil;
  if ANode = nil then
    Exit;
  if ANode.Bill = FLeft then
  begin
    Own := TLandrixGaebKeyIndex(FLeftKeys);
    Other := TLandrixGaebKeyIndex(FRightKeys);
    OtherBill := FRight;
  end
  else if ANode.Bill = FRight then
  begin
    Own := TLandrixGaebKeyIndex(FRightKeys);
    Other := TLandrixGaebKeyIndex(FLeftKeys);
    OtherBill := FLeft;
  end
  else
    Exit;
  Key := ANode.OZKey;
  if Key = '' then
    Exit;
  { a pair: the key exactly once on each side; the node itself is then the
    only node with the key on its side }
  K := Own.IndexOf(Key);
  if (K < 0) or ((K + 1 < Own.Count) and (Own.Key(K + 1) = Key)) then
    Exit;
  K := Other.IndexOf(Key);
  if (K < 0) or ((K + 1 < Other.Count) and (Other.Key(K + 1) = Key)) then
    Exit;
  Result := OtherBill.Nodes(Other.Node(K).Order);
end;

{ Sums }

function ToGaebDecimal(const A: TLandrixXmlDecimal; out AValue: TLandrixGaebDecimal): Boolean;
begin
  AValue.Clear;
  Result := AValue.TrySetText(LandrixXmlFormatDecimal(A));
end;

function StatusOf(ANode: TLandrixGaebNode; AKinds: TLandrixGaebMatching): TLandrixGaebCountStatus;
var
  K: TLandrixGaebNode;
begin
  K := ANode;
  if AKinds <> nil then
  begin
    K := AKinds.PartnerOf(ANode);
    if (K = nil) or (K.Kind <> ANode.Kind) then
    begin
      Result := gcsUnknown;
      Exit;
    end;
  end;
  if K is TLandrixGaebCategory then
    Result := TLandrixGaebCategory(K).CountStatus
  else if K is TLandrixGaebItem then
    Result := TLandrixGaebItem(K).CountStatus
  else
    Result := TLandrixGaebMarkupItem(K).CountStatus;
end;

procedure ComputeInto(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching; var ASum: TLandrixXmlDecimal; out ABlocker: TLandrixGaebNode); forward;

{ What a counting node adds; False with ABlocker if unknown.
  DE: Was ein zaehlender Knoten beitraegt; False mit ABlocker, wenn
  unbekannt. }
function Contribution(ABill: TLandrixGaebBillOfQuantities; ANode: TLandrixGaebNode;
  AKinds: TLandrixGaebMatching; out AAmount: TLandrixXmlDecimal; out ABlocker: TLandrixGaebNode): Boolean;
var
  Item: TLandrixGaebItem;
  Markup: TLandrixGaebMarkupItem;
  Ctgy: TLandrixGaebCategory;
  T: TLandrixGaebTotals;
begin
  Result := False;
  ABlocker := ANode;
  AAmount := LandrixXmlDecimalZero;
  if ANode is TLandrixGaebItem then
  begin
    Item := TLandrixGaebItem(ANode);
    if Item.IT.HasValue then
      AAmount := Item.IT.AsXmlDecimal
    else if not Item.NotOffered then
      Exit;
  end
  else if ANode is TLandrixGaebMarkupItem then
  begin
    Markup := TLandrixGaebMarkupItem(ANode);
    if not Markup.IT.HasValue then
      Exit;
    AAmount := Markup.IT.AsXmlDecimal;
  end
  else
  begin
    Ctgy := TLandrixGaebCategory(ANode);
    T := Ctgy.Totals;
    if T.Value(gtfTotAfterDisc).HasValue then
      AAmount := T.Value(gtfTotAfterDisc).AsXmlDecimal
    else if T.Value(gtfTotalLSUM).HasValue then
      AAmount := T.Value(gtfTotalLSUM).AsXmlDecimal
    else if T.Value(gtfDiscountPcnt).HasValue or T.Value(gtfDiscountAmt).HasValue then
      Exit
    else
    begin
      ComputeInto(ABill, Ctgy, AKinds, AAmount, ABlocker);
      Result := ABlocker = nil;
      Exit;
    end;
  end;
  ABlocker := nil;
  Result := True;
end;

procedure ComputeInto(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching; var ASum: TLandrixXmlDecimal; out ABlocker: TLandrixGaebNode);
var
  List: TLandrixGaebNodeList;
  I: Integer;
  N: TLandrixGaebNode;
  Amount: TLandrixXmlDecimal;
begin
  ABlocker := nil;
  if ACategory = nil then
    List := ABill.Root
  else
    List := ACategory.Children;
  for I := 0 to List.Count - 1 do
  begin
    N := List[I];
    if not (N.Kind in [gnkCategory, gnkItem, gnkMarkupItem]) then
      Continue;
    case StatusOf(N, AKinds) of
      gcsNotCounted:
        Continue;
      gcsUnknown:
        begin
          ABlocker := N;
          Exit;
        end;
    else
      if not Contribution(ABill, N, AKinds, Amount, ABlocker) then
        Exit;
      ASum := LandrixXmlDecimalAdd(ASum, Amount);
    end;
  end;
end;

function LandrixGaebComputeSum(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching): TLandrixGaebSum;
var
  Sum: TLandrixXmlDecimal;
begin
  if (AKinds <> nil) and (AKinds.Right <> ABill) then
    raise ELandrixGaebError.Create('the kinds must match the bill as right side');
  if AKinds <> nil then
    AKinds.CheckCurrent;
  if (ACategory <> nil) and (ACategory.Bill <> ABill) then
    raise ELandrixGaebError.Create('the category is not part of the bill');
  Result.Value.Clear;
  Sum := LandrixXmlDecimalZero;
  ComputeInto(ABill, ACategory, AKinds, Sum, Result.Blocker);
  Result.Known := (Result.Blocker = nil) and ToGaebDecimal(Sum, Result.Value);
  if not Result.Known then
    Result.Value.Clear;
end;

{ True if AValue fits Total of the schema (tgDecimal_13_2): at most two
  fraction digits and 13 digits in all; leading zeros and trailing zeros
  of the fraction do not count. }
function FitsTotal(const AValue: TLandrixGaebDecimal): Boolean;
var
  T: TLandrixXmlUtf8;
  I, Last, Digits: Integer;
  Started: Boolean;
begin
  Result := AValue.TryTextWithScale(2, T);
  if not Result then
    Exit;
  { TryTextWithScale(2) always writes '.' and two fraction digits }
  Last := Length(T);
  while (Last > 0) and (T[Last] = '0') do
    Dec(Last);
  Digits := 0;
  Started := False;
  for I := 1 to Last do
    if (T[I] >= '0') and (T[I] <= '9') then
    begin
      if T[I] <> '0' then
        Started := True;
      if Started then
        Inc(Digits);
    end;
  Result := Digits <= 13;
end;

{ The sum of ACategory (nil: of the bill) when it is known and fits
  Total; False otherwise. }
function TotalOf(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching; out AValue: TLandrixGaebDecimal; out ATooLarge: Boolean): Boolean;
var
  S: TLandrixGaebSum;
begin
  S := LandrixGaebComputeSum(ABill, ACategory, AKinds);
  { unknown without a blocker: the exact sum overflows the decimal }
  ATooLarge := (S.Known and not FitsTotal(S.Value)) or (not S.Known and (S.Blocker = nil));
  Result := S.Known and not ATooLarge;
  AValue := S.Value;
end;

function LandrixGaebApplyTotals(ABill: TLandrixGaebBillOfQuantities; AKinds: TLandrixGaebMatching): Integer;
var
  I: Integer;
  V: TLandrixGaebDecimal;
  TooLarge: Boolean;
begin
  Result := 0;
  { as LandrixGaebFillMissingTotals: an X83 has no totals, a document
    without a bill no sum }
  if ABill.OutputTarget.Phase = gp83 then
    Exit;
  if not (ABill.Document.HasAward and ABill.Document.Award.HasBoQ) then
    Exit;
  for I := 0 to ABill.NodeCount - 1 do
    if ABill.Nodes(I) is TLandrixGaebCategory then
    begin
      if TotalOf(ABill, TLandrixGaebCategory(ABill.Nodes(I)), AKinds, V, TooLarge) then
        TLandrixGaebCategory(ABill.Nodes(I)).Totals.SetValue(gtfTotal, V)
      else
        Inc(Result);
    end;
  if TotalOf(ABill, nil, AKinds, V, TooLarge) then
    ABill.Totals.SetValue(gtfTotal, V)
  else
    Inc(Result);
end;

{ Fills ATotals when its Total is missing; counts what was written and
  what stayed missing (also a sum too large for Total). }
procedure FillTotal(ABill: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  AKinds: TLandrixGaebMatching; ATotals: TLandrixGaebTotals; var AWritten, AMissing, ATooLarge: Integer);
var
  V: TLandrixGaebDecimal;
  TooLarge: Boolean;
begin
  if ATotals.Value(gtfTotal).HasValue then
    Exit;
  if TotalOf(ABill, ACategory, AKinds, V, TooLarge) then
  begin
    ATotals.SetValue(gtfTotal, V);
    Inc(AWritten);
  end
  else if TooLarge then
    Inc(ATooLarge)
  else
    Inc(AMissing);
end;

function LandrixGaebFillMissingTotals(ABill: TLandrixGaebBillOfQuantities; AKinds: TLandrixGaebMatching;
  ADiagnostics: TLandrixGaebDiagnostics): Integer;
var
  I, Missing, TooLarge: Integer;
  Ctgy: TLandrixGaebCategory;
begin
  Result := 0;
  Missing := 0;
  TooLarge := 0;
  if ABill.OutputTarget.Phase = gp83 then
    Exit;
  { without a bill there is nothing to sum: an empty root would give a
    known 0 and create BoQ/BoQInfo/Totals without the rest of the bill }
  if not (ABill.Document.HasAward and ABill.Document.Award.HasBoQ) then
    Exit;
  for I := 0 to ABill.NodeCount - 1 do
    if ABill.Nodes(I) is TLandrixGaebCategory then
    begin
      Ctgy := TLandrixGaebCategory(ABill.Nodes(I));
      FillTotal(ABill, Ctgy, AKinds, Ctgy.Totals, Result, Missing, TooLarge);
    end;
  FillTotal(ABill, nil, AKinds, ABill.Totals, Result, Missing, TooLarge);
  if ADiagnostics <> nil then
  begin
    if Result > 0 then
      ADiagnostics.AddDiagnostic('GAEB-PRC-005', gsInformation, IntToStr(Result) +
        ' missing total(s) computed from the items');
    if Missing > 0 then
      ADiagnostics.AddDiagnostic('GAEB-PRC-006', gsInformation, IntToStr(Missing) +
        ' total(s) left missing: the sum is unknown');
    if TooLarge > 0 then
      ADiagnostics.AddDiagnostic('GAEB-PRC-006', gsInformation, IntToStr(TooLarge) +
        ' total(s) left missing: the sum does not fit Total (at most 13 digits, at most two fraction digits)');
  end;
end;

{ Award }

procedure CopyTotals(AFrom, ATo: TLandrixGaebTotals);
var
  F: TLandrixGaebTotalField;
begin
  for F := Low(TLandrixGaebTotalField) to High(TLandrixGaebTotalField) do
    if AFrom.Value(F).HasValue then
      ATo.SetValue(F, AFrom.Value(F));
end;

{ An integer of the schema (MarkLbl, SubDNo) for comparison: white space,
  a plus sign and leading zeros do not count.
  DE: Eine Ganzzahl des Schemas (MarkLbl, SubDNo) zum Vergleich:
  Leerraum, Pluszeichen und fuehrende Nullen zaehlen nicht. }
function NumberKey(const S: TLandrixGaebString): TLandrixGaebString;
var
  T: TLandrixGaebString;
  Sign: TLandrixGaebString;
begin
  T := Trim(S);
  Sign := '';
  Result := '';
  if T = '' then
    Exit;
  if (T <> '') and ((T[1] = '+') or (T[1] = '-')) then
  begin
    if T[1] = '-' then
      Sign := '-';
    T := Copy(T, 2, MaxInt);
  end;
  if not LandrixGaebIsDigits(T) then
    Result := S
  else
  begin
    { zero (also -0 and 00) is '0', never the key of a missing number }
    Result := LandrixGaebStripZeros(T);
    if Result = '' then
      Result := '0'
    else
      Result := Sign + Result;
  end;
end;

{ True if AText is a number of the kind ADst asks for (an integer or a
  decimal).
  DE: True, wenn AText eine Zahl der Art ist, die ADst verlangt (Ganzzahl
  oder Dezimalzahl). }
function FitsComplement(ADst: TLandrixGaebTextComplement; const AText: TLandrixGaebString): Boolean;
var
  T: TLandrixGaebString;
  D: TLandrixGaebDecimalText;
begin
  if ADst.WantsInteger then
  begin
    T := AText;
    if (T <> '') and ((T[1] = '+') or (T[1] = '-')) then
      T := Copy(T, 2, MaxInt);
    Result := (T <> '') and LandrixGaebIsDigits(T);
  end
  else
  begin
    D.Clear;
    Result := D.TrySetText(LandrixXmlWideToUtf8(AText));
  end;
end;

{ The bidder's complements of AFrom into ATo (lists of
  TLandrixGaebTextComplement, not owned). A number of the bid whose kind
  the complement of the request does not take (a decimal where it asks
  for an integer) is left out and counted in the result.
  DE: Die Bieterergaenzungen von AFrom nach ATo (Listen von
  TLandrixGaebTextComplement, nicht besessen). Eine Zahl des Angebots,
  deren Art die Ergaenzung der Anfrage nicht nimmt (eine Dezimalzahl, wo
  sie eine Ganzzahl verlangt), wird ausgelassen und im Ergebnis
  gezaehlt. }
function CopyComplements(AFrom, ATo: TObjectList): Integer;
var
  I, K: Integer;
  Src, Dst: TLandrixGaebTextComplement;
  Text, Dec, Int: TLandrixGaebString;
begin
  Result := 0;
  for I := 0 to Integer(ATo.Count) - 1 do
  begin
    Dst := TLandrixGaebTextComplement(ATo[I]);
    if Dst.Kind <> gckBidder then
      Continue;
    Src := nil;
    for K := 0 to Integer(AFrom.Count) - 1 do
      if (TLandrixGaebTextComplement(AFrom[K]).Kind = gckBidder) and
        (NumberKey(Dst.MarkLbl) <> '') and
        (NumberKey(TLandrixGaebTextComplement(AFrom[K]).MarkLbl) = NumberKey(Dst.MarkLbl)) then
      begin
        Src := TLandrixGaebTextComplement(AFrom[K]);
        Break;
      end;
    if (Src = nil) or Src.IsEmptyMarked then
      Continue;
    if Dst.WantsDecimal or Dst.WantsInteger then
    begin
      Dec := '';
      Int := '';
      if Src.SyntaxNode.HasComplBodyDec and Src.SyntaxNode.ComplBodyDec.Value.HasValue then
        Dec := LandrixXmlUtf8ToWide(Src.SyntaxNode.ComplBodyDec.Value.Text);
      if Src.SyntaxNode.HasComplBodyInt then
        Int := Trim(Src.SyntaxNode.ComplBodyInt.Value);
      { the number of the kind the request asks for first }
      if Dst.WantsInteger and (Int <> '') then
        Text := Int
      else if Dec <> '' then
        Text := Dec
      else
        Text := Int;
      if Text = '' then
        Continue;
      if FitsComplement(Dst, Text) then
        Dst.SetBodyNumber(Text)
      else
        Inc(Result);
    end
    else
    begin
      Text := Src.BodyText;
      if Text <> '' then
        Dst.SetBodyText(Text);
    end;
  end;
end;

procedure NodeComplements(ANode: TLandrixGaebNode; AList: TObjectList);
var
  I: Integer;
begin
  for I := 0 to ANode.ComplementCount - 1 do
    AList.Add(ANode.Complements(I));
end;

procedure SubComplements(ASub: TLandrixGaebSubDescription; AList: TObjectList);
var
  I: Integer;
begin
  for I := 0 to ASub.ComplementCount - 1 do
    AList.Add(ASub.Complements(I));
end;

function CopyNodeComplements(AFrom, ATo: TLandrixGaebNode): Integer;
var
  A, B: TObjectList;
begin
  A := TObjectList.Create(False);
  B := TObjectList.Create(False);
  try
    NodeComplements(AFrom, A);
    NodeComplements(ATo, B);
    Result := CopyComplements(A, B);
  finally
    B.Free;
    A.Free;
  end;
end;

function CopySubComplements(AFrom, ATo: TLandrixGaebSubDescription): Integer;
var
  A, B: TObjectList;
begin
  A := TObjectList.Create(False);
  B := TObjectList.Create(False);
  try
    SubComplements(AFrom, A);
    SubComplements(ATo, B);
    Result := CopyComplements(A, B);
  finally
    B.Free;
    A.Free;
  end;
end;

{ Result: the number of complements left out (see CopyComplements).
  DE: Ergebnis: die Zahl der ausgelassenen Ergaenzungen (siehe
  CopyComplements). }
function CopyItem(AFrom, ATo: TLandrixGaebItem): Integer;
var
  I, K, N: Integer;
  Src, Dst: TLandrixGaebSubDescription;
begin
  Result := 0;
  if AFrom.UP.HasValue then
    ATo.SetUP(AFrom.UP);
  for N := 1 to 6 do
    if AFrom.UPComp(N).HasValue then
      ATo.SetUPComp(N, AFrom.UPComp(N));
  if AFrom.DiscountPcnt.HasValue then
    ATo.SetDiscountPcnt(AFrom.DiscountPcnt);
  if AFrom.IT.HasValue then
    ATo.SetIT(AFrom.IT);
  if ATo.QtyTBD and AFrom.Qty.HasValue then
    ATo.SetQty(AFrom.Qty);
  for I := 0 to ATo.SubDescriptionCount - 1 do
  begin
    Dst := ATo.SubDescriptions(I);
    for K := 0 to AFrom.SubDescriptionCount - 1 do
    begin
      Src := AFrom.SubDescriptions(K);
      { a sub description without number pairs with none }
      if (NumberKey(Dst.Number) = '') or (NumberKey(Src.Number) <> NumberKey(Dst.Number)) then
        Continue;
      if Src.UP.HasValue then
        Dst.SetUP(Src.UP);
      for N := 1 to 6 do
        if Src.UPComp(N).HasValue then
          Dst.SetUPComp(N, Src.UPComp(N));
      if Dst.QtyTBD and Src.Qty.HasValue then
        Dst.SetQty(Src.Qty);
      Inc(Result, CopySubComplements(Src, Dst));
      Break;
    end;
  end;
  Inc(Result, CopyNodeComplements(AFrom, ATo));
end;

{ AAmounts False: the amounts of the bid (ITMarkup, IT) may include an
  element the award leaves out; only the rates are taken.
  DE: AAmounts False: die Betraege des Angebots (ITMarkup, IT) koennen
  ein im Auftrag ausgelassenes Element enthalten; nur die Saetze werden
  uebernommen. }
function CopyMarkup(AFrom, ATo: TLandrixGaebMarkupItem; AAmounts: Boolean): Integer;
begin
  if AFrom.MarkupPcnt.HasValue then
    ATo.SetMarkupPcnt(AFrom.MarkupPcnt);
  if AAmounts and AFrom.ITMarkup.HasValue then
    ATo.SetITMarkup(AFrom.ITMarkup);
  if AFrom.DiscountPcnt.HasValue then
    ATo.SetDiscountPcnt(AFrom.DiscountPcnt);
  if AAmounts and AFrom.IT.HasValue then
    ATo.SetIT(AFrom.IT);
  Result := CopyNodeComplements(AFrom, ATo);
end;

procedure CopyParty(AFrom, ATo: TLandrixGaebParty);
begin
  if not AFrom.Exists then
    Exit;
  if AFrom.Name1 <> '' then ATo.Name1 := AFrom.Name1;
  if AFrom.Name2 <> '' then ATo.Name2 := AFrom.Name2;
  if AFrom.Name3 <> '' then ATo.Name3 := AFrom.Name3;
  if AFrom.Name4 <> '' then ATo.Name4 := AFrom.Name4;
  if AFrom.Street <> '' then ATo.Street := AFrom.Street;
  if AFrom.PCode <> '' then ATo.PCode := AFrom.PCode;
  if AFrom.City <> '' then ATo.City := AFrom.City;
  if AFrom.Country <> '' then ATo.Country := AFrom.Country;
  if AFrom.Contact <> '' then ATo.Contact := AFrom.Contact;
  if AFrom.Phone <> '' then ATo.Phone := AFrom.Phone;
  if AFrom.Fax <> '' then ATo.Fax := AFrom.Fax;
  if AFrom.Email <> '' then ATo.Email := AFrom.Email;
  if AFrom.VATID <> '' then ATo.VATID := AFrom.VATID;
end;

procedure Warn(ADiagnostics: TLandrixGaebDiagnostics; const ARuleId: string; ANode: TLandrixGaebNode;
  const AMessage: string);
begin
  if ADiagnostics <> nil then
    ADiagnostics.AddAt(ARuleId, gsWarning, ANode.Path, 0, 0, -1, AMessage);
end;

{ The request as an X86 document: written for the award and read back. }
function CopyAsAward(ARequest: TLandrixGaebBillOfQuantities;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebBillOfQuantities;
var
  Own: TLandrixGaebDiagnostics;
  Options: TLandrixGaebXmlWriteOptions;
  Buffer: TLandrixXmlUtf8;
  Errors, Warnings: Integer;
  I: TLandrixGaebListIndex;
  D: TLandrixGaebDiagnostic;
  Doc: TLandrixGaebXmlGAEB;
  Det: TLandrixGaebDetection;
  T: TLandrixGaebTarget;
begin
  Own := TLandrixGaebDiagnostics.Create;
  try
    Options := LandrixGaebXmlDefaultWriteOptions;
    Options.Check := False;
    Options.Indent := False;
    { in the version of the request; a request that cannot be written
      (e.g. GAEB DA XML 3.0/3.1) in the version of its OutputTarget }
    T := LandrixGaebTarget(ARequest.Target.Version, ARequest.Target.Edition, gp86);
    if not LandrixGaebTargetIsSupported(T, True) then
      T := LandrixGaebTarget(ARequest.OutputTarget.Version, ARequest.OutputTarget.Edition, gp86);
    Buffer := LandrixGaebXmlWriteCollect(ARequest.Document, T, Options, Own, Errors, Warnings);
    Doc := LandrixGaebXmlReadBuffer(Pointer(Buffer), Integer(Length(Buffer)), Own, Det);
    { the bill owns the document from here on, also if its constructor
      fails }
    Result := TLandrixGaebBillOfQuantities.Create(Doc, Det.Target, True);
    try
      { the replaced DP is the purpose of the copy; a replaced Version or
        VersDate is reported }
      if ADiagnostics <> nil then
        for I := 0 to Own.Count - 1 do
        begin
          D := Own[I];
          { the positions of the internal buffer mean nothing to the
            caller: the path is kept, the position is unknown }
          if (D.RuleId <> 'GAEB-WRT-003') or (Pos('DP ', D.Message) <> 1) then
            ADiagnostics.AddAt(D.RuleId, D.Severity, D.Path, 0, 0, -1, D.Message);
        end;
    except
      Result.Free;
      raise;
    end;
  finally
    Own.Free;
  end;
end;

{ S in upper case without white space, for a GUID (AGuid) also without
  braces and hyphens: currency codes and GUIDs compared as values. }
function KeyOf(const S: TLandrixGaebString; AGuid: Boolean): TLandrixGaebString;
var
  I, N: Integer;
  C: WideChar;
begin
  Result := '';
  SetLength(Result, Length(S));
  N := 0;
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if (C = ' ') or (C = #9) or (C = #10) or (C = #13) or
      (AGuid and ((C = '{') or (C = '}') or (C = '-'))) then
      Continue;
    if (Ord(C) >= Ord('a')) and (Ord(C) <= Ord('z')) then
      C := WideChar(Ord(C) - 32);
    Inc(N);
    Result[N] := C;
  end;
  SetLength(Result, N);
end;

{ The currency of a bill as a value: AwardInfo/Cur, else PrjInfo/Cur; a
  Cur of spaces only counts as absent. }
function CurrencyOf(ABill: TLandrixGaebBillOfQuantities): TLandrixGaebString;
begin
  Result := '';
  if ABill.Document.HasAward and ABill.Document.Award.HasAwardInfo then
    Result := KeyOf(ABill.Document.Award.AwardInfo.Cur, False);
  if (Result = '') and ABill.Document.HasPrjInfo then
    Result := KeyOf(ABill.Document.PrjInfo.Cur, False);
end;

{ AwardInfo/BoQID of a bill as a value, '' if absent. }
function BoQIDOf(ABill: TLandrixGaebBillOfQuantities): TLandrixGaebString;
begin
  Result := '';
  if ABill.Document.HasAward and ABill.Document.Award.HasAwardInfo then
    Result := KeyOf(ABill.Document.Award.AwardInfo.BoQID, True);
end;

type
  TLandrixGaebKeyArray = array of TLandrixGaebString;

{ Marks the categories of the bid that hold an element left out of the
  award (the categories enclosing ANode): their totals include an amount
  the award does not have.
  DE: Markiert die Bereiche des Angebots, die ein im Auftrag
  ausgelassenes Element enthalten (die Bereiche um ANode): ihre Summen
  enthalten einen Betrag, den der Auftrag nicht hat. }
procedure MarkLeftOut(var AKeys: TLandrixGaebKeyArray; var ACount: Integer; ANode: TLandrixGaebNode);
var
  C: TLandrixGaebCategory;
begin
  C := ANode.Parent;
  while C <> nil do
  begin
    if ACount >= Length(AKeys) then
      SetLength(AKeys, ACount * 2 + 16);
    AKeys[ACount] := C.OZKey;
    Inc(ACount);
    C := C.Parent;
  end;
end;

{ Heap sort of the keys: O(n log n) for every order. }
procedure SortKeys(var AKeys: TLandrixGaebKeyArray; ACount: Integer);

  procedure SiftDown(ARoot, AEnd: Integer);
  var
    Child: Integer;
    K: TLandrixGaebString;
  begin
    while 2 * ARoot + 1 < AEnd do
    begin
      Child := 2 * ARoot + 1;
      if (Child + 1 < AEnd) and (AKeys[Child] < AKeys[Child + 1]) then
        Inc(Child);
      if not (AKeys[ARoot] < AKeys[Child]) then
        Exit;
      K := AKeys[ARoot];
      AKeys[ARoot] := AKeys[Child];
      AKeys[Child] := K;
      ARoot := Child;
    end;
  end;

var
  I: Integer;
  K: TLandrixGaebString;
begin
  for I := ACount div 2 - 1 downto 0 do
    SiftDown(I, ACount);
  for I := ACount - 1 downto 1 do
  begin
    K := AKeys[0];
    AKeys[0] := AKeys[I];
    AKeys[I] := K;
    SiftDown(0, I);
  end;
end;

{ True if the sorted keys hold AKey. }
function HasKey(const AKeys: TLandrixGaebKeyArray; ACount: Integer; const AKey: TLandrixGaebString): Boolean;
var
  Lo, Hi, Mid: Integer;
begin
  Lo := 0;
  Hi := ACount - 1;
  while Lo < Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if AKeys[Mid] < AKey then
      Lo := Mid + 1
    else
      Hi := Mid;
  end;
  Result := (Lo < ACount) and (AKeys[Lo] = AKey);
end;

{ Writes the Total computed from the award where the totals of the bid do
  not fit it (GAEB-PRC-009).
  DE: Schreibt die aus dem Auftrag berechnete Summe, wo die Summen des
  Angebots nicht passen (GAEB-PRC-009). }
procedure RecomputeTotal(AAward: TLandrixGaebBillOfQuantities; ACategory: TLandrixGaebCategory;
  ADiagnostics: TLandrixGaebDiagnostics; const AWhy: string);
var
  V: TLandrixGaebDecimal;
  TooLarge: Boolean;
  Path: TLandrixGaebString;
  Msg: string;
  T: TLandrixGaebTotals;
begin
  if ACategory = nil then
    T := AAward.Totals
  else
    T := ACategory.Totals;
  if TotalOf(AAward, ACategory, nil, V, TooLarge) then
  begin
    T.SetValue(gtfTotal, V);
    Msg := AWhy + '; Total computed from the award';
  end
  else if TooLarge then
    Msg := AWhy + '; the sum does not fit Total, Total missing'
  else
    Msg := AWhy + '; the sum is unknown, Total missing';
  if ADiagnostics = nil then
    Exit;
  if ACategory = nil then
    Path := 'Award/BoQ/BoQInfo/Totals'
  else
    Path := ACategory.Path;
  ADiagnostics.AddAt('GAEB-PRC-009', gsWarning, Path, 0, 0, -1, Msg);
end;

{ Removes every totals block of the bill, its categories and lot groups
  (all values, VAT parts and totals of unit price components).
  DE: Entfernt jeden Summenblock des LV, seiner Bereiche und Losgruppen
  (alle Werte, Mehrwertsteueranteile und Summen der EP-Anteile). }
procedure ClearAllTotals(ABill: TLandrixGaebBillOfQuantities);
var
  I: Integer;
begin
  for I := 0 to ABill.NodeCount - 1 do
    if (ABill.Nodes(I) is TLandrixGaebCategory) and
      (TLandrixGaebCategory(ABill.Nodes(I)).Totals.SyntaxNode <> nil) then
      TLandrixGaebCategory(ABill.Nodes(I)).Totals.SyntaxNode.Clear;
  if ABill.Totals.SyntaxNode <> nil then
    ABill.Totals.SyntaxNode.Clear;
  for I := 0 to ABill.LotGroupCount - 1 do
    if ABill.LotGroups(I).SyntaxNode.HasTotals then
      ABill.LotGroups(I).SyntaxNode.Totals.Clear;
end;

{ Removes the prices of every item, sub description and markup item (unit
  prices and their components, UP110, price comparison values, discount,
  markup, totals); the VAT rate of the request stays.
  DE: Entfernt die Preise jeder Position, Unterbeschreibung und
  Zuschlagsposition (Einheitspreise und ihre Anteile, UP110,
  Preisspiegelwerte, Nachlass, Zuschlag, Gesamtbetraege); der
  Steuersatz der Anfrage bleibt. }
procedure ClearAllPrices(ABill: TLandrixGaebBillOfQuantities);
var
  I, K, N: Integer;
  Item: TLandrixGaebItem;
  Sub: TLandrixGaebSubDescription;
  Markup: TLandrixGaebXmlMarkupItem;
  Xml: TLandrixGaebXmlItem;
begin
  for I := 0 to ABill.NodeCount - 1 do
    if ABill.Nodes(I) is TLandrixGaebItem then
    begin
      Item := TLandrixGaebItem(ABill.Nodes(I));
      Item.ClearUP;
      for N := 1 to 6 do
        Item.ClearUPComp(N);
      Item.ClearDiscountPcnt;
      Item.ClearIT;
      Xml := TLandrixGaebXmlItem(Item.SyntaxNode);
      Xml.UP110.Clear;
      Xml.UPFrom.Clear;
      Xml.UPAvg.Clear;
      Xml.UPTo.Clear;
      Xml.UPWgFrom.Clear;
      Xml.UPWgAvg.Clear;
      Xml.UPWgTo.Clear;
      for K := 0 to Item.SubDescriptionCount - 1 do
      begin
        Sub := Item.SubDescriptions(K);
        Sub.ClearUP;
        for N := 1 to 6 do
          Sub.ClearUPComp(N);
      end;
    end
    else if ABill.Nodes(I) is TLandrixGaebMarkupItem then
    begin
      TLandrixGaebMarkupItem(ABill.Nodes(I)).ClearDiscountPcnt;
      Markup := TLandrixGaebXmlMarkupItem(ABill.Nodes(I).SyntaxNode);
      Markup.Markup.Clear;
      Markup.ITMarkup.Clear;
      Markup.IT.Clear;
    end;
end;

function LandrixGaebBuildAward(ARequest, ABid: TLandrixGaebBillOfQuantities;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebBillOfQuantities;
var
  Matching: TLandrixGaebMatching;
  I: Integer;
  M: TLandrixGaebMatch;
  Dirty: TLandrixGaebKeyArray;
  DirtyCount: Integer;
  Recompute, OnlyRequest, Ambiguous: TObjectList;
  LeftOut: Boolean;
begin
  if ARequest.Target.Phase <> gp83 then
    raise ELandrixGaebError.Create('the request of an award must be an X83');
  if ABid.Target.Phase <> gp84 then
    raise ELandrixGaebError.Create('the bid of an award must be an X84');
  { amounts of another currency cannot be taken over }
  if (CurrencyOf(ARequest) <> '') and (CurrencyOf(ABid) <> '') and
    (CurrencyOf(ARequest) <> CurrencyOf(ABid)) then
    raise ELandrixGaebError.Create('the bid is in another currency than the request');
  { the bid of another bill: BoQID names the bill; without it the OZ
    decide }
  if (BoQIDOf(ARequest) <> '') and (BoQIDOf(ABid) <> '') and (BoQIDOf(ARequest) <> BoQIDOf(ABid)) then
    raise ELandrixGaebError.Create('the bid belongs to another bill (BoQID differs)');
  Result := CopyAsAward(ARequest, ADiagnostics);
  Matching := nil;
  Dirty := nil;
  DirtyCount := 0;
  Recompute := nil;
  OnlyRequest := nil;
  Ambiguous := nil;
  try
    { prices and totals the request brought along (an imported bill
      keeps what its phase does not allow) are none of the award: they
      come from the bid only }
    ClearAllPrices(Result);
    ClearAllTotals(Result);
    Matching := TLandrixGaebMatching.Create(Result, ABid);
    Recompute := TObjectList.Create(False);
    OnlyRequest := TObjectList.Create(False);
    Ambiguous := TObjectList.Create(False);
    { elements of the bid that are left out: the totals above them are
      not the totals of the award }
    LeftOut := False;
    for I := 0 to Matching.Count - 1 do
    begin
      M := Matching.Entries(I);
      if (M.Right <> nil) and ((M.Kind in [gmkOnlyRight, gmkAmbiguous]) or
        ((M.Kind = gmkPair) and (M.Left.Kind <> M.Right.Kind))) then
      begin
        LeftOut := True;
        MarkLeftOut(Dirty, DirtyCount, M.Right);
      end;
    end;
    { a markup item keeps only its rate then (see CopyMarkup): the totals
      above it hold an amount the award does not have }
    if LeftOut then
      for I := 0 to Matching.Count - 1 do
      begin
        M := Matching.Entries(I);
        if (M.Kind = gmkPair) and (M.Right is TLandrixGaebMarkupItem) then
          MarkLeftOut(Dirty, DirtyCount, M.Right);
      end;
    SortKeys(Dirty, DirtyCount);
    for I := 0 to Matching.Count - 1 do
    begin
      M := Matching.Entries(I);
      case M.Kind of
        gmkPair:
          if M.Left.Kind <> M.Right.Kind then
            Warn(ADiagnostics, 'GAEB-PRC-003', M.Right,
              'item and markup item with the same OZ in request and bid; nothing taken over')
          else if M.Left is TLandrixGaebItem then
          begin
            if CopyItem(TLandrixGaebItem(M.Right), TLandrixGaebItem(M.Left)) > 0 then
              Warn(ADiagnostics, 'GAEB-PRC-010', M.Left,
                'number of a text complement of the bid not of the kind the request asks for; left out');
            { the caller decides whether an item not offered is awarded }
            if TLandrixGaebItem(M.Right).NotOffered then
              Warn(ADiagnostics, 'GAEB-PRC-008', M.Left, 'item marked as not offered in the bid');
          end
          else if M.Left is TLandrixGaebMarkupItem then
          begin
            if CopyMarkup(TLandrixGaebMarkupItem(M.Right), TLandrixGaebMarkupItem(M.Left), not LeftOut) > 0 then
              Warn(ADiagnostics, 'GAEB-PRC-010', M.Left,
                'number of a text complement of the bid not of the kind the request asks for; left out');
          end
          else if HasKey(Dirty, DirtyCount, M.Right.OZKey) then
            Recompute.Add(M.Left)
          else
            CopyTotals(TLandrixGaebCategory(M.Right).Totals, TLandrixGaebCategory(M.Left).Totals);
        gmkOnlyRight:
          Warn(ADiagnostics, 'GAEB-PRC-001', M.Right, 'element of the bid not in the request; nothing taken over');
        gmkAmbiguous:
          if M.Right <> nil then
            Warn(ADiagnostics, 'GAEB-PRC-002', M.Right, 'OZ ambiguous in request or bid; nothing taken over')
          else if M.Left is TLandrixGaebCategory then
            Ambiguous.Add(M.Left);
        gmkOnlyLeft:
          { only in the request: stays without prices; a category needs
            its Total in an X86 }
          if M.Left is TLandrixGaebCategory then
            OnlyRequest.Add(M.Left);
      else
      end;
    end;
    for I := 0 to Integer(Recompute.Count) - 1 do
      RecomputeTotal(Result, TLandrixGaebCategory(Recompute[I]), ADiagnostics,
        'totals of the bid not taken over: elements of the bid left out');
    for I := 0 to Integer(OnlyRequest.Count) - 1 do
      RecomputeTotal(Result, TLandrixGaebCategory(OnlyRequest[I]), ADiagnostics, 'category not in the bid');
    for I := 0 to Integer(Ambiguous.Count) - 1 do
      RecomputeTotal(Result, TLandrixGaebCategory(Ambiguous[I]), ADiagnostics,
        'OZ of the category ambiguous; totals of the bid not taken over');
    { an award without a bill has no sum (the empty root is no known 0) }
    if Result.Document.HasAward and Result.Document.Award.HasBoQ then
    begin
      if LeftOut then
        RecomputeTotal(Result, nil, ADiagnostics, 'totals of the bid not taken over: elements of the bid left out')
      else
        CopyTotals(ABid.Totals, Result.Totals);
    end;
    CopyParty(ABid.Contractor, Result.Contractor);
    { cash discount terms of the bidder are no part of the award by
      themselves }
    if (ADiagnostics <> nil) and ABid.Document.HasAward and ABid.Document.Award.HasAwardInfo and
      ABid.Document.Award.AwardInfo.HasCashDiscount then
      ADiagnostics.AddAt('GAEB-PRC-007', gsInformation, 'Award/AwardInfo/CashDiscount', 0, 0, -1,
        'cash discount of the bid not taken over; agree its terms in the award');
    for I := 0 to Result.NodeCount - 1 do
      if (Result.Nodes(I) is TLandrixGaebMarkupItem) and
        (not TLandrixGaebMarkupItem(Result.Nodes(I)).MarkupPcnt.HasValue or
        not TLandrixGaebMarkupItem(Result.Nodes(I)).ITMarkup.HasValue) then
        Warn(ADiagnostics, 'GAEB-PRC-004', Result.Nodes(I), 'markup item without Markup or ITMarkup');
  except
    Ambiguous.Free;
    OnlyRequest.Free;
    Recompute.Free;
    Matching.Free;
    Result.Free;
    raise;
  end;
  Ambiguous.Free;
  OnlyRequest.Free;
  Recompute.Free;
  Matching.Free;
end;

end.
