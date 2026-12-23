{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Reading DA11 files (quantity determination of REB-VB 23.003, edition
  2009: record 00 and records 11 of 80 columns) into the syntax model of
  the GAEB DA XML quantity determination (X31, 3.3 edition 2021-05).

  Mapping:
    record 00  columns 3-10 (order)       -> QtyDetermInfo/OrdDescr
               columns 11-16              '23.003', the number of the REB-VB
               columns 17-20 (edition)    -> QtyDetermInfo/MethodDescription
                                          (REB23003-2009; other editions are
                                          not read)
               columns 21-71 (heading)    -> QtyDetermInfo/ProjDescr
               columns 72-80 (OZ mask)    -> BoQ/BoQBkdn: one level per
                                          placeholder 1 to 4 (BoQLevel), P
                                          (Item) and I (Index); an empty mask
                                          is 1122PPPPI
    record 11  columns 3-11 (OZ)          -> the categories and the item
                                          (RNoPart per level of the mask,
                                          blanks read as zeros, RNoIndex);
                                          records of one OZ are one item,
                                          also when they do not follow each
                                          other (the item stands in its
                                          category, in the order of the first
                                          records there; a category stands
                                          where its first record stands)
               columns 12-80              -> QDetermItem/QTakeoff/@Row behind
                                          eleven blanks; the rows of an item
                                          in file order
    record 99                             accepted, not required, left out
  The rows are text: they are not evaluated. GAEBInfo/Date, which the
  schema requires and DA11 does not have, stays missing (GAEB-D11-001):
  set it before writing.

  Diagnostics (the messages name record types, columns and lines, never
  values):
    GAEB-D11-001 information  GAEBInfo/Date stays missing
    GAEB-D11-002 warning      records of another type than 00, 11 and 99,
                              left out
    GAEB-D11-003 error        record 11 with an OZ that is blank or does
                              not fit the mask, left out
    GAEB-D11-004 warning      control characters replaced by blanks
  and those of the record reader shared with GAEB 90 (GAEB-D90-FILE-001
  to 005: character set, line ends, record lengths, control bytes). Since
  1.7.0.

  DE: Lesen von DA11-Dateien (Mengenermittlung nach REB-VB 23.003, Ausgabe
  2009: Satz 00 und Saetze 11 zu 80 Spalten) in das Syntaxmodell der
  Mengenermittlung von GAEB DA XML (X31, 3.3 Ausgabe 2021-05).

  Abbildung:
    Satz 00  Spalten 3-10 (Auftrag)      -> QtyDetermInfo/OrdDescr
             Spalten 11-16               '23.003', die Nummer der REB-VB
             Spalten 17-20 (Ausgabe)     -> QtyDetermInfo/MethodDescription
                                         (REB23003-2009; andere Ausgaben
                                         werden nicht gelesen)
             Spalten 21-71 (Ueberschrift)-> QtyDetermInfo/ProjDescr
             Spalten 72-80 (OZ-Maske)    -> BoQ/BoQBkdn: eine Stufe je
                                         Platzhalter 1 bis 4 (BoQLevel), P
                                         (Item) und I (Index); eine leere
                                         Maske ist 1122PPPPI
    Satz 11  Spalten 3-11 (OZ)           -> die Bereiche und die Position
                                         (RNoPart je Stufe der Maske,
                                         Leerzeichen als Nullen gelesen,
                                         RNoIndex); Saetze einer OZ sind
                                         eine Position, auch wenn sie nicht
                                         aufeinander folgen (die Position
                                         steht in ihrem Bereich, in der
                                         Reihenfolge der ersten Saetze dort;
                                         ein Bereich steht, wo sein erster
                                         Satz steht)
             Spalten 12-80               -> QDetermItem/QTakeoff/@Row hinter
                                         elf Leerzeichen; die Zeilen einer
                                         Position in Dateireihenfolge
    Satz 99                              angenommen, nicht verlangt,
                                         ausgelassen
  Die Zeilen sind Text: sie werden nicht ausgerechnet. GAEBInfo/Date, das
  das Schema verlangt und DA11 nicht hat, bleibt fehlend (GAEB-D11-001):
  vor dem Schreiben setzen.

  Meldungen (sie nennen Satzarten, Spalten und Zeilen, nie Werte):
    GAEB-D11-001 Information  GAEBInfo/Date bleibt fehlend
    GAEB-D11-002 Warnung      Saetze einer anderen Art als 00, 11 und 99,
                              ausgelassen
    GAEB-D11-003 Fehler       Satz 11 mit einer OZ, die leer ist oder nicht
                              zur Maske passt, ausgelassen
    GAEB-D11-004 Warnung      Steuerzeichen durch Leerzeichen ersetzt
  und die des Satzlesers, den DA11 mit GAEB 90 teilt (GAEB-D90-FILE-001
  bis 005: Zeichensatz, Zeilenenden, Satzlaengen, Steuerbytes). Seit
  1.7.0. }

{ API: stable. Covered by semantic versioning from release 1.7 on.
  DE: API stabil, ab Release 1.7 von der semantischen Versionierung
  abgedeckt. }

unit LandrixGaebDA11Reader;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebDetect,
  LandrixGaebDA90Reader,
  LandrixGaebXmlModel;

type
  { Options for reading DA11. Always start from
    LandrixGaebDA11DefaultReadOptions and change single fields: later
    versions add fields.
    DE: Optionen fuer das Lesen von DA11. Immer mit
    LandrixGaebDA11DefaultReadOptions beginnen und einzelne Felder
    aendern: spaetere Versionen ergaenzen Felder. }
  TLandrixGaebDA11ReadOptions = record
    { Size limit in bytes; <= 0 means LandrixGaebDefaultMaxSize (default 0).
      DE: Groessengrenze in Byte; <= 0 bedeutet LandrixGaebDefaultMaxSize
      (Standard 0). }
    MaxSize: Int64;
    { Character set of the file, decided as for GAEB 90 (see
      TLandrixGaebDA90ReadOptions.Charset): gcsUnknown (default) decides
      from the bytes, gcsAnsi, gcsOem and gcsUnicode (UTF-8) are taken as
      given. The choice is reported as GAEB-D90-FILE-001.
      DE: Zeichensatz der Datei, bestimmt wie bei GAEB 90 (siehe
      TLandrixGaebDA90ReadOptions.Charset): gcsUnknown (Standard)
      entscheidet aus den Bytes, gcsAnsi, gcsOem und gcsUnicode (UTF-8)
      gelten wie angegeben. Die Wahl wird als GAEB-D90-FILE-001 gemeldet. }
    Charset: TLandrixGaebCharset;
    { Code page of OEM (default gocCp850), for the decision and for
      gcsOem.
      DE: Codepage von OEM (Standard gocCp850), fuer die Entscheidung und
      fuer gcsOem. }
    OemCodePage: TLandrixGaebOemCodePage;
  end;

{ The default options. DE: Die Standardoptionen. }
function LandrixGaebDA11DefaultReadOptions: TLandrixGaebDA11ReadOptions;

{ Reads a DA11 file held in Buffer into a new document the caller owns.
  ADetection describes the input (Format gfDA11, SourceVersion the
  edition of the REB-VB; its Target stays unknown), ATarget the returned
  document: GAEB DA XML 3.3, edition 2021-05, phase 31. ADiagnostics may
  be nil.
  Raises ELandrixGaebError for input larger than AOptions.MaxSize, input
  that is no DA11, an edition of the REB-VB other than 2009, an OZ mask
  that cannot be used and a second record 00. Other faults do not raise:
  they are reported in ADiagnostics; a record of another type and a
  record 11 with an unusable OZ are left out, control characters become
  blanks, short records are padded and long ones cut.
  DE: Liest eine DA11-Datei aus Buffer in ein neues Dokument, das dem
  Aufrufer gehoert. ADetection beschreibt die Eingabe (Format gfDA11,
  SourceVersion die Ausgabe der REB-VB; ihr Target bleibt unbekannt),
  ATarget das gelieferte Dokument: GAEB DA XML 3.3, Ausgabe 2021-05, Phase
  31. ADiagnostics darf nil sein. Loest ELandrixGaebError aus fuer
  Eingaben ueber AOptions.MaxSize, Eingaben, die kein DA11 sind, eine
  andere Ausgabe der REB-VB als 2009, eine unbrauchbare OZ-Maske und einen
  zweiten Satz 00. Andere Fehler loesen nichts aus: sie werden in
  ADiagnostics gemeldet; ein Satz anderer Art und ein Satz 11 mit
  unbrauchbarer OZ werden ausgelassen, Steuerzeichen werden zu
  Leerzeichen, kurze Saetze werden aufgefuellt und lange gekuerzt. }
function LandrixGaebDA11ReadBuffer(Buffer: Pointer; Size: Integer;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;

{ As LandrixGaebDA11ReadBuffer, from the position of AStream to its end;
  AStream must know its Size (a seekable stream), stays with the caller
  and is left at its end. The size limit is checked before anything is
  read.
  DE: Wie LandrixGaebDA11ReadBuffer, ab der Position von AStream bis zu
  seinem Ende; AStream muss seine Groesse kennen (ein positionierbarer
  Stream), bleibt beim Aufrufer und steht danach an seinem Ende. Die
  Groessengrenze wird geprueft, bevor etwas gelesen wird. }
function LandrixGaebDA11ReadStream(AStream: TStream;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;

{ As LandrixGaebDA11ReadStream for a file, also with the file errors of the
  runtime library (EFOpenError, EReadError).
  DE: Wie LandrixGaebDA11ReadStream fuer eine Datei, auch mit den
  Dateifehlern der Laufzeitbibliothek (EFOpenError, EReadError). }
function LandrixGaebDA11ReadFile(const AFileName: string;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;

implementation

uses
  LandrixXmlBase,
  LandrixGaebCharsets,
  LandrixGaebDA90Parser;

const
  RuleDate = 'GAEB-D11-001';
  RuleKind = 'GAEB-D11-002';
  RuleOZ = 'GAEB-D11-003';
  RuleControl = 'GAEB-D11-004';
  { record numbers are a rule of GAEB 90, DA11 has none }
  RuleD90Numbers = 'GAEB-BR-D90-002';
  { columns of the OZ in record 11 and of the mask in record 00 }
  OZLength = 9;
  OZColumn = 3;
  MaskColumn = 72;
  { the OZ structure of edition 1979, used for an empty mask }
  StandardMask = '1122PPPPI';

type
  { One part of the OZ mask: a level 1 to 4, the item number or the index. }
  TMaskPart = record
    Kind: Char;
    Start: Integer;
    Length: Integer;
  end;

  TMapper = class(TObject)
  private
    FDoc: TLandrixGaebDA90Document;
    FDiags: TLandrixGaebDiagnostics;
    FG: TLandrixGaebXmlGAEBQD;
    FParts: array of TMaskPart;
    { columns of the OZ the mask uses (the rest must be blank or zero) }
    FUsed: Integer;
    { categories ('C' + their OZ part) and items ('I' + OZ) found so far }
    FIndex: TStringList;
    FNextId: Integer;
    FControl: Integer;
    FControlLine: Integer;
    procedure Report(AIndex: Integer; const ARule: string; ASeverity: TLandrixGaebSeverity;
      const AMessage: string);
    function NewId(const APrefix: string): TLandrixGaebString;
    function Clean(AIndex: Integer; const S: TLandrixGaebString): TLandrixGaebString;
    procedure ReadMask(AHeader: Integer);
    procedure WriteBkdn;
    function NormalOZ(AIndex: Integer; out AOZ: string): Boolean;
    function ItemOf(const AOZ: string): TLandrixGaebXmlItemQD;
    procedure Row(AIndex: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    function Map(ADoc: TLandrixGaebDA90Document; ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebXmlGAEBQD;
  end;

function W(const S: string): TLandrixGaebString;
begin
  Result := LandrixXmlUtf8ToWide(LandrixXmlStringToUtf8(S));
end;

function TrimW(const S: TLandrixGaebString): TLandrixGaebString;
var
  A, B: Integer;
begin
  A := 1;
  B := Length(S);
  while (A <= B) and (S[A] = ' ') do
    Inc(A);
  while (B >= A) and (S[B] = ' ') do
    Dec(B);
  Result := Copy(S, A, B - A + 1);
end;

{ S as ASCII, other characters as '?'. }
function AsciiOf(const S: TLandrixGaebString): string;
var
  I: Integer;
begin
  Result := '';
  SetLength(Result, Length(S));
  for I := 1 to Length(S) do
    if Ord(S[I]) < 128 then
      Result[I] := Char(Ord(S[I]))
    else
      Result[I] := '?';
end;

function SizeLimit(AMaxSize: Int64): Int64;
begin
  Result := AMaxSize;
  if Result <= 0 then
    Result := LandrixGaebDefaultMaxSize;
  if Result > MaxInt then
    Result := MaxInt;
end;

procedure CheckSize(ASize, AMaxSize: Int64);
begin
  if ASize > SizeLimit(AMaxSize) then
    raise ELandrixGaebError.Create('input of ' + IntToStr(ASize) +
      ' bytes exceeds the size limit of ' + IntToStr(SizeLimit(AMaxSize)) + ' bytes');
end;

{ ---- TMapper ---- }

constructor TMapper.Create;
begin
  inherited Create;
  FIndex := TStringList.Create;
  FIndex.Sorted := True;
  FIndex.Duplicates := dupError;
end;

destructor TMapper.Destroy;
begin
  FIndex.Free;
  inherited Destroy;
end;

procedure TMapper.Report(AIndex: Integer; const ARule: string; ASeverity: TLandrixGaebSeverity;
  const AMessage: string);
var
  Line: Integer;
begin
  if FDiags = nil then
    Exit;
  Line := 0;
  if AIndex >= 0 then
    Line := FDoc.Line(AIndex);
  FDiags.AddAt(ARule, ASeverity, '', Line, 0, -1, AMessage);
end;

function TMapper.NewId(const APrefix: string): TLandrixGaebString;
begin
  Inc(FNextId);
  Result := W(APrefix + IntToStr(FNextId));
end;

{ S with the characters XML does not allow, and the control characters a
  normalised string does not hold, replaced by blanks: the columns stay. }
function TMapper.Clean(AIndex: Integer; const S: TLandrixGaebString): TLandrixGaebString;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if (Ord(Result[I]) < 32) or (Ord(Result[I]) = $FFFE) or (Ord(Result[I]) = $FFFF) then
    begin
      Result[I] := ' ';
      Inc(FControl);
      if FControlLine = 0 then
        FControlLine := FDoc.Line(AIndex);
    end;
end;

{ The OZ mask of record 00: levels 1 to 4 in ascending order, each a run of
  its digit, then the item number (a run of P), an index (one I) and zeros
  for the columns not used. }
procedure TMapper.ReadMask(AHeader: Integer);
var
  Mask: string;
  P, N, Last: Integer;
  C: Char;
  Ok: Boolean;

  procedure Add(AKind: Char; AStart, ALength: Integer);
  begin
    SetLength(FParts, Length(FParts) + 1);
    FParts[High(FParts)].Kind := AKind;
    FParts[High(FParts)].Start := AStart;
    FParts[High(FParts)].Length := ALength;
  end;

begin
  Mask := AsciiOf(FDoc.Field(AHeader, MaskColumn, MaskColumn + OZLength - 1));
  if Trim(Mask) = '' then
    Mask := StandardMask;
  SetLength(FParts, 0);
  P := 1;
  Last := 0;
  Ok := True;
  while (P <= OZLength) and (Mask[P] >= '1') and (Mask[P] <= '4') do
  begin
    C := Mask[P];
    if Ord(C) - Ord('0') <= Last then
      Ok := False;
    Last := Ord(C) - Ord('0');
    N := 0;
    while (P + N <= OZLength) and (Mask[P + N] = C) do
      Inc(N);
    Add(C, P, N);
    Inc(P, N);
  end;
  N := 0;
  while (P + N <= OZLength) and (Mask[P + N] = 'P') do
    Inc(N);
  if N = 0 then
    Ok := False
  else
    Add('P', P, N);
  Inc(P, N);
  if (P <= OZLength) and (Mask[P] = 'I') then
  begin
    Add('I', P, 1);
    Inc(P);
  end;
  FUsed := P - 1;
  while (P <= OZLength) and (Mask[P] = '0') do
    Inc(P);
  if not Ok or (P <= OZLength) then
    raise ELandrixGaebError.Create('DA11: the OZ mask in record 00 (columns 72 to 80) cannot be used');
end;

procedure TMapper.WriteBkdn;
var
  I: Integer;
  B: TLandrixGaebXmlBoQBkdn;
begin
  for I := 0 to Integer(Length(FParts)) - 1 do
  begin
    B := FG.QtyDeterm.BoQ.BoQBkdn.Add;
    B.Present := True;
    case FParts[I].Kind of
      'P': B.TypeElement := 'Item';
      'I': B.TypeElement := 'Index';
    else
      B.TypeElement := 'BoQLevel';
    end;
    B.LengthElement := W(IntToStr(FParts[I].Length));
    B.Num := 'Yes';
    if FParts[I].Kind = 'I' then
      { REB-VB 23.003: the index is a letter or a digit
        DE: REB-VB 23.003: der Index ist ein Buchstabe oder eine Ziffer }
      B.Num := 'No';
  end;
end;

{ The OZ of record AIndex with blanks read as zeros (REB-VB 23.003: leading
  zeros may be left out; an OZ of blanks only is not allowed); the index
  stays a blank when it is not given. False if the OZ is blank, holds
  something else than digits (index: a letter A to Z or a digit) or uses
  columns the mask leaves out.
  DE: Die OZ des Satzes AIndex, Leerzeichen als Nullen gelesen (REB-VB
  23.003: fuehrende Nullen duerfen fehlen; eine OZ nur aus Leerzeichen ist
  nicht erlaubt); der Index bleibt ein Leerzeichen, wenn er fehlt. False,
  wenn die OZ leer ist, anderes als Ziffern enthaelt (Index: ein Buchstabe
  A bis Z oder eine Ziffer) oder Spalten benutzt, die die Maske auslaesst. }
function TMapper.NormalOZ(AIndex: Integer; out AOZ: string): Boolean;
var
  I, K: Integer;
  C: Char;
begin
  AOZ := AsciiOf(FDoc.Field(AIndex, OZColumn, OZColumn + OZLength - 1));
  Result := Trim(AOZ) <> '';
  if not Result then
    Exit;
  for I := 0 to Integer(Length(FParts)) - 1 do
    for K := FParts[I].Start to FParts[I].Start + FParts[I].Length - 1 do
    begin
      C := AOZ[K];
      if FParts[I].Kind = 'I' then
      begin
        if not ((C = ' ') or ((C >= '0') and (C <= '9')) or ((C >= 'A') and (C <= 'Z'))) then
          Result := False;
      end
      else if C = ' ' then
        AOZ[K] := '0'
      else if (C < '0') or (C > '9') then
        Result := False;
    end;
  for K := FUsed + 1 to OZLength do
    if (AOZ[K] <> ' ') and (AOZ[K] <> '0') then
      Result := False;
  AOZ := Copy(AOZ, 1, FUsed);
end;

{ The item of an OZ, created with its categories when it is new. }
function TMapper.ItemOf(const AOZ: string): TLandrixGaebXmlItemQD;
var
  I, Found: Integer;
  Body: TLandrixGaebXmlBoQBodyQD;
  Ctgy: TLandrixGaebXmlBoQCtgyQD;
  Key, Part: string;
begin
  if FIndex.Find('I' + AOZ, Found) then
  begin
    Result := TLandrixGaebXmlItemQD(FIndex.Objects[Found]);
    Exit;
  end;
  Body := FG.QtyDeterm.BoQ.BoQBody;
  Result := nil;
  for I := 0 to Integer(Length(FParts)) - 1 do
  begin
    Part := Copy(AOZ, FParts[I].Start, FParts[I].Length);
    case FParts[I].Kind of
      '1'..'4':
        begin
          Key := 'C' + Copy(AOZ, 1, FParts[I].Start + FParts[I].Length - 1);
          if FIndex.Find(Key, Found) then
            Ctgy := TLandrixGaebXmlBoQCtgyQD(FIndex.Objects[Found])
          else
          begin
            Ctgy := Body.BoQCtgy.Add;
            Ctgy.Present := True;
            Ctgy.ID := NewId('LGC');
            Ctgy.RNoPart := W(Part);
            Ctgy.BoQBody.Present := True;
            FIndex.AddObject(Key, Ctgy);
          end;
          Body := Ctgy.BoQBody;
        end;
      'P':
        begin
          Body.Itemlist.Present := True;
          Result := Body.Itemlist.Item.Add;
          Result.Present := True;
          Result.ID := NewId('LGI');
          Result.RNoPart := W(Part);
          Result.QtyDeterm.Present := True;
          FIndex.AddObject('I' + AOZ, Result);
        end;
    else
      if (Result <> nil) and (Part <> ' ') then
        Result.RNoIndex := W(Part);
    end;
  end;
end;

procedure TMapper.Row(AIndex: Integer);
var
  OZ: string;
  Q: TLandrixGaebXmlQDetermItem;
begin
  if not NormalOZ(AIndex, OZ) then
  begin
    Report(AIndex, RuleOZ, gsError,
      'record 11: the OZ (columns 3 to 11) is blank or does not fit the OZ mask; record left out');
    Exit;
  end;
  Q := ItemOf(OZ).QtyDeterm.QDetermItem.Add;
  Q.Present := True;
  Q.QTakeoff.Present := True;
  { GAEB DA XML: the row has 80 characters, the first eleven (record type
    and OZ of REB-VB 23.003) are blanks, columns 12 to 80 are those of the
    DA11 record
    DE: GAEB DA XML: die Zeile hat 80 Zeichen, die ersten elf (Satzart und
    OZ der REB-VB 23.003) sind Leerzeichen, die Spalten 12 bis 80 sind die
    des DA11-Satzes }
  Q.QTakeoff.Row := W('           ') + Clean(AIndex, FDoc.Field(AIndex, 12, 80));
end;

function TMapper.Map(ADoc: TLandrixGaebDA90Document; ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebXmlGAEBQD;
var
  I, Header, Other, FirstOther: Integer;
  Kind: string;
  Info: TLandrixGaebXmlQtyDetermInfo;
begin
  FDoc := ADoc;
  FDiags := ADiagnostics;
  Header := -1;
  for I := 0 to FDoc.Count - 1 do
    if FDoc.Kind(I) = '00' then
    begin
      if Header >= 0 then
        raise ELandrixGaebError.Create('DA11: more than one record 00 (line ' + IntToStr(FDoc.Line(I)) +
          '); a file with several calculation sections is not read');
      Header := I;
    end;
  if Header < 0 then
    raise ELandrixGaebError.Create('DA11: record 00 missing');
  if AsciiOf(FDoc.Field(Header, 17, 20)) <> '2009' then
    raise ELandrixGaebError.Create(
      'DA11: only edition 2009 of REB-VB 23.003 is read (record 00, columns 17 to 20)');
  ReadMask(Header);
  FG := TLandrixGaebXmlGAEBQD.Create;
  try
    FG.GAEBInfo.Present := True;
    FG.GAEBInfo.Version := '3.3';
    FG.GAEBInfo.VersDate := '2021-05';
    FG.QtyDeterm.Present := True;
    FG.QtyDeterm.DP := '31';
    Info := FG.QtyDeterm.QtyDetermInfo;
    Info.Present := True;
    Info.MethodDescription := 'REB23003-2009';
    Info.OrdDescr := TrimW(Clean(Header, FDoc.Field(Header, 3, 10)));
    Info.ProjDescr := TrimW(Clean(Header, FDoc.Field(Header, 21, 71)));
    FG.QtyDeterm.BoQ.Present := True;
    FG.QtyDeterm.BoQ.ID := NewId('LGB');
    WriteBkdn;
    FG.QtyDeterm.BoQ.BoQBody.Present := True;
    Other := 0;
    FirstOther := -1;
    for I := 0 to FDoc.Count - 1 do
    begin
      Kind := FDoc.Kind(I);
      if Kind = '11' then
        Row(I)
      else if (Kind <> '00') and (Kind <> '99') then
      begin
        Inc(Other);
        if FirstOther < 0 then
          FirstOther := I;
      end;
    end;
    if Other > 0 then
      Report(FirstOther, RuleKind, gsWarning, IntToStr(Other) +
        ' record(s) of another type than 00, 11 and 99 left out (first in this line)');
    if (FControl > 0) and (FDiags <> nil) then
      FDiags.AddAt(RuleControl, gsWarning, '', FControlLine, 0, -1, IntToStr(FControl) +
        ' control character(s) replaced by blanks (first in this line)');
    Report(-1, RuleDate, gsInformation, 'GAEBInfo/Date (required, DA11 has none) stays missing');
    Result := FG;
    FG := nil;
  finally
    FG.Free;
  end;
end;

{ ---- entry points ---- }

function LandrixGaebDA11DefaultReadOptions: TLandrixGaebDA11ReadOptions;
begin
  Result.MaxSize := 0;
  Result.Charset := gcsUnknown;
  Result.OemCodePage := gocCp850;
end;

function LandrixGaebDA11ReadBuffer(Buffer: Pointer; Size: Integer;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;
var
  Own: TLandrixGaebDiagnostics;
  I: TLandrixGaebListIndex;
  D: TLandrixGaebDiagnostic;
  Doc: TLandrixGaebDA90Document;
  M: TMapper;
  Oem: TLandrixGaebCodePage;
begin
  ATarget := LandrixGaebTarget(gv33, ge2021_05, gp31);
  CheckSize(Size, AOptions.MaxSize);
  ADetection := LandrixGaebDetectBuffer(Buffer, Size, False, nil);
  if not ADetection.Accepted or (ADetection.Format <> gfDA11) then
    raise ELandrixGaebError.Create('input is not a readable DA11 file (record 00 of REB-VB 23.003 not found)');
  Oem := gcpCp850;
  if AOptions.OemCodePage = gocCp437 then
    Oem := gcpCp437;
  Doc := nil;
  Own := TLandrixGaebDiagnostics.Create;
  try
    Doc := LandrixGaebDA90Parse(Buffer, Size, AOptions.Charset, Oem, Own);
    if ADiagnostics <> nil then
      for I := 0 to Own.Count - 1 do
      begin
        D := Own[I];
        if D.RuleId <> RuleD90Numbers then
          ADiagnostics.AddAt(D.RuleId, D.Severity, D.Path, D.Line, D.Column, D.Offset, D.Message);
      end;
    M := TMapper.Create;
    try
      Result := M.Map(Doc, ADiagnostics);
    finally
      M.Free;
    end;
  finally
    Own.Free;
    Doc.Free;
  end;
end;

function LandrixGaebDA11ReadStream(AStream: TStream;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;
var
  Remaining: Int64;
  Buffer: AnsiString;
  Count: Integer;
begin
  Remaining := AStream.Size - AStream.Position;
  if Remaining < 0 then
    Remaining := 0;
  CheckSize(Remaining, AOptions.MaxSize);
  Count := Integer(Remaining);
  Buffer := '';
  SetLength(Buffer, Count);
  if Count > 0 then
    AStream.ReadBuffer(Buffer[1], Count);
  Result := LandrixGaebDA11ReadBuffer(Pointer(Buffer), Count, AOptions, ADiagnostics, ADetection, ATarget);
end;

function LandrixGaebDA11ReadFile(const AFileName: string;
  const AOptions: TLandrixGaebDA11ReadOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out ADetection: TLandrixGaebDetection; out ATarget: TLandrixGaebTarget): TLandrixGaebXmlGAEBQD;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LandrixGaebDA11ReadStream(Stream, AOptions, ADiagnostics, ADetection, ATarget);
  finally
    Stream.Free;
  end;
end;

end.
