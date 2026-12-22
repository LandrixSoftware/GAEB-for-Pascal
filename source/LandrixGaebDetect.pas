{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ Detection of the format family (GAEB DA XML, GAEB DA 2000, GAEB 90) from
  the content, never from the file extension, and for GAEB DA XML of the
  target (version, schema edition, exchange phase). Only the beginning of
  the input is examined; a file larger than the size limit is rejected
  before anything is read.

  DE: Erkennung der Formatfamilie (GAEB DA XML, GAEB DA 2000, GAEB 90) am
  Inhalt, nie an der Dateiendung, und bei GAEB DA XML der Zielangabe
  (Version, Schema-Ausgabe, Austauschphase). Untersucht wird nur der Anfang
  der Eingabe; eine Datei ueber der Groessengrenze wird abgewiesen, bevor
  etwas gelesen wird.

  Diagnostics (rule identifiers):
    GAEB-DET-001 fatal    input larger than the size limit
    GAEB-DET-002 fatal    empty input or format not recognised
    GAEB-DET-003 error    XML with a document type declaration (rejected)
    GAEB-DET-004 error    XML root element is not GAEB
    GAEB-DET-005 error    XML namespace is not a known GAEB namespace
    GAEB-DET-006 warning  DP does not match the namespace phase
    GAEB-DET-007 warning  GAEBInfo/Version does not match the namespace
    GAEB-DET-008 fatal    XML is not well-formed
    GAEB-DET-009 warning  DP or GAEBInfo/Version not found at the beginning
    GAEB-DET-010 information  schema edition not recognised from VersDate
    GAEB-DET-011 warning  DP, Version or VersDate holds child elements instead
                          of a value (not used for the detection)
    GAEB-DET-012 warning  GAEB DA 2000: GAEBInfo/Version missing, not found at
                          the beginning, unusable or not 1.0/1.1/1.2
    GAEB-DET-013 warning  GAEB DA 2000: DP missing, not found at the
                          beginning, unusable or no GAEB DA 2000 phase
    GAEB-DET-014 information  GAEB DA 2000: GAEBInfo/Zeichensatz missing
                          (ANSI is assumed in practice; the reader decides)
    GAEB-DET-015 warning  GAEB DA 2000: Zeichensatz UNICODE (encoding not
                          defined), unknown, unusable or not found at the
                          beginning
    GAEB-DET-016 warning  GAEB 90: record 00 missing or not found at the
                          beginning, or its DP no two digits

  A value of the GAEB DA 2000 header is taken only when it is 1 to 16
  letters, digits or dots on one line; anything else is reported as
  unusable and left empty, so no file content reaches the result. Of GAEB
  90 only DP and VERSDTA of the first record 00 are taken, each only as
  two digits.
  DE: Ein Wert aus dem Kopf von GAEB DA 2000 wird nur uebernommen, wenn er
  aus 1 bis 16 Buchstaben, Ziffern oder Punkten auf einer Zeile besteht;
  alles andere wird als unbrauchbar gemeldet und bleibt leer, damit kein
  Dateiinhalt ins Ergebnis gelangt. Von GAEB 90 werden nur DP und VERSDTA
  des ersten Satzes 00 uebernommen, jeweils nur als zwei Ziffern.

  DE: Die Meldungen oben haben dieselben Regelkennungen; die Texte sind
  englisch und enthalten keinen Dateiinhalt. }

{ API: stable. Covered by semantic versioning from release 1.0 on.
  DE: API: stabil. Ab Version 1.0 durch die semantische Versionierung
  abgedeckt. }

unit LandrixGaebDetect;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  LandrixXmlBase,
  LandrixGaebTypes,
  LandrixGaebDiagnostics;

const
  { Default size limit for a GAEB file (bytes).
    DE: Standard-Groessengrenze fuer eine GAEB-Datei (Byte). }
  LandrixGaebDefaultMaxSize = 256 * 1024 * 1024;

type
  { Format family. Later releases add values: handle
    unknown values in an else branch and do not store ordinal values.
    DE: Formatfamilie. Spaetere Versionen ergaenzen Werte:
    unbekannte Werte in einem else-Zweig behandeln, keine Ordinalwerte
    speichern. gfDA11 (since 1.7.0): a quantity determination of REB-VB
    23.003 in records of 80 columns (record 00 naming the REB-VB, records
    11), read by LandrixGaebDA11Reader.
    DE: gfDA11 (seit 1.7.0): eine Mengenermittlung nach REB-VB 23.003 in
    Saetzen zu 80 Spalten (Satz 00 mit der Nummer der REB-VB, Saetze 11),
    gelesen von LandrixGaebDA11Reader. }
  TLandrixGaebFormat = (gfUnknown, gfXml, gfDA2000, gfDA90, gfDA11);

  { Result of a detection. Target is set for GAEB DA XML only; its fields
    stay unknown where the input does not tell. Accepted is False when the
    input must not be processed (size limit, document type declaration,
    not well-formed, unknown format, root element not GAEB, unknown
    namespace).
    DE: Ergebnis einer Erkennung. Target wird nur bei GAEB DA XML gesetzt;
    Felder bleiben unbekannt, wo die Eingabe nichts sagt. Accepted ist
    False, wenn die Eingabe nicht verarbeitet werden darf (Groessengrenze,
    Dokumenttyp-Deklaration, nicht wohlgeformt, Format unbekannt,
    Wurzelelement nicht GAEB, Namespace unbekannt). }
  TLandrixGaebDetection = record
    Format: TLandrixGaebFormat;
    Target: TLandrixGaebTarget;
    { Namespace URI of the XML root element. DE: Namespace-URI des
      XML-Wurzelelements. }
    Namespace: TLandrixXmlUtf8;
    Accepted: Boolean;
    { GAEB DA 2000: GAEBInfo/Version as found ('1.0', '1.1', '1.2');
      GAEB 90 (since 1.4.0): VERSDTA of the first record 00 as found
      ('90'); DA11 (since 1.7.0): the edition of the REB-VB in record 00
      as found ('2009'); '' when missing or unusable, and for GAEB DA
      XML. Since 1.3.0.
      DE: GAEB DA 2000: GAEBInfo/Version wie gefunden; GAEB 90 (seit
      1.4.0): VERSDTA des ersten Satzes 00 wie gefunden ('90'); DA11 (seit
      1.7.0): die Ausgabe der REB-VB im Satz 00 wie gefunden ('2009'); ''
      wenn sie fehlt oder unbrauchbar ist, und bei GAEB DA XML. Seit 1.3.0. }
    SourceVersion: string;
    { GAEB DA 2000: DP of the main object; GAEB 90 (since 1.4.0): DP of
      the first record 00; as found ('83', '88'), also for phases this library does not
      read; '' when missing or unusable, and for GAEB DA XML. Since 1.3.0.
      DE: GAEB DA 2000: DP des Hauptobjekts; GAEB 90 (seit 1.4.0): DP des
      ersten Satzes 00; wie gefunden, auch fuer Phasen, die die Bibliothek nicht
      liest; '' wenn er fehlt oder unbrauchbar ist, und bei GAEB DA XML.
      Seit 1.3.0. }
    SourcePhase: string;
    { GAEB DA 2000 only: declared character set; gcsUnknown when missing,
      unknown or not found at the beginning. GAEB 90 declares none: always
      gcsUnknown (the reader decides from the bytes and reports its
      choice as GAEB-D90-FILE-001). Since 1.3.0.
      DE: Nur GAEB DA 2000: angegebener Zeichensatz; gcsUnknown, wenn er
      fehlt, unbekannt ist oder am Anfang nicht gefunden wurde. GAEB 90
      gibt keinen an: immer gcsUnknown (der Leser entscheidet aus den
      Bytes und meldet seine Wahl als GAEB-D90-FILE-001). Seit 1.3.0. }
    SourceCharset: TLandrixGaebCharset;
  end;

{ Format family from the first bytes only (BOM and leading white space are
  skipped). DE: Formatfamilie nur aus den ersten Bytes (BOM und fuehrender
  Leerraum werden uebersprungen). }
function LandrixGaebDetectFormat(Buffer: Pointer; Size: Integer): TLandrixGaebFormat;

{ Detection on a buffer that holds the whole input, or only its beginning
  when AIsPrefix is True: then a character or element cut off at the end of
  the buffer is not reported as an error. ADiagnostics may be nil.
  DE: Erkennung auf einem Puffer mit der ganzen Eingabe oder, wenn
  AIsPrefix True ist, nur ihrem Anfang: dann gilt ein am Pufferende
  abgeschnittenes Zeichen oder Element nicht als Fehler. ADiagnostics darf
  nil sein. }
function LandrixGaebDetectBuffer(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebDetection;

{ Detection on a stream from its current position; the stream position is
  restored. AMaxSize <= 0 means LandrixGaebDefaultMaxSize. The stream must
  be seekable (Size and Position are used).
  DE: Erkennung auf einem Stream ab der aktuellen Position; die Position
  wird wiederhergestellt. AMaxSize <= 0 bedeutet
  LandrixGaebDefaultMaxSize. Der Stream muss positionierbar sein (Size und
  Position werden benutzt). }
function LandrixGaebDetectStream(AStream: TStream;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebDetection;

{ Detection on a file. DE: Erkennung auf einer Datei. }
function LandrixGaebDetectFile(const AFileName: string;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebDetection;

{ Name of a format family ('GAEB DA XML', 'GAEB DA 2000', 'GAEB 90',
  'DA11 (REB 23.003)', 'unknown'). DE: Name einer Formatfamilie. }
function LandrixGaebFormatToStr(AFormat: TLandrixGaebFormat): string;

implementation

uses
  LandrixXmlReader;

const
  { Number of bytes examined for detection. }
  DetectPrefixSize = 1024 * 1024;

const
  NamespacePrefix = 'http://www.gaeb.de/GAEB_DA_XML/';

  { Phases with a 3.2 namespace (editions 2013-10 and 2014-03). 3.3 has
    more (50.1, 61, 89B, ...). }
  Phases32: TLandrixGaebPhases = [gp31, gp52, gp80, gp81, gp82, gp83, gp83Z,
    gp84, gp84Z, gp85, gp86, gp86ZE, gp86ZR, gp87, gp89, gp93, gp94, gp96,
    gp97];

procedure AddDiag(ADiagnostics: TLandrixGaebDiagnostics; const ARuleId: string;
  ASeverity: TLandrixGaebSeverity; ALine, AColumn: Integer; AOffset: Int64;
  const AMessage: string);
begin
  if ADiagnostics <> nil then
    ADiagnostics.AddAt(ARuleId, ASeverity, '', ALine, AColumn, AOffset, AMessage);
end;

function LandrixGaebFormatToStr(AFormat: TLandrixGaebFormat): string;
begin
  case AFormat of
    gfXml: Result := 'GAEB DA XML';
    gfDA2000: Result := 'GAEB DA 2000';
    gfDA90: Result := 'GAEB 90';
    gfDA11: Result := 'DA11 (REB 23.003)';
  else
    Result := 'unknown';
  end;
end;

function IsDigit(C: AnsiChar): Boolean;
begin
  Result := (C >= '0') and (C <= '9');
end;

{ Characters of P[0..Len-1] read as UTF-8 the way the record reader reads
  a file with a byte order mark: a byte that cannot be decoded is one
  character. }
function Utf8LenientColumns(P: PAnsiChar; Len: Integer): Integer;
var
  I, N: Integer;
  CP: Cardinal;
begin
  Result := 0;
  I := 0;
  while I < Len do
  begin
    if Ord(P[I]) < $80 then
      N := 1
    else
    begin
      N := LandrixXmlDecodeUtf8(P + I, Len - I, CP);
      if N <= 0 then
        N := 1;
    end;
    Inc(I, N);
    Inc(Result);
  end;
end;

{ True if Line (without line end) looks like a GAEB 90 record: 80 columns
  (characters when the buffer is read as UTF-8, AUtf8, else bytes),
  record number in columns 75-80, record type in columns 1-2 (two digits,
  or T and a digit for the text records T0/T1/T9). }
function IsDA90Record(P: PAnsiChar; Len: Integer; AUtf8: Boolean): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Len < 80) or ((Len > 80) and not AUtf8) or ((Len > 80) and (Utf8LenientColumns(P, Len) <> 80)) then
    Exit;
  for I := Len - 6 to Len - 1 do
    if not IsDigit(P[I]) then
      Exit;
  Result := (IsDigit(P[0]) or (P[0] = 'T')) and IsDigit(P[1]);
end;

{ Byte offset of column AColumn (1-based) in a GAEB 90 line of Len bytes,
  counting characters when AUtf8 (the line is valid UTF-8 with multi-byte
  sequences, see Utf8Columns), bytes otherwise. Work is bounded by
  AColumn. }
function DA90ColumnOffset(P: PAnsiChar; Len, AColumn: Integer; AUtf8: Boolean): Integer;
var
  Col, N: Integer;
  CP: Cardinal;
begin
  Result := AColumn - 1;
  if not AUtf8 then
    Exit;
  Result := 0;
  Col := 1;
  while (Result < Len) and (Col < AColumn) do
  begin
    if Ord(P[Result]) < $80 then
      N := 1
    else
      N := LandrixXmlDecodeUtf8(P + Result, Len - Result, CP);
    if N <= 0 then
      N := 1;
    Inc(Result, N);
    Inc(Col);
  end;
end;

{ DA11 (REB-VB 23.003): the first line that is not empty is a record 00
  with the number of the REB-VB, '23.003', in columns 11 to 16 (after a
  UTF-8 byte order mark; columns are bytes, or characters where the first
  ten columns hold bytes from $80 that are UTF-8). AEdition gets columns 17
  to 20 (the edition of the REB-VB) if they are four digits, else ''. }
function DA11Header(Buffer: Pointer; Size: Integer; out AEdition: string): Boolean;
const
  Number = '23.003';
var
  P: PAnsiChar;
  Len, Off, I, Start: Integer;

  function NumberAt(AOff: Integer): Boolean;
  var
    K: Integer;
  begin
    Result := (AOff >= 2) and (AOff + Length(Number) <= Len);
    if Result then
      for K := 1 to Length(Number) do
        if Ord(P[AOff + K - 1]) <> Ord(Number[K]) then
        begin
          Result := False;
          Exit;
        end;
  end;

begin
  Result := False;
  AEdition := '';
  P := PAnsiChar(Buffer);
  Start := 0;
  if (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF) then
    Start := 3;
  while (Start < Size) and (P[Start] in [#10, #13]) do
    Inc(Start);
  Inc(P, Start);
  Len := 0;
  while (Start + Len < Size) and not (P[Len] in [#10, #13]) do
    Inc(Len);
  if (Len < 16) or (P[0] <> '0') or (P[1] <> '0') then
    Exit;
  Off := 10;
  if not NumberAt(Off) then
  begin
    Off := DA90ColumnOffset(P, Len, 11, True);
    if (Off = 10) or not NumberAt(Off) then
      Exit;
  end;
  Result := True;
  if Off + 10 <= Len then
  begin
    for I := Off + 6 to Off + 9 do
      if not IsDigit(P[I]) then
        Exit;
    for I := Off + 6 to Off + 9 do
      AEdition := AEdition + Chr(Ord(P[I]));
  end;
end;

{ Lower-case code of an ASCII letter, other bytes unchanged. }
function LowerAscii(C: AnsiChar): Integer;
begin
  Result := Ord(C);
  if (C >= 'A') and (C <= 'Z') then
    Inc(Result, 32);
end;

{ LandrixGaebDetectFormat; when AIsPrefix, the last line of a GAEB 90
  buffer may go on behind it and does not count as a record. }
function CharBoundary(P: PAnsiChar; Size: Integer): Integer; forward;

{ True if a GAEB 90 buffer is read as UTF-8, decided once for the whole
  buffer as the record reader does: after a byte order mark, or when all
  of it is valid UTF-8 (pure ASCII counts the same either way). A prefix
  may end inside a character: the bytes after its last complete character
  must be the start of one. }
function DA90IsUtf8(P: PAnsiChar; Size: Integer; ABom, AIsPrefix: Boolean): Boolean;
var
  Len, Need, I, Bad, Lo, Hi: Integer;
  B: Byte;
begin
  Result := True;
  if ABom then
    Exit;
  Len := Size;
  if AIsPrefix then
    Len := CharBoundary(P, Size);
  if Len < Size then
  begin
    B := Ord(P[Len]);
    if (B >= $C2) and (B <= $DF) then
      Need := 2
    else if (B >= $E0) and (B <= $EF) then
      Need := 3
    else if (B >= $F0) and (B <= $F4) then
      Need := 4
    else
      Need := 0;
    if Size - Len >= Need then
    begin
      Result := False;
      Exit;
    end;
    { the second byte of E0, ED, F0 and F4 has a narrower range }
    for I := Len + 1 to Size - 1 do
    begin
      Lo := $80;
      Hi := $BF;
      if I = Len + 1 then
        if B = $E0 then
          Lo := $A0
        else if B = $ED then
          Hi := $9F
        else if B = $F0 then
          Lo := $90
        else if B = $F4 then
          Hi := $8F;
      if (Ord(P[I]) < Lo) or (Ord(P[I]) > Hi) then
      begin
        Result := False;
        Exit;
      end;
    end;
  end;
  Result := LandrixXmlValidateUtf8Buf(P, Len, Bad);
end;

{ True if the record P[0..Len-1] holds nothing but spaces, NUL and
  Ctrl-Z; the caller passes its first 80 columns: the record reader skips
  such a line as blank whatever follows column 80. }
function DA90Blank(P: PAnsiChar; Len: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to Len - 1 do
    if (P[I] <> ' ') and (P[I] <> #0) and (P[I] <> #26) then
      Exit;
  Result := True;
end;

function DetectFormatOf(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean): TLandrixGaebFormat;
const
  BeginTag = '#begin[gaeb]';
  { five records of 80 characters of up to four bytes, chained }
  DA90ProbeLine = 5 * (4 * 80 + 2);
  { bytes the probe looks at to decide UTF-8: the records it reads lie
    in front, a file is decided for good by the record reader }
  DA90ProbeUtf8 = 65536;
var
  P, Stop, LineStart, Rec: PAnsiChar;
  I, Lines, Matches, Rest, Len, Off: Integer;
  Same, Bom, Cut, Utf8, Decided, Long: Boolean;
  Edition: string;

  { the decision on the first DA90ProbeUtf8 bytes, as for a prefix }
  function ProbeUtf8: Boolean;
  begin
    if Size > DA90ProbeUtf8 then
      Result := DA90IsUtf8(PAnsiChar(Buffer), DA90ProbeUtf8, Bom, True)
    else
      Result := DA90IsUtf8(PAnsiChar(Buffer), Size, Bom, AIsPrefix);
  end;

begin
  Result := gfUnknown;
  if Size <= 0 then
    Exit;
  P := PAnsiChar(Buffer);
  Stop := P + Size;
  { UTF-16 byte order mark: only XML is possible }
  if (Size >= 2) and (((P[0] = #$FF) and (P[1] = #$FE)) or ((P[0] = #$FE) and (P[1] = #$FF))) then
  begin
    I := 2;
    while I + 1 < Size do
    begin
      if (P[I] = '<') or (P[I + 1] = '<') then
      begin
        Result := gfXml;
        Exit;
      end;
      if not ((P[I] in [#0, ' ', #9, #10, #13]) and (P[I + 1] in [#0, ' ', #9, #10, #13])) then
        Exit;
      Inc(I, 2);
    end;
    Exit;
  end;
  { UTF-8 byte order mark }
  if (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF) then
    Inc(P, 3);
  while (P < Stop) and (P^ in [' ', #9, #10, #13]) do
    Inc(P);
  if P >= Stop then
    Exit;
  if P^ = '<' then
  begin
    Result := gfXml;
    Exit;
  end;
  { UTF-16 big endian without byte order mark: '<' as 00 3C, as the XML
    reader takes it (little endian starts with '<' and is found above),
    followed by '?', '!' or the start of a name }
  if (Size >= 4) and (PAnsiChar(Buffer)[0] = #0) and (PAnsiChar(Buffer)[1] = '<') and
    (PAnsiChar(Buffer)[2] = #0) and (PAnsiChar(Buffer)[3] in ['?', '!', '_', 'A'..'Z', 'a'..'z']) then
  begin
    Result := gfXml;
    Exit;
  end;
  { GAEB DA 2000: "#begin[GAEB]" (keywords are case-insensitive) }
  if Stop - P >= Length(BeginTag) then
  begin
    Same := True;
    for I := 1 to Length(BeginTag) do
      if LowerAscii(P[I - 1]) <> Ord(BeginTag[I]) then
      begin
        Same := False;
        Break;
      end;
    if Same then
    begin
      Result := gfDA2000;
      Exit;
    end;
  end;
  { DA11 comes first: its record 00 names the REB-VB, and its records
    carry no record number }
  if DA11Header(Buffer, Size, Edition) then
  begin
    Result := gfDA11;
    Exit;
  end;
  { GAEB 90: records of 80 columns, cut as the record reader cuts them:
    CR and LF end a line, NUL NUL in columns 81 and 82 chains records on
    one line, NUL and Ctrl-Z at the end of a record are dropped, records
    of spaces, NUL and Ctrl-Z only are blank lines and do not count. One
    of the first five records must be a record of GAEB 90: parts of split
    files may start with a foreign line. A UTF-8 byte order mark is
    skipped. A line without a line end is looked at up to DA90ProbeLine
    bytes, enough for the five records of a chain. }
  P := PAnsiChar(Buffer);
  Bom := (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF);
  if Bom then
    Inc(P, 3);
  if AIsPrefix then
    Stop := PAnsiChar(Buffer) + CharBoundary(PAnsiChar(Buffer), Size);
  Lines := 0;
  Matches := 0;
  Utf8 := False;
  Decided := False;
  LineStart := P;
  while (P <= Stop) and (Lines < 5) and (Matches = 0) do
  begin
    Long := (P < Stop) and (Integer(P - LineStart) >= DA90ProbeLine);
    if (P = Stop) or (P^ = #10) or (P^ = #13) or Long then
    begin
      { the last record of a line cut off at the end of a prefix does not
        count; records chained before it do }
      Cut := AIsPrefix and (P = Stop);
      Rec := LineStart;
      Rest := Integer(P - LineStart);
      while (Rest > 0) and (Lines < 5) and (Matches = 0) do
      begin
        Len := Rest;
        Off := Rest;
        if not Bom and (Rest > 81) and (Rec[80] = #0) and (Rec[81] = #0) then
        begin
          { records of 80 bytes chained: no need to decide the encoding
            (after a byte order mark the columns are characters) }
          Len := 80;
          Off := 80;
        end
        else if Rest > 80 then
        begin
          { the encoding matters only for a line longer than a record }
          if not Decided then
          begin
            Utf8 := ProbeUtf8;
            Decided := True;
          end;
          Off := DA90ColumnOffset(Rec, Rest, 81, Utf8);
          if (Off + 1 < Rest) and (Rec[Off] = #0) and (Rec[Off + 1] = #0) then
            Len := Off
          else if Utf8 and (Rest > 81) and (Rec[80] = #0) and (Rec[81] = #0) then
            { a prefix decided as UTF-8 may belong to a one-byte file:
              records of 80 bytes chained }
            Len := 80;
        end;
        if (Len = Rest) and Cut then
          Break;
        if Off > Len then
          Off := Len;
        if not DA90Blank(Rec, Off) then
        begin
          Inc(Lines);
          { Ctrl-Z, NUL and spaces behind the last record end the file }
          I := Len;
          while (I > 0) and ((Rec[I - 1] = #0) or (Rec[I - 1] = #26) or (Rec[I - 1] = ' ')) do
            Dec(I);
          if (I > 80) and not Decided then
          begin
            Utf8 := ProbeUtf8;
            Decided := True;
          end;
          if IsDA90Record(Rec, I, Utf8) then
            Inc(Matches);
        end;
        if Len = Rest then
          Break;
        Inc(Rec, Len + 2);
        Dec(Rest, Len + 2);
      end;
      if Long then
        Break;
      LineStart := P + 1;
    end;
    Inc(P);
  end;
  if Matches > 0 then
    Result := gfDA90;
end;

function LandrixGaebDetectFormat(Buffer: Pointer; Size: Integer): TLandrixGaebFormat;
begin
  Result := DetectFormatOf(Buffer, Size, False);
end;

{ Splits a 3.2+ namespace '.../DA<suffix>/<version>' into its parts. }
function SplitNamespace(const Ns: string; out Suffix, VersionText: string): Boolean;
var
  Rest: string;
  Slash: Integer;
begin
  Result := False;
  Suffix := '';
  VersionText := '';
  if Copy(Ns, 1, Length(NamespacePrefix) + 2) <> NamespacePrefix + 'DA' then
    Exit;
  Rest := Copy(Ns, Length(NamespacePrefix) + 3, MaxInt);
  Slash := Pos('/', Rest);
  if Slash <= 1 then
    Exit;
  Suffix := Copy(Rest, 1, Slash - 1);
  VersionText := Copy(Rest, Slash + 1, MaxInt);
  Result := VersionText <> '';
end;

{ Length of a prefix that does not end inside a character: drops an
  incomplete UTF-8 sequence, or for UTF-16 an odd byte and a trailing high
  surrogate. LandrixXml checks the encoding of the whole buffer. }
function CharBoundary(P: PAnsiChar; Size: Integer): Integer;
var
  I, Need: Integer;
  B: Byte;
  Utf16LE, Utf16BE: Boolean;
begin
  Result := Size;
  if Size < 2 then
    Exit;
  Utf16LE := ((P[0] = #$FF) and (P[1] = #$FE)) or ((P[0] = '<') and (P[1] = #0));
  Utf16BE := ((P[0] = #$FE) and (P[1] = #$FF)) or ((P[0] = #0) and (P[1] = '<'));
  if Utf16LE or Utf16BE then
  begin
    Result := Size - Size mod 2;
    if Utf16LE then
      B := Ord(P[Result - 1])
    else
      B := Ord(P[Result - 2]);
    if (B and $FC) = $D8 then
      Dec(Result, 2);
    Exit;
  end;
  I := Size - 1;
  while (I > 0) and (Size - I <= 3) and ((Ord(P[I]) and $C0) = $80) do
    Dec(I);
  B := Ord(P[I]);
  if B >= $C0 then
  begin
    if B >= $F0 then
      Need := 4
    else if B >= $E0 then
      Need := 3
    else
      Need := 2;
    if I + Need > Size then
      Result := I;
  end;
end;

{ Namespace suffix of a phase ('50' for 50.1 and 50.2). }
function PhaseSuffix(APhase: TLandrixGaebPhase): string;
var
  S: string;
  Dot: Integer;
begin
  S := LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(APhase));
  Dot := Pos('.', S);
  if Dot > 0 then
    S := Copy(S, 1, Dot - 1);
  Result := S;
end;

procedure DetectXml(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean;
  ADiagnostics: TLandrixGaebDiagnostics;
  var R: TLandrixGaebDetection);
var
  Reader: TLandrixXmlReader;
  RootSeen, InInfo, InPhase, Done: Boolean;
  VersionSeen, VersDateSeen, DPSeen: Boolean;
  VersionText, VersDateText, DPText, Ns, Suffix, NsVersion, Text: string;
  NsKnown: Boolean;
  Local: TLandrixXmlUtf8;
  Phase: TLandrixGaebPhase;
  NsVersionValue: TLandrixGaebVersion;
  DPPhase: TLandrixGaebPhase;

  { The value of the current element; an element with child elements is
    well-formed XML but no value: GAEB-DET-011, '' }
  function ElementText(const AName: string): string;
  begin
    try
      Result := LandrixXmlUtf8ToString(Reader.ReadElementTextUtf8);
    except
      on E: ELandrixXmlError do
      begin
        if E.Code <> xecUnexpectedElement then
          raise;
        AddDiag(ADiagnostics, 'GAEB-DET-011', gsWarning, E.Line, E.Column, E.Offset,
          'element ' + AName + ' holds child elements instead of a value; not used for the detection');
        Result := '';
      end;
    end;
  end;

begin
  RootSeen := False;
  InInfo := False;
  InPhase := False;
  VersionSeen := False;
  VersDateSeen := False;
  DPSeen := False;
  Done := False;
  VersionText := '';
  VersDateText := '';
  DPText := '';
  if AIsPrefix then
    Size := CharBoundary(PAnsiChar(Buffer), Size);
  Reader := TLandrixXmlReader.Create;
  try
    try
      Reader.LoadFromBuffer(PAnsiChar(Buffer)^, Size);
      while (not Done) and Reader.Read do
        case Reader.TokenType of
          xttDocumentType:
            begin
              AddDiag(ADiagnostics, 'GAEB-DET-003', gsError, Reader.Line, Reader.Column,
                Reader.Offset, 'document type declaration is not allowed in GAEB DA XML');
              R.Accepted := False;
              Exit;
            end;
          xttStartElement:
            begin
              Local := Reader.LocalNameUtf8;
              if not RootSeen then
              begin
                RootSeen := True;
                R.Namespace := Reader.NamespaceUriUtf8;
                if Local <> 'GAEB' then
                begin
                  AddDiag(ADiagnostics, 'GAEB-DET-004', gsError, Reader.Line,
                    Reader.Column, Reader.Offset, 'root element is not GAEB');
                  R.Accepted := False;
                  Exit;
                end;
              end
              else if Reader.NamespaceUriUtf8 <> R.Namespace then
                { elements of other namespaces (vendor extensions) are not
                  part of the detection }
                Reader.Skip
              else if Reader.Depth = 1 then
              begin
                { DP in GAEBInfo (X61) is complete once GAEBInfo is left }
                if (DPText <> '') and (Local <> 'GAEBInfo') then
                  Done := True;
                InInfo := Local = 'GAEBInfo';
                { the elements whose schema types hold DP }
                InPhase := (Local = 'Award') or (Local = 'Order') or (Local = 'Invoice') or
                  (Local = 'QtyDeterm') or (Local = 'ElementalCosting') or (Local = 'SC_Evaluation');
              end
              else if (Reader.Depth = 2) and InInfo and
                (((Local = 'DP') and not DPSeen) or ((Local = 'Version') and not VersionSeen) or
                ((Local = 'VersDate') and not VersDateSeen)) then
              begin
                { 3.3 X61 (beta) carries DP in GAEBInfo; of a repeated
                  element the first counts (also when empty), as for the
                  reader, and the repetitions are not read }
                Text := ElementText(LandrixXmlUtf8ToString(Local));
                if Local = 'DP' then
                begin
                  DPSeen := True;
                  DPText := Text;
                end
                else if Local = 'Version' then
                begin
                  VersionSeen := True;
                  VersionText := Text;
                end
                else
                begin
                  VersDateSeen := True;
                  VersDateText := Text;
                end;
              end
              else if (Reader.Depth = 2) and InInfo then
                Reader.Skip
              else if (Reader.Depth = 2) and InPhase and (Local = 'DP') then
              begin
                DPText := ElementText('DP');
                Done := True;
              end;
            end;
        else
          ;
        end;
    except
      on E: ELandrixXmlError do
      begin
        { an error caused by the end of a truncated prefix is not an error
          of the input; genuine errors after the root element in a prefix
          are left to the full read }
        if (not AIsPrefix) or not RootSeen then
        begin
          AddDiag(ADiagnostics, 'GAEB-DET-008', gsFatal, E.Line, E.Column,
            E.Offset, 'not well-formed XML: ' +
            LandrixXmlEscapeForMessage(LandrixXmlStringToUtf8(E.Message), 200));
          R.Accepted := False;
          Exit;
        end;
      end;
    end;
  finally
    Reader.Free;
  end;

  if not RootSeen then
  begin
    AddDiag(ADiagnostics, 'GAEB-DET-002', gsFatal, 0, 0, -1, 'no root element found');
    R.Accepted := False;
    Exit;
  end;

  { version: from the namespace (3.2+) or from GAEBInfo/Version (3.0/3.1) }
  Ns := LandrixXmlUtf8ToString(R.Namespace);
  NsKnown := False;
  Suffix := '';
  if (Ns = NamespacePrefix + '200407') or (Ns = NamespacePrefix + '200706') then
  begin
    NsKnown := True;
    R.Target.Version := LandrixGaebVersionFromText(LandrixXmlStringToUtf8(VersionText));
    if (R.Target.Version = gv30) and (Ns = NamespacePrefix + '200706') then
    begin
      { 200706 is used by 3.1 only }
      R.Target.Version := gv31;
      AddDiag(ADiagnostics, 'GAEB-DET-007', gsWarning, 0, 0, -1,
        'GAEBInfo/Version does not match the namespace of GAEB DA XML 3.1');
    end
    else if not (R.Target.Version in [gv30, gv31]) then
    begin
      { 200706 is used by 3.1 only; for 200407 the version stays open }
      if Ns = NamespacePrefix + '200706' then
        R.Target.Version := gv31
      else
        R.Target.Version := gvUnknown;
      if VersionText <> '' then
        AddDiag(ADiagnostics, 'GAEB-DET-007', gsWarning, 0, 0, -1,
          'GAEBInfo/Version does not match the namespace of GAEB DA XML 3.0/3.1');
    end;
  end
  else if SplitNamespace(Ns, Suffix, NsVersion) then
  begin
    NsVersionValue := LandrixGaebVersionFromText(LandrixXmlStringToUtf8(NsVersion));
    { the suffix must name a phase of that version }
    if NsVersionValue in [gv32, gv33, gv34] then
      for Phase := Succ(gpUnknown) to High(TLandrixGaebPhase) do
        { 3.2 has fewer phases than 3.3 (no 61, 89B, 98, ...) }
        if ((NsVersionValue <> gv32) or (Phase in Phases32)) and
          (LandrixGaebTargetNamespace(LandrixGaebTarget(NsVersionValue, geUnknown, Phase)) =
          R.Namespace) then
          NsKnown := True;
    if NsKnown then
    begin
      R.Target.Version := NsVersionValue;
      if (VersionText <> '') and (LandrixGaebVersionFromText(LandrixXmlStringToUtf8(VersionText)) <> NsVersionValue) then
        AddDiag(ADiagnostics, 'GAEB-DET-007', gsWarning, 0, 0, -1,
          'GAEBInfo/Version does not match the namespace version');
    end;
  end;
  if not NsKnown then
  begin
    { the namespace of the file escaped and cut (ASCII, at most 80
      characters): it may be long and hold line breaks }
    AddDiag(ADiagnostics, 'GAEB-DET-005', gsError, 0, 0, -1,
      'unknown namespace of the GAEB root element: ' + LandrixXmlEscapeForMessage(R.Namespace, 80));
    R.Accepted := False;
    Exit;
  end;

  { phase: DP decides (50.1/50.2 share one namespace), the namespace
    suffix must agree }
  DPPhase := LandrixGaebPhaseFromDP(LandrixXmlStringToUtf8(DPText));
  if DPPhase <> gpUnknown then
  begin
    R.Target.Phase := DPPhase;
    if (Suffix <> '') and (PhaseSuffix(DPPhase) <> Suffix) then
      AddDiag(ADiagnostics, 'GAEB-DET-006', gsWarning, 0, 0, -1,
        'DP ' + LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(DPPhase)) + ' does not match the namespace phase DA' + Suffix);
  end
  else
  begin
    if Suffix <> '' then
      R.Target.Phase := LandrixGaebPhaseFromDP(LandrixXmlStringToUtf8(Suffix));
    AddDiag(ADiagnostics, 'GAEB-DET-009', gsWarning, 0, 0, -1,
      'DP not found or not recognised at the beginning of the document');
  end;
  if VersionText = '' then
    AddDiag(ADiagnostics, 'GAEB-DET-009', gsWarning, 0, 0, -1,
      'GAEBInfo/Version not found at the beginning of the document');

  { edition: 3.0 and 3.1/2007-11 leave VersDate free (official samples
    carry 2004-08 and 2007-06); only 3.1/2009-12 fixes it }
  case R.Target.Version of
    gv30:
      R.Target.Edition := ge2004_07;
    gv31:
      if Trim(VersDateText) = '2009-12' then
        R.Target.Edition := ge2009_12
      else
        R.Target.Edition := ge2007_11;
  else
    R.Target.Edition := LandrixGaebEditionFromText(LandrixXmlStringToUtf8(VersDateText));
  end;
  if (R.Target.Edition = geUnknown) and (VersDateText <> '') then
    AddDiag(ADiagnostics, 'GAEB-DET-010', gsInformation, 0, 0, -1,
      'schema edition not recognised from VersDate');
end;

{ Every field of R, on every return path. }
procedure InitDetection(out R: TLandrixGaebDetection; AFormat: TLandrixGaebFormat);
begin
  R.Format := AFormat;
  R.Target := LandrixGaebTarget(gvUnknown, geUnknown, gpUnknown);
  R.Namespace := '';
  R.Accepted := AFormat <> gfUnknown;
  R.SourceVersion := '';
  R.SourcePhase := '';
  R.SourceCharset := gcsUnknown;
end;

{ True if P[0..Len-1] equals S ignoring ASCII case; S is lower case. }
function SameTextAt(P: PAnsiChar; Len: Integer; const S: string): Boolean;
var
  I: Integer;
begin
  Result := Len = Length(S);
  if not Result then
    Exit;
  for I := 1 to Len do
    if LowerAscii(P[I - 1]) <> Ord(S[I]) then
    begin
      Result := False;
      Exit;
    end;
end;

{ Index of '[end]' (any case) that ends P[0..Len-1] (only trailing white
  space after it), -1 if none: as the parser, an '[end]' inside the line
  is text of the value. }
function FindEndMark(P: PAnsiChar; Len: Integer): Integer;
begin
  while (Len > 0) and (P[Len - 1] in [' ', #9]) do
    Dec(Len);
  if (Len >= 5) and (P[Len - 5] = '[') and SameTextAt(P + Len - 4, 4, 'end]') then
    Result := Len - 5
  else
    Result := -1;
end;

const
  { Longest header value taken into the detection result. }
  MaxSourceValue = 16;

  ValueEmpty = 0;
  ValueUsable = 1;
  ValueUnusable = 2;

{ Value P[0..Len-1] trimmed: ValueEmpty, ValueUsable (AValue set: 1 to
  MaxSourceValue letters, digits or dots) or ValueUnusable. }
function HeaderValue(P: PAnsiChar; Len: Integer; out AValue: string): Integer;
var
  I: Integer;
begin
  AValue := '';
  while (Len > 0) and (P^ in [' ', #9]) do
  begin
    Inc(P);
    Dec(Len);
  end;
  while (Len > 0) and (P[Len - 1] in [' ', #9]) do
    Dec(Len);
  if Len = 0 then
  begin
    Result := ValueEmpty;
    Exit;
  end;
  Result := ValueUnusable;
  if Len > MaxSourceValue then
    Exit;
  for I := 0 to Len - 1 do
    if not (P[I] in ['0'..'9', 'A'..'Z', 'a'..'z', '.']) then
      Exit;
  for I := 0 to Len - 1 do
    AValue := AValue + Char(P[I]);
  Result := ValueUsable;
end;

{ True if S is a phase of GAEB DA 2000, read or not. }
function IsDA2000Phase(const S: string): Boolean;
begin
  Result := (S = '40') or (S = '50') or (S = '51') or (S = '61') or (S = '71') or
    (S = '80') or (S = '81') or (S = '82') or (S = '83') or (S = '84') or
    (S = '85') or (S = '86') or (S = '88') or (S = '89') or (S = '93') or
    (S = '94') or (S = '96') or (S = '97');
end;

{ Reads the header of a GAEB DA 2000 file: GAEBInfo/Version,
  GAEBInfo/Zeichensatz and DP of the main object (Vergabe, LVKatalog, ...).
  A line-based scan of the structure only; values spanning lines are
  skipped. Objects are followed as by the parser: a #begin without a name
  of letters, digits and _ (at most 64) is ignored, a #end closes the
  innermost open object of its name and the objects inside it, a #end
  without an open object of its name is ignored.
  The first occurrence counts, an empty one as missing. Messages name the
  element, never its value. }
procedure DetectDA2000(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean;
  ADiagnostics: TLandrixGaebDiagnostics; var R: TLandrixGaebDetection);
const
  KindOther = 0;
  KindInfo = 1;
  KindAward = 2;
  KindMain = 3;
  { nesting depth followed; deeper input ends the scan as incomplete }
  MaxNames = 64;
var
  P, Stop, LineStart, LineEnd, Q, KeyStart: PAnsiChar;
  Depth, LineNo, Len, Close, Mark, Kind, State: Integer;
  InValue, InfoClosed, AwardSeen, AwardDone, MainDone, Incomplete: Boolean;
  VersionSeen, PhaseSeen, AwardPhase, CharsetSeen: Boolean;
  { the DP taken: state, value and place; reported at the end, as the DP
    of a later Vergabe replaces the one of another main object }
  PhaseState, PhaseLine, PhaseColumn, PhaseOffset: Integer;
  PhaseValue: string;
  { a root key GAEBInfo (1) or Vergabe (2) whose value goes on over lines
    without content so far }
  RootKey: Integer;
  Value, Name: string;
  Names: array[1..MaxNames] of string;
  Level: Integer;

  procedure Report(const ARuleId: string; ASeverity: TLandrixGaebSeverity;
    const AMessage: string);
  var
    Column, Offset: Integer;
  begin
    { the buffer is at most MaxInt bytes: both fit an Integer }
    Column := Integer(Q - LineStart) + 1;
    Offset := Integer(Q - PAnsiChar(Buffer));
    AddDiag(ADiagnostics, ARuleId, ASeverity, LineNo, Column, Offset, AMessage);
  end;

  { True if P[0..N-1] holds more than blanks, tabs and line breaks. }
  function HasContent(P: PAnsiChar; N: Integer): Boolean;
  var
    I: Integer;
  begin
    Result := True;
    for I := 0 to N - 1 do
      if not (P[I] in [' ', #9, #10, #13]) then
        Exit;
    Result := False;
  end;

  { A root key named GAEBInfo or Vergabe with content takes the place of
    the object for the reader (it finds the first node of the name). }
  procedure TakeRootKey(AKey: Integer);
  begin
    if AKey = 1 then
      InfoClosed := True
    else if AKey = 2 then
    begin
      AwardSeen := True;
      AwardDone := True;
    end;
  end;

  function KeyIs(const S: string): Boolean;
  begin
    Result := SameTextAt(KeyStart, Close - 1, S);
  end;

  { Lower-case name of #begin[...] / #end[...] from index AStart of the
    line; '' if it has no closing bracket. An empty name never matches. }
  function BlockName(AStart: Integer): string;
  var
    I, Stop2: Integer;
  begin
    Result := '';
    Stop2 := AStart;
    while (Stop2 < Len) and (Q[Stop2] <> ']') do
      Inc(Stop2);
    if Stop2 >= Len then
      Exit;
    SetLength(Result, Stop2 - AStart);
    for I := AStart to Stop2 - 1 do
      Result[I - AStart + 1] := Char(LowerAscii(Q[I]));
  end;

  { True if the name of #begin[...] at index 7 of the line is a name the
    parser takes: letters, digits and _, 1 to 64 of them, then ']'. }
  function ValidBeginName: Boolean;
  var
    I: Integer;
  begin
    I := 7;
    while (I < Len) and (I < 71) and (Q[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
      Inc(I);
    Result := (I > 7) and (I < Len) and (Q[I] = ']');
  end;

  { True for the objects that carry DP as their first element. }
  function IsMainObject(const AName: string): Boolean;
  begin
    Result := (AName = 'vergabe') or (AName = 'lvkatalog') or (AName = 'katalog') or
      (AName = 'kosterm') or (AName = 'raumbuch') or (AName = 'ablaufplanung') or
      (AName = 'rechnung') or (AName = 'bestellung');
  end;

begin
  P := PAnsiChar(Buffer);
  Stop := P + Size;
  if (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF) then
    Inc(P, 3);
  Depth := 0;
  LineNo := 0;
  Kind := KindOther;
  InValue := False;
  InfoClosed := False;
  AwardSeen := False;
  AwardDone := False;
  MainDone := False;
  Incomplete := AIsPrefix;
  VersionSeen := False;
  PhaseSeen := False;
  AwardPhase := False;
  PhaseState := 0;
  PhaseLine := 0;
  PhaseColumn := 0;
  PhaseOffset := 0;
  PhaseValue := '';
  RootKey := 0;
  CharsetSeen := False;
  while P < Stop do
  begin
    LineStart := P;
    while (P < Stop) and not (P^ in [#10, #13]) do
      Inc(P);
    LineEnd := P;
    if (P < Stop) and (P^ = #13) then
      Inc(P);
    if (P < Stop) and (P^ = #10) then
      Inc(P);
    Inc(LineNo);
    Q := LineStart;
    while (Q < LineEnd) and (Q^ in [' ', #9]) do
      Inc(Q);
    Len := Integer(LineEnd - Q);
    { the last line of a prefix may be cut off; a #begin or #end whose name
      is closed by ']' is complete for the parser }
    if AIsPrefix and (LineEnd = Stop) and
      (InValue or not (((Len >= 5) and SameTextAt(Q, 5, '#end[') and (BlockName(5) <> '')) or
      ((Len >= 7) and SameTextAt(Q, 7, '#begin[') and ValidBeginName))) then
      Break;
    if InValue then
    begin
      Mark := FindEndMark(Q, Len);
      InValue := Mark < 0;
      if RootKey <> 0 then
      begin
        if (Mark < 0) and HasContent(Q, Len) or (Mark > 0) and HasContent(Q, Mark) then
        begin
          TakeRootKey(RootKey);
          RootKey := 0;
        end;
        if not InValue then
          RootKey := 0;
      end;
      Continue;
    end;
    if (Len = 0) or ((Len >= 2) and (Q[0] = '#') and (Q[1] = '#')) then
      Continue;
    if (Len >= 7) and SameTextAt(Q, 7, '#begin[') then
    begin
      if not ValidBeginName then
        Continue;
      Name := BlockName(7);
      if Depth >= MaxNames then
      begin
        Incomplete := True;
        Break;
      end;
      Inc(Depth);
      Names[Depth] := Name;
      { the first GAEBInfo counts, the first Vergabe before the first other
        main object, as for the reader }
      if Depth = 2 then
        if (Name = 'gaebinfo') and not InfoClosed then
          Kind := KindInfo
        else if (Name = 'vergabe') and not AwardDone then
        begin
          Kind := KindAward;
          AwardSeen := True;
        end
        else if (Name <> 'vergabe') and IsMainObject(Name) and not MainDone then
          Kind := KindMain
        else
          Kind := KindOther;
      Continue;
    end;
    if (Len >= 5) and SameTextAt(Q, 5, '#end[') then
    begin
      Name := BlockName(5);
      Level := Depth;
      while (Level > 0) and (Names[Level] <> Name) do
        Dec(Level);
      if (Level > 0) and (Name <> '') then
      begin
        { closes the objects inside as well, as the parser does }
        if Level <= 2 then
        begin
          if Depth >= 2 then
            if Kind = KindInfo then
              InfoClosed := True
            else if Kind = KindAward then
              AwardDone := True
            else if Kind = KindMain then
              MainDone := True;
          Kind := KindOther;
        end;
        Depth := Level - 1;
        { the end of the root: the parser stops here, and what was not
          seen is missing even in a prefix }
        if Level = 1 then
        begin
          Incomplete := False;
          Break;
        end;
      end;
      if InfoClosed and (AwardPhase or AwardDone) then
        Break;
      Continue;
    end;
    if Q[0] <> '[' then
      Continue;
    { a key as the parser takes it: letters, digits and _ (1 to 64); any
      other line is a stray line and starts no value }
    Close := 1;
    while (Close < Len) and (Close < 65) and (Q[Close] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
      Inc(Close);
    if (Close >= Len) or (Close = 1) or (Q[Close] <> ']') then
      Continue;
    KeyStart := Q + 1;
    Mark := FindEndMark(Q + Close + 1, Len - Close - 1);
    if Mark < 0 then
    begin
      InValue := True;
      State := ValueUnusable;
      Value := '';
    end
    else
      State := HeaderValue(Q + Close + 1, Mark, Value);
    { a non-empty key of the root named like an object comes first for the
      reader, as the object would; a value over several lines counts once a
      line of it has content }
    if Depth = 1 then
    begin
      Level := 0;
      if KeyIs('gaebinfo') then
        Level := 1
      else if KeyIs('vergabe') then
        Level := 2;
      if Level <> 0 then
        if Mark >= 0 then
        begin
          if State <> ValueEmpty then
            TakeRootKey(Level);
        end
        else if HasContent(Q + Close + 1, Len - Close - 1) then
          TakeRootKey(Level)
        else
          RootKey := Level;
    end;
    if Depth <> 2 then
      Continue;
    if (Kind = KindInfo) and (not VersionSeen) and KeyIs('version') then
    begin
      VersionSeen := True;
      if State = ValueEmpty then
        Report('GAEB-DET-012', gsWarning, 'GAEBInfo/Version is empty')
      else if State = ValueUnusable then
        Report('GAEB-DET-012', gsWarning, 'GAEBInfo/Version is not a usable value')
      else
      begin
        R.SourceVersion := Value;
        if (Value <> '1.0') and (Value <> '1.1') and (Value <> '1.2') then
          Report('GAEB-DET-012', gsWarning,
            'GAEBInfo/Version is not a GAEB DA 2000 version (1.0, 1.1, 1.2)');
      end;
    end
    else if (Kind = KindInfo) and (not CharsetSeen) and KeyIs('zeichensatz') then
    begin
      CharsetSeen := True;
      Value := UpperCase(Value);
      if State = ValueEmpty then
        Report('GAEB-DET-014', gsInformation,
          'GAEBInfo/Zeichensatz is empty; ANSI is assumed in practice')
      else if State = ValueUnusable then
        Report('GAEB-DET-015', gsWarning, 'GAEBInfo/Zeichensatz is not a usable value')
      else if Value = 'ANSI' then
        R.SourceCharset := gcsAnsi
      else if Value = 'OEM' then
        R.SourceCharset := gcsOem
      else if Value = 'UNICODE' then
      begin
        R.SourceCharset := gcsUnicode;
        Report('GAEB-DET-015', gsWarning,
          'Zeichensatz UNICODE does not define an encoding; the reader decides');
      end
      else
        Report('GAEB-DET-015', gsWarning, 'Zeichensatz is not known (ANSI, OEM, UNICODE)');
    end
    else if (((Kind = KindAward) and not AwardPhase) or ((Kind = KindMain) and not PhaseSeen)) and
      KeyIs('dp') then
    begin
      PhaseSeen := True;
      AwardPhase := Kind = KindAward;
      PhaseState := State;
      PhaseValue := Value;
      PhaseLine := LineNo;
      PhaseColumn := Integer(Q - LineStart) + 1;
      PhaseOffset := Integer(Q - PAnsiChar(Buffer));
    end;
    if InfoClosed and AwardPhase then
      Break;
  end;

  { "missing" only where the scan saw the whole block or the whole input }
  if not VersionSeen then
    if InfoClosed or not Incomplete then
      AddDiag(ADiagnostics, 'GAEB-DET-012', gsWarning, 0, 0, -1, 'GAEBInfo/Version missing')
    else
      AddDiag(ADiagnostics, 'GAEB-DET-012', gsWarning, 0, 0, -1,
        'GAEBInfo/Version not found at the beginning of the document');
  if not CharsetSeen then
    if InfoClosed or not Incomplete then
      AddDiag(ADiagnostics, 'GAEB-DET-014', gsInformation, 0, 0, -1,
        'GAEBInfo/Zeichensatz missing; ANSI is assumed in practice')
    else
      AddDiag(ADiagnostics, 'GAEB-DET-015', gsWarning, 0, 0, -1,
        'GAEBInfo/Zeichensatz not found at the beginning of the document');
  { a Vergabe without DP (or whose DP lies behind a prefix): the reader
    takes no DP of another object; neither while a Vergabe may follow
    behind the prefix }
  if (AwardSeen or Incomplete) and not AwardPhase then
    PhaseSeen := False;
  if PhaseSeen then
  begin
    if PhaseState = ValueEmpty then
      AddDiag(ADiagnostics, 'GAEB-DET-013', gsWarning, PhaseLine, PhaseColumn, PhaseOffset, 'DP is empty')
    else if PhaseState = ValueUnusable then
      AddDiag(ADiagnostics, 'GAEB-DET-013', gsWarning, PhaseLine, PhaseColumn, PhaseOffset,
        'DP is not a usable value')
    else
    begin
      R.SourcePhase := PhaseValue;
      if not IsDA2000Phase(PhaseValue) then
        AddDiag(ADiagnostics, 'GAEB-DET-013', gsWarning, PhaseLine, PhaseColumn, PhaseOffset,
          'DP is not a GAEB DA 2000 phase');
    end;
  end
  else
    if AwardDone or not Incomplete then
      AddDiag(ADiagnostics, 'GAEB-DET-013', gsWarning, 0, 0, -1, 'DP missing')
    else
      AddDiag(ADiagnostics, 'GAEB-DET-013', gsWarning, 0, 0, -1,
        'DP not found at the beginning of the document');
end;

{ Reads DP (columns 11-12) and VERSDTA (columns 72-73) of the first record
  00 of a GAEB 90 file, each only when it is two digits. Records are cut as
  the record reader cuts them: lines end at CR or LF, records of 80
  characters may be chained by NUL NUL in columns 81 and 82; the first
  record of type 00 counts, of any length. Messages never carry a value. }
procedure DetectDA90(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean;
  ADiagnostics: TLandrixGaebDiagnostics; var R: TLandrixGaebDetection);
var
  P, Stop, LineStart, Rec: PAnsiChar;
  Len, Rest, Off: Integer;
  Found, Cut, Utf8, Bom, Bytes, Decided, SegUtf8: Boolean;

  { True if the columns of the record at Rec count characters: only a
    record with a byte from $80 in its first 81 columns needs the decision
    on the buffer, taken once when first needed }
  function RecordUtf8: Boolean;
  var
    I, N: Integer;
  begin
    Result := Utf8;
    if Decided then
      Exit;
    N := Rest;
    if N > 4 * 81 then
      N := 4 * 81;
    for I := 0 to N - 1 do
      if Ord(Rec[I]) >= $80 then
      begin
        Utf8 := DA90IsUtf8(PAnsiChar(Buffer), Size, Bom, AIsPrefix);
        Decided := True;
        Result := Utf8;
        Exit;
      end;
    Result := False;
  end;

  function TwoDigits(AColumn: Integer): string;
  begin
    Result := '';
    Off := DA90ColumnOffset(Rec, Len, AColumn, SegUtf8 and not Bytes);
    if (Off >= 0) and (Off + 1 < Len) and IsDigit(Rec[Off]) and IsDigit(Rec[Off + 1]) then
      Result := Chr(Ord(Rec[Off])) + Chr(Ord(Rec[Off + 1]));
  end;

begin
  P := PAnsiChar(Buffer);
  Stop := P + Size;
  Bom := (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF);
  if Bom then
    Inc(P, 3);
  LineStart := P;
  Found := False;
  { a prefix ends at a character: the UTF-8 test of its last line must not
    fail on a sequence cut off }
  if AIsPrefix then
    Stop := PAnsiChar(Buffer) + CharBoundary(PAnsiChar(Buffer), Size);
  { the encoding is decided once for the buffer, as the record reader
    decides it for the file (a prefix on what it holds), but only when a
    record needs it; after a byte order mark it is UTF-8 }
  Utf8 := Bom;
  Decided := Bom;
  while (P <= Stop) and not Found do
  begin
    if (P = Stop) or (P^ in [#10, #13]) then
    begin
      { the last record of a line cut off at the end of a prefix does not
        count; records chained before it do }
      Cut := AIsPrefix and (P = Stop);
      Rec := LineStart;
      Rest := Integer(P - LineStart);
      while Rest > 0 do
      begin
        Len := Rest;
        Bytes := False;
        SegUtf8 := RecordUtf8;
        Off := DA90ColumnOffset(Rec, Rest, 81, SegUtf8);
        if (Off + 1 < Rest) and (Rec[Off] = #0) and (Rec[Off + 1] = #0) then
          Len := Off
        else if SegUtf8 and (Rest > 81) and (Rec[80] = #0) and (Rec[81] = #0) then
        begin
          { as for the format: a prefix decided as UTF-8 may belong to a
            one-byte file with records of 80 bytes chained; its columns
            are bytes }
          Len := 80;
          Bytes := True;
        end;
        if (Len = Rest) and Cut then
          Break;
        if (Len >= 2) and (Rec[0] = '0') and (Rec[1] = '0') then
        begin
          Found := True;
          R.SourcePhase := TwoDigits(11);
          R.SourceVersion := TwoDigits(72);
          if R.SourcePhase = '' then
            AddDiag(ADiagnostics, 'GAEB-DET-016', gsWarning, 0, 0, -1,
              'GAEB 90: DP of record 00 is no two digits');
          Break;
        end;
        if Len = Rest then
          Break;
        Inc(Rec, Len + 2);
        Dec(Rest, Len + 2);
      end;
      LineStart := P + 1;
    end;
    Inc(P);
  end;
  if not Found then
    if AIsPrefix then
      AddDiag(ADiagnostics, 'GAEB-DET-016', gsWarning, 0, 0, -1,
        'GAEB 90: record 00 not found at the beginning')
    else
      AddDiag(ADiagnostics, 'GAEB-DET-016', gsWarning, 0, 0, -1,
        'GAEB 90: record 00 missing');
end;

function LandrixGaebDetectBuffer(Buffer: Pointer; Size: Integer; AIsPrefix: Boolean;
  ADiagnostics: TLandrixGaebDiagnostics): TLandrixGaebDetection;
begin
  InitDetection(Result, DetectFormatOf(Buffer, Size, AIsPrefix));
  { gfUnknown in the else branch: a case naming every value of the
    enumeration would make the else unreachable (FPC 3.3.1 warns) }
  case Result.Format of
    gfXml:
      DetectXml(Buffer, Size, AIsPrefix, ADiagnostics, Result);
    gfDA2000:
      DetectDA2000(Buffer, Size, AIsPrefix, ADiagnostics, Result);
    gfDA90:
      DetectDA90(Buffer, Size, AIsPrefix, ADiagnostics, Result);
    gfDA11:
      { the edition of the REB-VB as found; the reader decides what it
        reads }
      DA11Header(Buffer, Size, Result.SourceVersion);
  else
    if Size <= 0 then
      AddDiag(ADiagnostics, 'GAEB-DET-002', gsFatal, 0, 0, -1, 'empty input')
    else
      AddDiag(ADiagnostics, 'GAEB-DET-002', gsFatal, 0, 0, -1,
        'format not recognised (neither GAEB DA XML, GAEB DA 2000, GAEB 90 nor DA11)');
  end;
end;

{ True if the buffer holds XML white space only (after a byte order mark;
  for UTF-16 the zero bytes too): its format is open until more of the
  input is read. }
function OnlyWhiteSpace(Buffer: Pointer; Size: Integer): Boolean;
var
  P: PAnsiChar;
  I: Integer;
  Wide: Boolean;
begin
  P := PAnsiChar(Buffer);
  I := 0;
  Wide := False;
  if (Size >= 3) and (P[0] = #$EF) and (P[1] = #$BB) and (P[2] = #$BF) then
    I := 3
  else if (Size >= 2) and (((P[0] = #$FF) and (P[1] = #$FE)) or ((P[0] = #$FE) and (P[1] = #$FF))) then
  begin
    I := 2;
    Wide := True;
  end;
  Result := False;
  while I < Size do
  begin
    if not ((P[I] in [' ', #9, #10, #13]) or (Wide and (P[I] = #0))) then
      Exit;
    Inc(I);
  end;
  Result := True;
end;

{ Reads up to ACount bytes into ABuffer (from index 1); a stream may
  deliver less than asked for in one call. }
function ReadUpTo(AStream: TStream; var ABuffer: AnsiString; ACount: Integer): Integer;
var
  Got: Integer;
begin
  Result := 0;
  while Result < ACount do
  begin
    { TStream.Read returns a LongInt, 64 bits on Delphi for macOS; at most
      ACount - Result }
    Got := Integer(AStream.Read(ABuffer[Result + 1], ACount - Result));
    if Got <= 0 then
      Break;
    Inc(Result, Got);
  end;
end;

function LandrixGaebDetectStream(AStream: TStream;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebDetection;
var
  Start, Remaining: Int64;
  Buffer: AnsiString;
  Count: Integer;
  IsPrefix: Boolean;
  Probe: TLandrixGaebDetection;
begin
  if AMaxSize <= 0 then
    AMaxSize := LandrixGaebDefaultMaxSize;
  Start := AStream.Position;
  Remaining := AStream.Size - Start;
  if Remaining > AMaxSize then
  begin
    InitDetection(Result, gfUnknown);
    AddDiag(ADiagnostics, 'GAEB-DET-001', gsFatal, 0, 0, -1,
      'input of ' + IntToStr(Remaining) + ' bytes exceeds the size limit of ' +
      IntToStr(AMaxSize) + ' bytes');
    Exit;
  end;
  if Remaining > DetectPrefixSize then
    Count := DetectPrefixSize
  else
    Count := Integer(Remaining);
  Buffer := '';
  SetLength(Buffer, Count);
  try
    Count := ReadUpTo(AStream, Buffer, Count);
    IsPrefix := Remaining > Count;
    if IsPrefix and ((LandrixGaebDetectFormat(Pointer(Buffer), Count) = gfXml) or
      OnlyWhiteSpace(Pointer(Buffer), Count)) then
    begin
      { XML whose beginning does not settle the detection (a long comment
        before the root element, a document rejected in the prefix): the
        whole input, which is within the size limit
        DE: XML, dessen Anfang die Erkennung nicht entscheidet (ein langer
        Kommentar vor dem Wurzelelement, ein im Anfang abgelehntes
        Dokument): die ganze Eingabe, die innerhalb der Groessengrenze
        liegt }
      Probe := LandrixGaebDetectBuffer(Pointer(Buffer), Count, True, nil);
      if (not Probe.Accepted) and (Remaining <= MaxInt) then
      begin
        AStream.Position := Start;
        SetLength(Buffer, Integer(Remaining));
        Count := ReadUpTo(AStream, Buffer, Integer(Remaining));
        IsPrefix := Count < Integer(Remaining);
      end;
    end;
  finally
    AStream.Position := Start;
  end;
  Result := LandrixGaebDetectBuffer(Pointer(Buffer), Count, IsPrefix, ADiagnostics);
end;

function LandrixGaebDetectFile(const AFileName: string;
  ADiagnostics: TLandrixGaebDiagnostics; AMaxSize: Int64): TLandrixGaebDetection;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LandrixGaebDetectStream(Stream, ADiagnostics, AMaxSize);
  finally
    Stream.Free;
  end;
end;

end.
