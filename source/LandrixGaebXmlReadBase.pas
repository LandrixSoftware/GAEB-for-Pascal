{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Reading context of the generated GAEB DA XML reader
  (LandrixGaebXmlReader): wraps the pull reader of LandrixXml and reports
  what does not fit the schema without stopping. Reading is tolerant:
  unknown elements, elements of other namespaces, wrong order, repeated
  elements, invalid values and text in element-only content become
  diagnostics with element path, line and column; only XML that is not
  well-formed stops reading (ELandrixXmlError with position).

  Diagnostics (rule identifiers):
    GAEB-XML-001 error    unknown element (skipped)
    GAEB-XML-002 warning  elements or attributes of another namespace
                          (skipped; reported once per namespace; xmlns,
                          xml and xsi attributes are not reported)
    GAEB-XML-003 error    invalid value (for example a decimal that is no
                          xs:decimal or has more than 18 digits)
    GAEB-XML-004 error    element repeated where the schema allows one
                          (the repetition is skipped)
    GAEB-XML-005 error    element out of schema order (read anyway)
    GAEB-XML-006 error    unknown attribute (ignored)
    GAEB-XML-007 error    text in element-only content (kept as text node
                          in ordered child lists, otherwise dropped)
    GAEB-XML-008 error    element inside a simple element (skipped)
    GAEB-XML-009 info     GAEB DA XML 3.0/3.1: a list directly inside a
                          list, read into a new list item (li)
    GAEB-XML-010 warning  GAEB DA XML 3.0/3.1: element without counterpart
                          in later versions (Communication), not read

  A repeated group (for example CnstSite with its NotifSite) is split at
  its members only; a group that lacks its mandatory member is not reported
  here but by the check of the content model.

  DE: Lesekontext des generierten GAEB-DA-XML-Lesers
  (LandrixGaebXmlReader): kapselt den Pull-Reader von LandrixXml und meldet,
  was nicht zum Schema passt, ohne abzubrechen. Lesen ist tolerant:
  unbekannte Elemente, Elemente fremder Namespaces, falsche Reihenfolge,
  wiederholte Elemente, ungueltige Werte und Text in reinem Elementinhalt
  werden Meldungen mit Elementpfad, Zeile und Spalte; nur nicht
  wohlgeformtes XML bricht ab (ELandrixXmlError mit Position). Die
  Regelkennungen oben gelten unveraendert; die Texte sind englisch und
  enthalten keinen Dateiinhalt. GAEB DA XML 3.0/3.1 wird in dasselbe
  Modell gelesen (Namespace 200407); eine Liste direkt in einer Liste kommt
  in einen neuen Listenpunkt (GAEB-XML-009), Elemente ohne Gegenstueck in
  spaeteren Versionen werden mit GAEB-XML-010 uebersprungen. }

{ API: internal. May change in any release, also after 1.0; use the
  stable units instead (see README).
  DE: API: intern. Kann sich in jeder Version aendern, auch nach 1.0;
  stattdessen die stabilen Units verwenden (siehe README). }

unit LandrixGaebXmlReadBase;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  LandrixXmlBase,
  LandrixXmlReader,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebNameTable,
  LandrixGaebXmlBase;

const
  { Messages of one rule listed per read or check; the rest is counted.
    DE: Meldungen einer Regel je Lesen oder Pruefen; der Rest wird
    gezaehlt. }
  LandrixGaebMaxMessagesPerRule = 1000;

type
  { Lets at most AMax messages of each rule through and reports the rest
    with their number (Flush): a file with millions of faults must not
    give millions of messages, each with its path.
    DE: Laesst je Regel hoechstens AMax Meldungen durch und meldet den Rest
    mit seiner Anzahl (Flush): eine Datei mit Millionen Fehlern darf nicht
    Millionen Meldungen mit je ihrem Pfad ergeben. }
  TLandrixGaebRuleLimit = class(TObject)
  private
    FMax: Integer;
    FIds: array of string;
    FSeverities: array of TLandrixGaebSeverity;
    FCounts: array of Integer;
    FCount: Integer;
  public
    constructor Create(AMax: Integer);
    { True if the message may be listed; counts it in any case.
      DE: True, wenn die Meldung aufgefuehrt werden darf; zaehlt sie in
      jedem Fall. }
    function Allow(const ARuleId: string; ASeverity: TLandrixGaebSeverity): Boolean;
    { One message per rule with the number of messages not listed.
      DE: Eine Meldung je Regel mit der Anzahl der nicht aufgefuehrten. }
    procedure Flush(ADiagnostics: TLandrixGaebDiagnostics);
  end;

  { State of one read: the pull reader, the expected namespace and the
    diagnostics. Used by the generated reader only.
    DE: Zustand eines Lesevorgangs: Pull-Reader, erwarteter Namespace und
    Meldungen. Nur vom generierten Leser benutzt. }
  TLandrixGaebXmlReadContext = class(TObject)
  private
    FReader: TLandrixXmlReader;
    FNamespace: TLandrixXmlUtf8;
    FDiagnostics: TLandrixGaebDiagnostics;
    FForeign: TLandrixGaebNameTable;
    FLimit: TLandrixGaebRuleLimit;
    FLegacy: Boolean;
    FMixedParagraphs: Boolean;
    procedure Report(const ARuleId: string; ASeverity: TLandrixGaebSeverity;
      const AMessage: string);
    function NamespaceIsGaeb(const ASpan: TLandrixXmlSpan): Boolean;
    procedure ReportForeign(const ANamespace: TLandrixXmlUtf8);
    function IsPrjInfoChild: Boolean;
    procedure CheckNoAttributes;
    function ReadText: TLandrixXmlUtf8;
    procedure ReadDecimal(const AText: TLandrixXmlUtf8; var AValue: TLandrixGaebDecimal;
      const APath: TLandrixGaebString; ALine, AColumn: Integer; AOffset: Int64);
    procedure ReadDecimalText(const AText: TLandrixXmlUtf8; var AValue: TLandrixGaebDecimalText;
      const APath: TLandrixGaebString; ALine, AColumn: Integer; AOffset: Int64);
  public
    { AReader stands before or on the root element; ADiagnostics may be nil.
      DE: AReader steht vor oder auf dem Wurzelelement; ADiagnostics darf
      nil sein. }
    constructor Create(AReader: TLandrixXmlReader; const ANamespace: TLandrixXmlUtf8;
      ADiagnostics: TLandrixGaebDiagnostics);
    destructor Destroy; override;
    { Moves to the root start element; False if there is none.
      DE: Geht zum Start-Tag der Wurzel; False, wenn es keines gibt. }
    function MoveToRoot: Boolean;
    { Marks ANode as read: Present, ElementName.
      DE: Markiert ANode als gelesen: Present, ElementName. }
    procedure Enter(ANode: TLandrixGaebXmlNode);
    { Next token inside the element of depth ADepth; False on its end tag
      (or for an empty element).
      DE: Naechstes Token innerhalb des Elements der Tiefe ADepth; False
      bei dessen End-Tag (oder bei einem leeren Element). }
    function Next(ADepth: Integer): Boolean;
    { True if the current start element is in the GAEB namespace; otherwise
      it is reported (once per namespace) and skipped.
      DE: True, wenn das aktuelle Start-Element im GAEB-Namespace liegt;
      sonst wird es gemeldet (einmal je Namespace) und uebersprungen. }
    function IsGaeb: Boolean;
    { True if the local name of the current element is AName.
      DE: True, wenn der lokale Name des aktuellen Elements AName ist. }
    function NameIs(const AName: TLandrixXmlUtf8): Boolean;
    { Reports an unknown element and skips it. DE: Meldet ein unbekanntes
      Element und ueberspringt es. }
    procedure UnknownElement;
    { Reports a list directly inside a list (GAEB DA XML 3.0/3.1) that is
      read into a new list item.
      DE: Meldet eine Liste direkt in einer Liste (GAEB DA XML 3.0/3.1),
      die in einen neuen Listenpunkt gelesen wird. }
    procedure NestedList;
    { True when reading GAEB DA XML 3.0 or 3.1 (namespace 200407).
      DE: True beim Lesen von GAEB DA XML 3.0 oder 3.1 (Namespace 200407). }
    property Legacy: Boolean read FLegacy;
    { True for GAEB DA XML 3.0, whose paragraphs (p, tgpMLText) have mixed
      content: text in p is content, not an error. Set by the generated
      reader.
      DE: True fuer GAEB DA XML 3.0, dessen Absaetze (p, tgpMLText)
      gemischten Inhalt haben: Text in p ist Inhalt, kein Fehler. Vom
      generierten Leser gesetzt. }
    property MixedParagraphs: Boolean read FMixedParagraphs write FMixedParagraphs;
    { Reports the messages not listed (LandrixGaebMaxMessagesPerRule);
      called by the generated reader at the end.
      DE: Meldet die nicht aufgefuehrten Meldungen
      (LandrixGaebMaxMessagesPerRule); vom generierten Leser am Ende
      aufgerufen. }
    procedure Finish;
    { Text of mixed content (the current text node) as the value of a span
      (tgNormalizedString: a tab becomes a space, a run of white space
      with a line break one space); False for a text node that is only
      white space with a line break, which only lays out the file.
      DE: Text gemischten Inhalts (der aktuelle Textknoten) als Wert eines
      span (tgNormalizedString: ein Tabulator wird ein Leerzeichen, eine
      Folge von Leerraum mit Zeilenumbruch ein Leerzeichen); False fuer
      einen Textknoten nur aus Leerraum mit Zeilenumbruch, der nur die
      Datei gliedert. }
    function MixedText(out AText: TLandrixGaebString): Boolean;
    { True if the current text or CDATA token holds white space only: it
      lays out element content (as in the content model check).
      DE: True, wenn das aktuelle Text- oder CDATA-Token nur Leerraum
      enthaelt: es gliedert Elementinhalt (wie bei der Inhaltsmodell-
      pruefung). }
    function TextIsBlank: Boolean;
    { Checks the schema order: AIndex is the position of the element in its
      class, ASingle tells that it may occur once, AHave that it was already
      read. False for a repetition of a single element (also out of order),
      which is reported and skipped.
      DE: Prueft die Schemareihenfolge: AIndex ist die Position des
      Elements in seiner Klasse, ASingle sagt, dass es einmal vorkommen
      darf, AHave, dass es schon gelesen wurde. False bei der Wiederholung
      eines Einzelelements (auch ausserhalb der Reihenfolge); sie wird
      gemeldet und uebersprungen. }
    function Order(var ALast: Integer; AIndex: Integer; ASingle, AHave: Boolean): Boolean;
    { True if a member of a repeated group starts a new group.
      DE: True, wenn ein Glied einer wiederholten Gruppe eine neue Gruppe
      beginnt. }
    function NewGroup(ALast, AIndex: Integer; ASingle: Boolean): Boolean;
    { Text content of the current element of a simple type, read up to its
      end tag; attributes of it are reported (a simple type has none).
      DE: Textinhalt des aktuellen Elements eines einfachen Typs, gelesen
      bis zu seinem End-Tag; seine Attribute werden gemeldet (ein einfacher
      Typ hat keine). }
    function ElementText: TLandrixGaebString;
    { Text content as UTF-8. DE: Textinhalt als UTF-8. }
    function ElementTextUtf8: TLandrixXmlUtf8;
    { Reads a bounded decimal element; invalid values are reported.
      DE: Liest ein begrenztes Dezimalelement; ungueltige Werte werden
      gemeldet. }
    procedure ElementDecimal(var AValue: TLandrixGaebDecimal);
    { Reads an unbounded decimal element. DE: Liest ein unbegrenztes
      Dezimalelement. }
    procedure ElementDecimalText(var AValue: TLandrixGaebDecimalText);
    { Text content of an element with simple content and attributes (the
      attributes were read by the caller).
      DE: Textinhalt eines Elements mit einfachem Inhalt und Attributen
      (die Attribute hat der Aufrufer gelesen). }
    function ContentText: TLandrixGaebString;
    { Content as UTF-8. DE: Inhalt als UTF-8. }
    function ContentTextUtf8: TLandrixXmlUtf8;
    { Content as bounded decimal. DE: Inhalt als begrenzte Dezimalzahl. }
    procedure ContentDecimal(var AValue: TLandrixGaebDecimal);
    { Content as unbounded decimal. DE: Inhalt als unbegrenzte
      Dezimalzahl. }
    procedure ContentDecimalText(var AValue: TLandrixGaebDecimalText);
    { True if attribute AIndex has no namespace. Namespace declarations and
      xml/xsi attributes are no data; attributes of other namespaces are
      reported once per namespace (GAEB-XML-002).
      DE: True, wenn Attribut AIndex keinen Namespace hat.
      Namespace-Deklarationen und xml-/xsi-Attribute sind keine Daten;
      Attribute anderer Namespaces werden einmal je Namespace gemeldet
      (GAEB-XML-002). }
    function IsPlainAttribute(AIndex: Integer): Boolean;
    { True if attribute AIndex has the local name AName.
      DE: True, wenn Attribut AIndex den lokalen Namen AName hat. }
    function AttributeIs(AIndex: Integer; const AName: TLandrixXmlUtf8): Boolean;
    { Value of attribute AIndex. DE: Wert von Attribut AIndex. }
    function AttributeText(AIndex: Integer): TLandrixGaebString;
    { Bounded decimal attribute. DE: Begrenztes Dezimalattribut. }
    procedure AttributeDecimal(AIndex: Integer; var AValue: TLandrixGaebDecimal);
    { Unbounded decimal attribute. DE: Unbegrenztes Dezimalattribut. }
    procedure AttributeDecimalText(AIndex: Integer; var AValue: TLandrixGaebDecimalText);
    { Reports an unknown attribute. DE: Meldet ein unbekanntes Attribut. }
    procedure UnknownAttribute(AIndex: Integer);
    { Handles character data in element-only content: whitespace is
      ignored, other text is reported and, if AChildren is not nil, kept as
      text node.
      DE: Behandelt Zeichendaten in reinem Elementinhalt: Leerraum wird
      ignoriert, anderer Text gemeldet und, wenn AChildren nicht nil ist,
      als Textknoten behalten. }
    procedure TextInElementContent(AChildren: TLandrixGaebXmlNodeList);
    { The pull reader. DE: Der Pull-Reader. }
    property Reader: TLandrixXmlReader read FReader;
  end;

{ Capacity for a growing text buffer that must hold ANeeded bytes: about
  twice as much, without an Integer overflow near MaxInt.
  DE: Kapazitaet fuer einen wachsenden Textpuffer, der ANeeded Bytes
  aufnehmen muss: etwa das Doppelte, ohne Integer-Ueberlauf nahe MaxInt. }
function LandrixGaebGrowCapacity(ANeeded: Integer): Integer;

implementation

{ TLandrixGaebRuleLimit }

constructor TLandrixGaebRuleLimit.Create(AMax: Integer);
begin
  inherited Create;
  FMax := AMax;
end;

function TLandrixGaebRuleLimit.Allow(const ARuleId: string; ASeverity: TLandrixGaebSeverity): Boolean;
var
  I: Integer;
begin
  { the rules come from the code, not from the file: a few }
  I := 0;
  while (I < FCount) and (FIds[I] <> ARuleId) do
    Inc(I);
  if I = FCount then
  begin
    if FCount >= Length(FIds) then
    begin
      SetLength(FIds, 2 * FCount + 8);
      SetLength(FSeverities, 2 * FCount + 8);
      SetLength(FCounts, 2 * FCount + 8);
    end;
    FIds[I] := ARuleId;
    FSeverities[I] := ASeverity;
    FCounts[I] := 0;
    Inc(FCount);
  end;
  if FCounts[I] < MaxInt then
    Inc(FCounts[I]);
  Result := FCounts[I] <= FMax;
end;

procedure TLandrixGaebRuleLimit.Flush(ADiagnostics: TLandrixGaebDiagnostics);
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
    if FCounts[I] > FMax then
    begin
      if ADiagnostics <> nil then
        ADiagnostics.AddDiagnostic(FIds[I], FSeverities[I], IntToStr(FCounts[I] - FMax) +
          ' further message(s) of this rule not listed');
      FCounts[I] := FMax;
    end;
end;

function LandrixGaebGrowCapacity(ANeeded: Integer): Integer;
begin
  if ANeeded > (MaxInt - 64) div 2 then
    { still geometric towards MaxInt, so that many small pieces after a
      large one do not copy the buffer each time }
    Result := ANeeded + (MaxInt - ANeeded) div 2
  else
    Result := 2 * ANeeded + 64;
end;

const
  NamespaceXmlns = 'http://www.w3.org/2000/xmlns/';
  NamespaceXml = 'http://www.w3.org/XML/1998/namespace';
  NamespaceXsi = 'http://www.w3.org/2001/XMLSchema-instance';

{ TLandrixGaebXmlReadContext }

constructor TLandrixGaebXmlReadContext.Create(AReader: TLandrixXmlReader;
  const ANamespace: TLandrixXmlUtf8; ADiagnostics: TLandrixGaebDiagnostics);
begin
  inherited Create;
  FReader := AReader;
  FNamespace := ANamespace;
  FDiagnostics := ADiagnostics;
  FForeign := TLandrixGaebNameTable.Create;
  FLimit := TLandrixGaebRuleLimit.Create(LandrixGaebMaxMessagesPerRule);
  FLegacy := ANamespace = 'http://www.gaeb.de/GAEB_DA_XML/200407';
end;

destructor TLandrixGaebXmlReadContext.Destroy;
begin
  FLimit.Free;
  FForeign.Free;
  inherited Destroy;
end;

procedure TLandrixGaebXmlReadContext.Report(const ARuleId: string;
  ASeverity: TLandrixGaebSeverity; const AMessage: string);
begin
  if (FDiagnostics <> nil) and FLimit.Allow(ARuleId, ASeverity) then
    FDiagnostics.AddAt(ARuleId, ASeverity, FReader.ElementPathW, FReader.Line,
      FReader.Column, FReader.Offset, AMessage);
end;

procedure TLandrixGaebXmlReadContext.Finish;
begin
  FLimit.Flush(FDiagnostics);
end;

function TLandrixGaebXmlReadContext.NamespaceIsGaeb(const ASpan: TLandrixXmlSpan): Boolean;
begin
  Result := LandrixXmlSpanEquals(ASpan, FNamespace);
end;

function TLandrixGaebXmlReadContext.MoveToRoot: Boolean;
begin
  Result := FReader.TokenType = xttStartElement;
  while not Result and FReader.Read do
    Result := FReader.TokenType = xttStartElement;
end;

procedure TLandrixGaebXmlReadContext.Enter(ANode: TLandrixGaebXmlNode);
begin
  ANode.Present := True;
  ANode.ElementName := FReader.LocalNameUtf8;
end;

function TLandrixGaebXmlReadContext.Next(ADepth: Integer): Boolean;
begin
  Result := FReader.Read and
    not ((FReader.TokenType = xttEndElement) and (FReader.Depth = ADepth));
end;

procedure TLandrixGaebXmlReadContext.ReportForeign(const ANamespace: TLandrixXmlUtf8);
begin
  { namespaces compare as written (a search tree: logarithmic for any
    number of them); in the message escaped and cut, since the file may
    hold long ones with line breaks }
  if not FForeign.Add(LandrixXmlUtf8ToWide(ANamespace), 0) then
    Exit;
  if ANamespace = '' then
    Report('GAEB-XML-002', gsWarning, 'elements without namespace skipped')
  else
    Report('GAEB-XML-002', gsWarning, 'elements or attributes of namespace ' +
      LandrixXmlEscapeForMessage(ANamespace, 80) + ' skipped');
end;

function TLandrixGaebXmlReadContext.IsGaeb: Boolean;
begin
  Result := NamespaceIsGaeb(FReader.NamespaceUriSpan);
  if Result then
    Exit;
  ReportForeign(FReader.NamespaceUriUtf8);
  FReader.Skip;
end;

function TLandrixGaebXmlReadContext.NameIs(const AName: TLandrixXmlUtf8): Boolean;
begin
  Result := LandrixXmlSpanEquals(FReader.LocalNameSpan, AName);
end;

procedure TLandrixGaebXmlReadContext.UnknownElement;
begin
  { an element of GAEB DA XML 3.0/3.1 that later versions dropped }
  if FLegacy and NameIs('Communication') and IsPrjInfoChild then
    Report('GAEB-XML-010', gsWarning, 'element Communication of an older schema version has no ' +
      'counterpart in later versions; not read')
  else
    Report('GAEB-XML-001', gsError, 'unknown element ' +
      LandrixXmlEscapeForMessage(FReader.LocalNameUtf8, 40) + ' skipped');
  FReader.Skip;
end;

{ True if the current element is a child of GAEB/PrjInfo (local names; the
  path may carry prefixes). }
function TLandrixGaebXmlReadContext.IsPrjInfoChild: Boolean;
var
  Path: string;
  Steps: TStringList;
  I, P: Integer;
begin
  Path := LandrixXmlUtf8ToString(FReader.ElementPathUtf8);
  Steps := TStringList.Create;
  try
    { '/GAEB/PrjInfo/Communication' gives '', GAEB, PrjInfo, Communication }
    while Path <> '' do
    begin
      P := Pos('/', Path);
      if P = 0 then
      begin
        Steps.Add(Path);
        Path := '';
      end
      else
      begin
        Steps.Add(Copy(Path, 1, P - 1));
        Delete(Path, 1, P);
      end;
    end;
    for I := 0 to Steps.Count - 1 do
    begin
      P := Pos(':', Steps[I]);
      if P > 0 then
        Steps[I] := Copy(Steps[I], P + 1, MaxInt);
    end;
    Result := (Steps.Count = 4) and (Steps[1] = 'GAEB') and (Steps[2] = 'PrjInfo');
  finally
    Steps.Free;
  end;
end;

procedure TLandrixGaebXmlReadContext.NestedList;
begin
  Report('GAEB-XML-009', gsInformation, 'list directly inside a list (older schema version) read ' +
    'into a new list item');
end;

function TLandrixGaebXmlReadContext.Order(var ALast: Integer; AIndex: Integer;
  ASingle, AHave: Boolean): Boolean;
begin
  Result := True;
  if ASingle and ((AIndex = ALast) or AHave) then
  begin
    Report('GAEB-XML-004', gsError, 'element ' +
      LandrixXmlUtf8ToString(FReader.LocalNameUtf8) + ' repeated; repetition skipped');
    FReader.Skip;
    Result := False;
  end
  else if AIndex < ALast then
    Report('GAEB-XML-005', gsError, 'element ' +
      LandrixXmlUtf8ToString(FReader.LocalNameUtf8) + ' out of schema order')
  else
    ALast := AIndex;
end;

function TLandrixGaebXmlReadContext.NewGroup(ALast, AIndex: Integer; ASingle: Boolean): Boolean;
begin
  Result := (AIndex < ALast) or ((AIndex = ALast) and ASingle);
end;

procedure TLandrixGaebXmlReadContext.CheckNoAttributes;
var
  I: Integer;
begin
  for I := 0 to FReader.AttributeCount - 1 do
    if IsPlainAttribute(I) then
      UnknownAttribute(I);
end;

function TLandrixGaebXmlReadContext.ReadText: TLandrixXmlUtf8;
var
  D, Len, N: Integer;
  V: TLandrixXmlUtf8;
begin
  { the pieces (text, CDATA) collected in a buffer grown by doubling: many
    pieces must not copy the text each time }
  Result := '';
  Len := 0;
  D := FReader.Depth;
  while Next(D) do
    case FReader.TokenType of
      xttText, xttCData:
        begin
          V := FReader.ValueUtf8;
          N := Length(V);
          if N > 0 then
          begin
            if Len + N > Length(Result) then
              SetLength(Result, LandrixGaebGrowCapacity(Len + N));
            Move(V[1], Result[Len + 1], N);
            Inc(Len, N);
          end;
        end;
      xttStartElement:
        begin
          Report('GAEB-XML-008', gsError, 'element ' +
            LandrixXmlEscapeForMessage(FReader.LocalNameUtf8, 40) + ' inside a simple element skipped');
          FReader.Skip;
        end;
    else
      ;
    end;
  SetLength(Result, Len);
end;

function TLandrixGaebXmlReadContext.ElementTextUtf8: TLandrixXmlUtf8;
begin
  CheckNoAttributes;
  Result := ReadText;
end;

function TLandrixGaebXmlReadContext.ElementText: TLandrixGaebString;
begin
  Result := LandrixXmlUtf8ToWide(ElementTextUtf8);
end;

function TLandrixGaebXmlReadContext.ContentTextUtf8: TLandrixXmlUtf8;
begin
  Result := ReadText;
end;

function TLandrixGaebXmlReadContext.ContentText: TLandrixGaebString;
begin
  Result := LandrixXmlUtf8ToWide(ReadText);
end;

procedure TLandrixGaebXmlReadContext.ReadDecimal(const AText: TLandrixXmlUtf8;
  var AValue: TLandrixGaebDecimal; const APath: TLandrixGaebString; ALine, AColumn: Integer;
  AOffset: Int64);
begin
  if not AValue.TrySetText(AText) and (FDiagnostics <> nil) and FLimit.Allow('GAEB-XML-003', gsError) then
    FDiagnostics.AddAt('GAEB-XML-003', gsError, APath, ALine, AColumn, AOffset,
      'invalid decimal (not xs:decimal or more than 18 digits); value dropped');
end;

procedure TLandrixGaebXmlReadContext.ReadDecimalText(const AText: TLandrixXmlUtf8;
  var AValue: TLandrixGaebDecimalText; const APath: TLandrixGaebString; ALine, AColumn: Integer;
  AOffset: Int64);
begin
  if not AValue.TrySetText(AText) and (FDiagnostics <> nil) and FLimit.Allow('GAEB-XML-003', gsError) then
    FDiagnostics.AddAt('GAEB-XML-003', gsError, APath, ALine, AColumn, AOffset,
      'invalid decimal (not xs:decimal); value dropped');
end;

procedure TLandrixGaebXmlReadContext.ElementDecimal(var AValue: TLandrixGaebDecimal);
var
  Line, Column: Integer;
  Offset: Int64;
  Path: TLandrixGaebString;
begin
  Line := FReader.Line;
  Column := FReader.Column;
  Offset := FReader.Offset;
  Path := FReader.ElementPathW;
  ReadDecimal(ElementTextUtf8, AValue, Path, Line, Column, Offset);
end;

procedure TLandrixGaebXmlReadContext.ElementDecimalText(var AValue: TLandrixGaebDecimalText);
var
  Line, Column: Integer;
  Offset: Int64;
  Path: TLandrixGaebString;
begin
  Line := FReader.Line;
  Column := FReader.Column;
  Offset := FReader.Offset;
  Path := FReader.ElementPathW;
  ReadDecimalText(ElementTextUtf8, AValue, Path, Line, Column, Offset);
end;

procedure TLandrixGaebXmlReadContext.ContentDecimal(var AValue: TLandrixGaebDecimal);
var
  Line, Column: Integer;
  Offset: Int64;
  Path: TLandrixGaebString;
begin
  Line := FReader.Line;
  Column := FReader.Column;
  Offset := FReader.Offset;
  Path := FReader.ElementPathW;
  ReadDecimal(ContentTextUtf8, AValue, Path, Line, Column, Offset);
end;

procedure TLandrixGaebXmlReadContext.ContentDecimalText(var AValue: TLandrixGaebDecimalText);
var
  Line, Column: Integer;
  Offset: Int64;
  Path: TLandrixGaebString;
begin
  Line := FReader.Line;
  Column := FReader.Column;
  Offset := FReader.Offset;
  Path := FReader.ElementPathW;
  ReadDecimalText(ContentTextUtf8, AValue, Path, Line, Column, Offset);
end;

function TLandrixGaebXmlReadContext.IsPlainAttribute(AIndex: Integer): Boolean;
var
  Ns: TLandrixXmlUtf8;
begin
  Result := FReader.AttributeNamespaceUriSpan(AIndex).Len = 0;
  if Result then
    Exit;
  Ns := FReader.AttributeNamespaceUriUtf8(AIndex);
  if (Ns <> NamespaceXmlns) and (Ns <> NamespaceXml) and (Ns <> NamespaceXsi) then
    ReportForeign(Ns);
end;

function TLandrixGaebXmlReadContext.AttributeIs(AIndex: Integer;
  const AName: TLandrixXmlUtf8): Boolean;
begin
  Result := LandrixXmlSpanEquals(FReader.AttributeLocalNameSpan(AIndex), AName);
end;

function TLandrixGaebXmlReadContext.AttributeText(AIndex: Integer): TLandrixGaebString;
begin
  Result := FReader.AttributeValueW(AIndex);
end;

procedure TLandrixGaebXmlReadContext.AttributeDecimal(AIndex: Integer;
  var AValue: TLandrixGaebDecimal);
begin
  if not AValue.TrySetText(FReader.AttributeValueUtf8(AIndex)) then
    Report('GAEB-XML-003', gsError, 'invalid decimal in attribute ' +
      LandrixXmlUtf8ToString(FReader.AttributeLocalNameUtf8(AIndex)) + '; value dropped');
end;

procedure TLandrixGaebXmlReadContext.AttributeDecimalText(AIndex: Integer;
  var AValue: TLandrixGaebDecimalText);
begin
  if not AValue.TrySetText(FReader.AttributeValueUtf8(AIndex)) then
    Report('GAEB-XML-003', gsError, 'invalid decimal in attribute ' +
      LandrixXmlUtf8ToString(FReader.AttributeLocalNameUtf8(AIndex)) + '; value dropped');
end;

procedure TLandrixGaebXmlReadContext.UnknownAttribute(AIndex: Integer);
begin
  Report('GAEB-XML-006', gsError, 'unknown attribute ' +
    LandrixXmlEscapeForMessage(FReader.AttributeLocalNameUtf8(AIndex), 40) + ' ignored');
end;

function TLandrixGaebXmlReadContext.MixedText(out AText: TLandrixGaebString): Boolean;
var
  S: TLandrixGaebString;
  I, J, N: Integer;
  HasBreak, RunBreak: Boolean;
begin
  S := FReader.ValueW;
  AText := '';
  SetLength(AText, Length(S));
  N := 0;
  HasBreak := False;
  I := 1;
  while I <= Length(S) do
    if (S[I] = ' ') or (S[I] = #9) or (S[I] = #10) or (S[I] = #13) then
    begin
      { a run of white space: with a line break it lays out the file and
        becomes one space, else each character becomes a space }
      J := I;
      RunBreak := False;
      while (J <= Length(S)) and ((S[J] = ' ') or (S[J] = #9) or (S[J] = #10) or (S[J] = #13)) do
      begin
        if (S[J] = #10) or (S[J] = #13) then
          RunBreak := True;
        Inc(J);
      end;
      if RunBreak then
      begin
        HasBreak := True;
        Inc(N);
        AText[N] := ' ';
      end
      else
        while I < J do
        begin
          Inc(N);
          AText[N] := ' ';
          Inc(I);
        end;
      I := J;
    end
    else
    begin
      Inc(N);
      AText[N] := S[I];
      Inc(I);
    end;
  SetLength(AText, N);
  Result := not (HasBreak and FReader.IsWhitespace);
end;

function TLandrixGaebXmlReadContext.TextIsBlank: Boolean;
var
  S: TLandrixXmlUtf8;
  I: Integer;
begin
  Result := FReader.IsWhitespace;
  if Result or (FReader.TokenType <> xttCData) then
    Exit;
  { the reader does not tell white space for CDATA }
  S := FReader.ValueUtf8;
  for I := 1 to Length(S) do
    if not (S[I] in [' ', #9, #10, #13]) then
      Exit;
  Result := True;
end;

procedure TLandrixGaebXmlReadContext.TextInElementContent(AChildren: TLandrixGaebXmlNodeList);
var
  Node: TLandrixGaebXmlTextNode;
begin
  if TextIsBlank then
    Exit;
  if AChildren <> nil then
  begin
    Node := TLandrixGaebXmlTextNode.Create;
    Node.Present := True;
    Node.Text := FReader.ValueW;
    AChildren.AddNode(Node);
    Report('GAEB-XML-007', gsError, 'text in element-only content kept as text node');
  end
  else
    Report('GAEB-XML-007', gsError, 'text in element-only content dropped');
end;

end.
