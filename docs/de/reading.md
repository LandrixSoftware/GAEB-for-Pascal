# Lesen

[English](../reading.md)

## Ein LV laden

```pascal
Diags := TLandrixGaebDiagnostics.Create;
try
  Bill := TLandrixGaebBillOfQuantities.LoadFromFile('bid.x84', Diags, 0);
  try
    WriteLn(string(Bill.ProjectName));
    WriteLn(LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(Bill.Target.Phase)));  // '84'
  finally
    Bill.Free;
  end;
finally
  Diags.Free;
end;
```

`LoadFromStream` liest ab der Position eines Streams bis zu seinem Ende; der Stream muss seine
Größe (`Size`) kennen (ein positionierbarer Stream) und steht danach an seinem Ende. Das LV besitzt das
Dokument; `Diagnostics` (darf `nil` sein) erhält die Befunde des Lesens, etwa ein Element, das das
Modell nicht kennt (`GAEB-XML-001`). Der Leser prüft nicht gegen das Ziel: in einer 3.2-, 3.3-
oder 3.4-Datei wird ein Element, das das Modell aus einer anderen Version oder Phase kennt, gelesen,
die Prüfung der Inhaltsmodelle meldet es, und das Schreiben in ein Ziel ohne dieses Element
meldet es als Verlust (`GAEB-WRT-001`, siehe
[Schreiben](writing.md)).

Ausnahmen:

| Ausnahme | Wann |
|---|---|
| `ELandrixGaebError` | kein GAEB DA XML, GAEB DA 2000 oder GAEB 90 (auch XML, das in dem Teil, den die Erkennung liest, nicht wohlgeformt ist), ein Ziel, das nicht gelesen werden kann, Eingabe über der Grenze |
| `ELandrixXmlError` (Unit `LandrixXmlBase`) | XML, das sich später als nicht wohlgeformt erweist, mit Zeile und Spalte |
| `EFOpenError`, `EReadError` | Dateifehler der Laufzeitbibliothek |

## GAEB DA 2000

Seit 1.3 lesen `LoadFromFile` und `LoadFromStream` auch GAEB-DA-2000-Dateien der
Austauschphasen 81 bis 86 (`.P81` bis `.P86`, am Inhalt erkannt). Die Datei wird in das
Syntaxmodell GAEB DA XML 3.3 abgebildet: `Target` und `OutputTarget` sind 3.3 (2021-05) mit der
Phase der Datei, Speichern schreibt also GAEB DA XML. `Source` ist die Erkennung der Datei
(`SourceFormat` = `gfDA2000`, `Source.SourceVersion`, `Source.SourcePhase`,
`Source.SourceCharset`); ein mit `Create` angelegtes LV hat `gfUnknown`. Der Hinweis
`GAEB-BOQ-002` vermerkt das Lesen.

```pascal
Options := LandrixGaebDA2000DefaultReadOptions;
Options.Charset := gcsOem;  // der Kopf sagt ANSI, die Bytes sind OEM
Bill := TLandrixGaebBillOfQuantities.LoadFromDA2000File('angebot.p84', Options, Diags);
```

`LoadFromDA2000File` und `LoadFromDA2000Stream` nehmen Optionen (Unit
`LandrixGaebDA2000Reader`): `MaxSize` und `Charset`, das `Zeichensatz` des Kopfs übersteuert
(eine UTF-8-Bytereihenfolgemarke bedeutet immer UTF-8). Immer mit
`LandrixGaebDA2000DefaultReadOptions` beginnen.

GAEB-DA-2000-Dateien lassen die Summen der Bereiche oft aus, die X84 und X86 verlangen. Das
Laden berechnet die fehlenden mit `LandrixGaebFillMissingTotals` (Unit `LandrixGaebProcess`); ein
Angebot zählt nach den Kennzeichen seiner Datei. Eine Summe der Datei bleibt, auch wo sie
abweicht; eine `Summe`, die die Datei in unbrauchbarer Form enthält, bleibt fehlend. Die
Hinweise `GAEB-PRC-005` und `GAEB-PRC-006` melden, wie viele Summen berechnet wurden und wie
viele fehlend blieben.

Die Abbildung meldet in `Diagnostics`, wofür das Ziel kein Gegenstück hat oder was noch nicht
abgebildet ist (`GAEB-D2000-MAP-001`, je Schlüssel einmal mit Anzahl), Formatierungen, Tabellen
und Bilder in Texten (`GAEB-D2000-MAP-002`; Texte werden schlichte Absätze,
Textergänzungen bleiben) und unbrauchbare Werte (`GAEB-BR-D2000-008` und folgende). Die
Meldungen nennen Schlüssel und Zeilen, nie Werte. Was die Zielphase nicht erlaubt, bleibt im
Modell und fällt beim Speichern weg (`GAEB-WRT-001`), wie bei der Konvertierung. Fehler wie
verirrte Zeilen oder ein `#end` ohne Gegenstück werden gemeldet und übersprungen;
`ELandrixGaebError` gibt es für eine Datei, die sich nicht als Ganzes lesen lässt, eine Datei
ohne `Vergabe` und Phasen ohne XML-Gegenstück (etwa 88).

Manche Programme schreiben Formen, die GAEB DA 2000 nicht festlegt. Der Leser übernimmt die der
GAEB-Toolbox und meldet jede Art einmal als Hinweis `GAEB-D2000-MAP-008`: Textergänzungen, die
im Klartext markiert sind (`[TB01Beschriftung: [Feld] Rest]`, die Klammern als `&#91;` und
`&#93;` geschrieben), `LVGlied/Format` (`A` und `N` ergeben `Num`) und
`LVGlied/_GAEBXML_Alignment` (ergibt `Alignment`) und Katalogzuordnungen mit `KatNam` und
`KatBez` (je Katalog ein `BoQInfo/Ctlg`, wie bei der festgelegten Form mit `ExtDat`). Das Modell aus der `.P83` eines LV gleicht
dem Modell aus seiner von der GAEB-Toolbox geschriebenen `.X83` bis auf IDs, Textformatierung
und zwei Unterschiede: die Summen des LV (in der Referenzdatei nur der Umsatzsteuersatz), die
X83 nicht trägt, und `LumpSumItem`, das der Leser
für die Einheit `psch` setzt.

### Toleranzen

Echte GAEB-DA-2000-Dateien weichen oft von den Regeln ab. Der Leser übernimmt, was eindeutig ist,
meldet es und liest weiter; abgewiesen wird eine Datei nur aus den oben genannten Gründen.
Zeilenenden CR LF, LF, CR und CR CR LF (auch gemischt) und Schlüsselwörter in beliebiger
Schreibung werden ohne Meldung gelesen. Die Meldungen nennen Schlüssel, Zeilen und Anzahlen, nie
Werte.

| Regel | Schwere | Was geschieht |
|---|---|---|
| `GAEB-BR-D2000-001` | Fehler / Hinweis | `#begin[GAEB]` nach Leerzeilen: ab dort gelesen (anderer Text davor ist keine GAEB-DA-2000-Datei); Text nach `#end[GAEB]` wird übergangen (Hinweis) |
| `GAEB-BR-D2000-002` | Fehler | verirrte Zeilen (auch ein Element, dessen Schlüssel nicht aus Buchstaben, Ziffern und `_` in Klammern besteht), Objekte außerhalb von `GAEB`, ein `#begin` ohne einen solchen Namen in Klammern und ein `#end` ohne sein Objekt werden übergangen; Objekte, die vor dem `#end` eines umgebenden Objekts nicht geschlossen sind, werden dort geschlossen und behalten ihren Inhalt |
| `GAEB-BR-D2000-004` | Hinweis | `&#...;`, das keine gültige Ersetzung ist, bleibt Text |
| `GAEB-BR-D2000-006` | Hinweis / Warnung / Fehler | `Zeichensatz` fehlt oder unbekannt: ANSI (Windows-1252); eine UTF-8-Bytereihenfolgemarke geht dem Kopf vor; `UNICODE` wird als UTF-8 gelesen; ohne Bytereihenfolgemarke werden Bytes, die kein UTF-8 sind, als ANSI gelesen (Fehler), und es entscheiden nur die Bytes bis zur Zeile von `#end[GAEB]`; Byte 21 (und `&#21;`) ist in jedem Zeichensatz das Paragrafenzeichen `§` |
| `GAEB-BR-D2000-007` | Warnung | die Zähler `m\|n` nach `#end[GAEB]` (Objekte samt `GAEB`, Elemente samt leeren) weichen von der Datei ab oder haben eine andere Form; fehlende Zähler werden nicht gemeldet |
| `GAEB-BR-D2000-014` | Hinweis | leere Elemente gelten als fehlend |
| `GAEB-BR-D2000-029` | Hinweis | Folgezeilen, die bis zur Spalte der Schlüsselklammer eingerückt sind, werden als Fortsetzung gelesen |
| `GAEB-BR-D2000-008` | Fehler | eine Zahl, die sich nicht lesen lässt, fällt weg |
| `GAEB-BR-D2000-009` | Warnung | ein Datum ohne Punkte wird als `TTMMJJJJ` gelesen, eine Uhrzeit mit Sekunden übernommen; andere Formen und Daten oder Uhrzeiten, die es nicht gibt (`31.02.2026`, `25:00`), fallen weg |
| `GAEB-BR-D2000-010` | Warnung | `BezText` (nicht festgelegt) wird als `Bez` gelesen |
| `GAEB-BR-D2000-015` | Fehler | Teile einer Ordnungszahl, die nicht zu `LVGlied` passen (auch Zeichen hinter der letzten Stufe), fallen weg; ein `LVGlied` ohne brauchbare `Laenge` und mehr als 7 `LVGlied` (die Stufen von `BoQBkdn`) werden gemeldet |
| `GAEB-BR-D2000-016` | Fehler | Bereiche und Positionen auf einer Stufe |
| `GAEB-D2000-MAP-003` | Warnung | Marken von Textergänzungen ohne Gegenstück bleiben Text |
| `GAEB-D2000-MAP-004` | Warnung | Werte außerhalb der Werte von GAEB DA 2000 (Kennungen, Längen, Bereiche) fallen weg; Texte, die nur zu lang sind (Katalognamen, `TLKNr`, Textteile von `STLBBau`), bleiben |
| `GAEB-D2000-MAP-005` | Hinweis | ohne `LVGlied` wird die Gliederung aus den Ordnungszahlen abgeleitet |
| `GAEB-D2000-MAP-006` | Warnung | Steuerzeichen, die XML nicht erlaubt, werden entfernt |
| `GAEB-D2000-MAP-007` | Hinweis | Gliederungsstufen ganz ohne Wert: `Num` ist `No` für einen Index, sonst `Yes` |
| `GAEB-D2000-MAP-009` | Warnung | Strukturen ohne ihre Pflichtteile: `KatZuord`, `STLBBau`, `Mengensplit` und `Produkt` fallen weg; `AusfBeschr`, `LosGr` und `UnterBeschr` bleiben ohne die fehlenden Teile; Katalogzuordnungen in einer Datei ohne `LV` bleiben, aber kein `BoQInfo/Ctlg` legt ihre Kataloge fest |
| `GAEB-D2000-MAP-010` | Warnung | Bezüge auf eine Nummer, die die Datei nicht enthält (`BezugOZ`, `BezugAusfNr`, `ZuschlTMenge`, `LosNr`), fallen weg |

Ein `STLBBau`-Schlüssel, eine `ZuschlTMenge` oder ein `AuftrWertSchl`, deren Teile alle leer
sind, fallen ohne Meldung weg. `GAEB-D2000-MAP-001` fasst die
programmeigenen Schlüssel, die mit `_` beginnen, je Pfad zu `_*` zusammen. `Zertifikat` `N`
heißt „nicht vorhanden“ und ergibt kein `GAEBInfo/Certific`. In einem `ZusText` ist `TextRTF`
der vollständige Text (`DetailAddText`) und ein `Text` daneben der kurze (`OutlineAddText`).
`Position/Aufmass` wird noch nicht abgebildet.

`LandrixGaebDA2000ReadFile` (und `...Stream`, `...Buffer`) liefern nur das Syntaxmodell, wie
es abgebildet ist (keine Summen berechnet), mit der Erkennung der Datei und dem Ziel des Modells.

## GAEB 90

Seit 1.4 lesen `LoadFromFile` und `LoadFromStream` auch GAEB-90-Dateien der Austauschphasen 81
bis 86 (`.D81` bis `.D86`, am Inhalt erkannt: Sätze zu 80 Spalten). Wie bei GAEB DA 2000 wird
die Datei in das Syntaxmodell GAEB DA XML 3.3 abgebildet (`Target` und `OutputTarget`
3.3/2021-05 mit der Phase der Datei); `SourceFormat` ist `gfDA90`, `Source.SourcePhase` der
`DP` und `Source.SourceVersion` das `VERSDTA` des Satzes `00` wie gefunden. Der Hinweis
`GAEB-BOQ-003` vermerkt das Lesen.

```pascal
Options := LandrixGaebDA90DefaultReadOptions;
Options.Charset := gcsOem;          // die Datei ist OEM ...
Options.OemCodePage := gocCp437;    // ... in Codepage 437
Bill := TLandrixGaebBillOfQuantities.LoadFromDA90File('anfrage.d83', Options, Diags);
```

GAEB 90 gibt keinen Zeichensatz an. Standardmäßig (`Charset` = `LandrixGaebTypes.gcsUnknown`; qualifizieren, `LandrixGaebBoQ`
hat einen Zählstatus gleichen Namens) bedeutet eine
UTF-8-Bytereihenfolgemarke oder gültiges UTF-8 UTF-8, sonst entscheiden die Umlaute der ganzen
Datei zwischen ANSI (Windows-1252) und OEM (`OemCodePage`, Standard 850); die Wahl wird als
`GAEB-D90-FILE-001` gemeldet, `Source.SourceCharset` bleibt `gcsUnknown`. `Charset` und
`OemCodePage` übersteuern die Entscheidung (Unit `LandrixGaebDA90Reader`; immer mit
`LandrixGaebDA90DefaultReadOptions` beginnen); die Erkennung des Formats, die auf die Bytes
schaut, ändern sie nicht.

Fehlende Summen werden wie bei GAEB DA 2000 berechnet. Ein Angebot (84) zählt nach den Arten
seiner Sätze `21`; stammt eine Position aus einem `23` ohne `21`, hat sie keine Art, und die
fehlenden Summen des Angebots werden nicht berechnet (Warnung `GAEB-BOQ-004`). Die meisten
GAEB-90-Angebote sind so geschrieben; ihre Arten kommen über eine Zuordnung aus der Anfrage
([Der Vergabeprozess](process.md#summen)):

```pascal
Anfrage := TLandrixGaebBillOfQuantities.LoadFromFile('anfrage.d83', Diags, 0);
try
  Angebot := TLandrixGaebBillOfQuantities.LoadFromFile('angebot.d84', Diags, 0);  // GAEB-BOQ-004
  try
    Matching := TLandrixGaebMatching.Create(Anfrage, Angebot);
    try
      LandrixGaebFillMissingTotals(Angebot, Matching, Diags);  // GAEB-PRC-005, GAEB-PRC-006
    finally
      Matching.Free;
    end;
    Angebot.SaveToFile('angebot.x84', Diags);
  finally
    Angebot.Free;
  end;
finally
  Anfrage.Free;
end;
```

Die Abbildung folgt den Sätzen: Kopfsätze `00` bis `08`, die Gliederung aus Ordnungszahlen und
`OZMASKE` (Bereiche ohne Satz `11` werden abgeleitet), Positionen, Preise, Texte mit
Textergänzungen, Unterbeschreibungen, Teilmengen, Bezüge, Ausführungsbeschreibungen,
`STLB-Bau`, Vertragsbedingungen (`T0` bis `T9`), Lose und Losgruppen (eine Stufe `Lot` über den
Stufen der Maske), Lohnänderungen, Nachlässe und Skonto. Was kein Gegenstück hat, wird je
Satzart oder Feld einmal mit Anzahl gemeldet (`GAEB-D90-MAP-001`, `-002`); die Meldungen nennen
Satzarten, Felder und Zeilen, nie Werte. `ELandrixGaebError` wird ausgelöst für Eingaben, die
kein GAEB 90 sind, eine Datei ohne Satz `00` und andere Phasen als 81 bis 86 (etwa 88).

GAEB 90 kennt Auftraggeber (`03`) und Bieter (`04`) nur über eine freie Namenszeile. GAEB DA XML
verlangt in ihrer Adresse Straße, Postleitzahl und Ort (`OWN` in X83, `CTR` in X84); die
Bibliothek rät sie nicht aus der Namenszeile. Vor der Weitergabe ergänzen:

```pascal
if Bill.Owner.Exists and (Bill.Owner.Street = '') then
begin
  Bill.Owner.Street := 'Rathausplatz 1';
  Bill.Owner.PCode := '12345';
  Bill.Owner.City := 'Musterstadt';
end;
if Bill.Contractor.Exists and (Bill.Contractor.Street = '') then
begin
  Bill.Contractor.Street := 'Hauptstr. 2';
  Bill.Contractor.PCode := '12345';
  Bill.Contractor.City := 'Musterstadt';
end;
```

In Teile zerlegte Dateien (`.001`, `.002`, ...) werden nicht zusammengefügt: ein späterer Teil
hat keinen Satz `00` und wird abgewiesen. Teile nur zusammenfügen, wo bekannt ist, wie sie
geschnitten wurden.

### Toleranzen

| Regel | Schwere | Was geschieht |
|---|---|---|
| `GAEB-D90-FILE-001` | Hinweis | Zeichensatz und wie er gewählt wurde |
| `GAEB-D90-FILE-002` | Warnung | Umlaute von ANSI und OEM in einer Datei (Zeichensatz aus den Bytes gewählt, die kleinere Anzahl mindestens ein Zehntel der größeren) |
| `GAEB-D90-FILE-003` | Hinweis | Zeilenenden CR CR LF (LF, CR LF und CR ohne Meldung), mit `NUL NUL` verkettete Sätze, Ctrl-Z oder `NUL`-Auffüllung am Ende, Leerzeilen, Bytereihenfolgemarke |
| `GAEB-D90-FILE-004` | Hinweis / Warnung | Sätze kürzer (mit Leerzeichen aufgefüllt) oder länger (gekürzt) als 80 Spalten |
| `GAEB-D90-FILE-005` | Warnung | `NUL` oder Ctrl-Z in Sätzen (als Leerzeichen gelesen), Bytes, die kein gültiges UTF-8 sind |
| `GAEB-BR-D90-002` | Warnung | Satznummern fehlen oder sind nicht lückenlos |
| `GAEB-BR-D90-013` | Warnung | Vertragsbedingungen mitten im LV (als `Award/AddText` gelesen) |
| `GAEB-BR-D90-014` | Hinweis | Satzarten, die GAEB 90 nicht definiert (freier Bereich 70 bis 89, Herstellersätze), werden übersprungen |
| `GAEB-D90-MAP-004` | Warnung | Kennzeichen außerhalb der Werte von GAEB 90 |
| `GAEB-D90-MAP-008` | Warnung / Hinweis | Zahlen, die keine Ziffern sind, werden ausgelassen; Leerzeichen statt führender Nullen werden gelesen; `ZEITANS` (vier Nachkommastellen) wird kaufmännisch auf die zwei von `TimeQu` gerundet |
| `GAEB-D90-MAP-009` | Warnung | Sätze ohne den Satz, zu dem sie gehören, werden ausgelassen |
| `GAEB-D90-MAP-014` | Hinweis | Pflichtteile, für die GAEB 90 keine Quelle hat, werden gefüllt (`BoQInfo/Name`, `PrjInfo/NamePrj`, ein leeres `LblTx`, `GAEBInfo/Date` aus `LVDATUM`); ohne brauchbares `LVDATUM` bleibt `GAEBInfo/Date` fehlend; die Adresse von Auftraggeber (`03`) und Bieter (`04`) hat nur den Namen, `Street`, `PCode` und `City` bleiben fehlend |
| `GAEB-D90-MAP-016` | Warnung | Bezüge (`28`, `35`, `45`) auf eine Nummer, die nicht in der Datei steht, werden ausgelassen |
| `GAEB-D90-MAP-018` | Warnung | das LV endet ohne seinen Schlusssatz `99`; LV-Sätze nach dem ersten `99` werden ausgelassen und unter `GAEB-D90-MAP-009` gezählt |

Der Kopf der Unit `LandrixGaebDA90Mapping` nennt alle Regeln mit ihrer Schwere. Das aus der
`.D83` eines LV gelesene Modell gleicht dem aus seiner von der GAEB-Toolbox geschriebenen `.X83`,
abgesehen von IDs, Textformatierung und Abweichungen, wo GAEB 90 keine Quelle hat oder die
Toolbox eigenen Konventionen folgt: `PrjInfo/NamePrj` und `BoQInfo/Name` (gefüllt, siehe
`GAEB-D90-MAP-014`), eine Postleitzahl, die die Toolbox aus der Namenszeile des Auftraggebers nimmt, Namen
und `Num` der Gliederungsstufen, der Umsatzsteuersatz aus Satz `99` (X83 trägt keine Summen) und
`LumpSumItem` für die Einheit `psch`.
`LandrixGaebDA90ReadFile` (und `...Stream`, `...Buffer`) liefern nur das Syntaxmodell, wie es
abgebildet ist (keine Summen berechnet).

## Der Baum

| Mitglied | Inhalt |
|---|---|
| `Bill.Root` | Knoten der obersten Ebene in Dokumentreihenfolge |
| `Category.Children` | Bereiche, Ausführungsbeschreibungen, Bemerkungen, Positionen und Zuschlagspositionen |
| `Bill.AllItems` | alle Positionen und Zuschlagspositionen in Dokumentreihenfolge |
| `Bill.NodeCount`, `Bill.Nodes(I)` | jeder Knoten in Dokumentreihenfolge |
| `Bill.FindCategory`, `Bill.FindItem` | ein Knoten nach Ordnungszahl (OZ), Ziffernteile nach Wert: `'1.10'` findet `'01.0010'`; der Knoten kommt in einem `out`-Parameter, das Ergebnis sagt gefunden, nicht gefunden oder mehrdeutig (`gfrAmbiguous`), siehe [Rezepte](recipes.md) |

Jeder Knoten hat `Kind` (`gnkCategory`, `gnkItem`, `gnkMarkupItem`, `gnkRemark`, `gnkPerfDescr`),
`OZ` wie geschrieben, `RNoIndex`, `Parent`, `Path` (wie in Meldungen) und `SyntaxNode`. Unbekannte
Arten in einem `else`-Zweig behandeln: spätere Versionen können welche ergänzen.

Sichten gehören dem LV: nie freigeben. Sie bleiben gültig, bis sie entfernt werden, bis `Refresh`,
bis eine Strukturänderung scheitert (dann sind alle Sichten freigegeben) oder bis das LV freigegeben
wird. `SetShortText` und `SetLongText` einer Position geben auch ihre Ergänzungssichten frei.

## Werte

```pascal
Item := Node as TLandrixGaebItem;
if Item.Qty.HasValue then
  WriteLn(LandrixXmlUtf8ToString(Item.Qty.Text), ' ', string(Item.QU));
```

Positionen haben `Qty`, `QU`, `UP`, `UPComp(1..6)`, `DiscountPcnt`, `IT`, die Positionsarten
(`IsAlternative`, `IsBase`, `Provisional`, `IsLumpSum`, `HourIt`, `NotApplicable`, `NotOffered`,
`QtyTBD`), Unterbeschreibungen, Teilmengen, Bezüge (`RefRNo`, `RefPerfNo`, `RefBaseItem`) und
Katalogzuordnungen. Bereiche und das LV haben `Total` und den Block `Totals`; das LV hat
Auftraggeber, Auftragnehmer, Bedarfsträger, Vergabedaten, Gliederungsstufen, Lose und Losgruppen.

`CountStatus` sagt, ob ein Knoten in die Summe seines Elternknotens eingeht: `gcsCounts`,
`gcsNotCounted` (Alternative, Bedarfsposition ohne Gesamtbetrag, entfällt) oder `gcsUnknown` (ein
Angebot X84 trägt die Positionsarten der Anfrage nicht; siehe [Prozess](process.md)).

## Nachhaltigkeitswerte

GAEB DA XML 3.4 gibt Positionen Nachhaltigkeitsindikatoren (`Sustainability/Indicator`) mit
Wert, Einheit, Umrechnungsfaktor und Werten je Lebenszyklusphase, und dem LV einen Katalog der
Indikatorschlüssel (`CtlgSustainability`):

```pascal
for K := 0 to Item.SustainabilityIndicatorCount - 1 do
begin
  Indicator := Item.SustainabilityIndicators(K);
  case Indicator.Value(Value) of
    gfsOK: WriteLn(string(Indicator.Key), ' = ', LandrixXmlUtf8ToString(Value.Text),
      ' ', string(Indicator.UoM));
    gfsAbsent: WriteLn(string(Indicator.Key), ': kein Wert');
  else
    WriteLn(string(Indicator.Key), ': unbrauchbarer Wert ', string(Indicator.ValueText));
  end;
end;
```

Die Werte sind im Schema `xs:float`. Die Bibliothek hält sie als Text, genau wie geschrieben
(`ValueText`, `ConversionFactorText`), und liefert den exakten Dezimalwert des Textes
(`TLandrixGaebDecimalText`) mit einem Zustand: `gfsOK`, `gfsAbsent` (kein Attribut),
`gfsInvalid` (keine Zahl, ein leeres Attribut, oder null, negativ bzw. `-INF` beim Umrechnungsfaktor),
`gfsNonFinite` (`INF`, `-INF`, `NaN`) und `gfsRange` (außerhalb des Bereichs des
Gleitkommatyps). Ein fehlender Umrechnungsfaktor ist `gfsAbsent`; die Bibliothek nimmt dafür
keinen Wert an. `LandrixGaebFloatToDecimal` wendet dieselben Regeln auf beliebigen Text an.

Zum Schreiben nimmt `SetValue` eine Dezimalzahl, `TrySetValueText` einen Text, der so bleibt,
wie er übergeben wird (`'1E3'`); beide nehmen nur Werte mit Zustand `gfsOK` an.
`AddSustainabilityIndicator` und `AddStage` lösen bei leerem oder vorhandenem Schlüssel eine
Exception aus; `Find...` meldet einen doppelten Schlüssel als `gfrAmbiguous` (das Schema 3.4
verbietet ihn nicht). Wird der letzte Indikator entfernt, entfällt `Sustainability`. Der
Katalog wird mit `SustainabilityCatalogCount`, `SustainabilityCatalog` und
`FindSustainabilityCatalog` gelesen und mit `SetSustainabilityCatalog` und
`RemoveSustainabilityCatalog` geändert. GAEB DA XML 3.2 und 3.3 haben keine
Nachhaltigkeitswerte; wird ein solches Dokument als 3.2 oder 3.3 gespeichert, gibt es eine
Exception, im Modus `gwmBestEffort` werden sie ausgelassen und gemeldet (`GAEB-WRT-001`).

## Texte

`ShortText` und `LongText` liefern Klartext zur Anzeige. Für die Struktur (Absätze, Listen,
Tabellen, Bilder, Textergänzungen) den Text besuchen:

```pascal
type
  TPrinter = class(TLandrixGaebTextVisitor)
  public
    procedure Visit(const AEvent: TLandrixGaebTextEvent); override;
  end;

procedure TPrinter.Visit(const AEvent: TLandrixGaebTextEvent);
begin
  case AEvent.Kind of
    gteText: Write(string(AEvent.Text));
    gteEndParagraph: WriteLn;
  else
    ;  // spätere Versionen können Arten von Ereignissen ergänzen
  end;
end;

Printer := TPrinter.Create;
try
  LandrixGaebVisitText(Item.DetailTextNode, Printer);
finally
  Printer.Free;
end;
```

Textergänzungen (`Complements`) haben Nummer, Art (Auftraggeber oder Bieter), Überschrift, Inhalt
und Abschluss; ein Bieter füllt sie mit `SetBodyText` oder `SetBodyNumber`.

## Nur das Syntaxmodell

Ohne Fassade liest `LandrixGaebXmlReadFile` (Unit `LandrixGaebXmlReader`) in ein
`TLandrixGaebXmlGAEB` und liefert die Erkennung (Format, Ziel). `LandrixGaebDetectFile` (Unit
`LandrixGaebDetect`) erkennt nur Format und Ziel, auch für GAEB DA 2000 und GAEB 90. Für
GAEB DA 2000 meldet sie zusätzlich den Kopf wie gefunden: `SourceVersion` (1.0, 1.1, 1.2),
`SourcePhase` (DP, auch für Phasen ohne XML-Gegenstück) und `SourceCharset` (`Zeichensatz`), für
GAEB 90 `SourceVersion` (`VERSDTA`) und `SourcePhase` (`DP`) des Satzes `00`. `Target` bleibt
leer, es beschreibt nur GAEB DA XML. GAEB DA 2000 und GAEB 90 lesen: siehe oben.

## Mengenermittlung: Positionen und Zeilen

`TLandrixGaebQuantityDetermination` (Unit `LandrixGaebQtyDeterm`, seit 1.7) lädt eine X31- oder
eine DA11-Datei, am Inhalt unterschieden, und gibt ihre Positionen als flache Liste mit OZ und
Aufmaßzeilen. Sie ist eine Sicht auf das Syntaxmodell (`Document`), wie
`TLandrixGaebBillOfQuantities` es für ein Leistungsverzeichnis ist.

```pascal
QD := TLandrixGaebQuantityDetermination.LoadFromFile('aufmass.d11', Diags, 0);
try
  for I := 0 to QD.ItemCount - 1 do
  begin
    Item := QD[I];
    WriteLn(string(Item.OZ), ' ', string(Item.RNoIndex), ': ', Item.RowCount, ' Zeile(n)');
    for J := 0 to Item.RowCount - 1 do
      WriteLn('  ', string(Item.Rows[J]));
  end;
  if QD.Date = '' then
    QD.Date := '2026-12-23';        { vom Schema verlangt, DA11 hat kein Datum }
  QD.SaveToFile('aufmass.x31', Diags);
finally
  QD.Free;
end;
```

- `OZ` verbindet die `RNoPart` der Bereiche darüber und der Position mit `.`, wie
  `TLandrixGaebNode.OZ` eines LV. `Rows[J]` ist die Zeile ohne die elf führenden Leerzeichen
  (die Spalten 12 bis 80 eines Satzes der REB-VB 23.003), `RawRows[J]` ist `QTakeoff/@Row`, wie
  es im Dokument steht. `Qty` ist `QtyDeterm/Qty` des Dokuments, wenn es eine hat (`HasQty`);
  die Bibliothek berechnet sie nicht aus den Zeilen.
- `FindItem(AOZ, ARNoIndex, AItem)` findet eine Position über OZ und Index. Teile nur aus
  Ziffern zählen nach ihrem Wert, wie im LV: `1.1.10` findet `01.01.0010`.
- Das Dokument bezieht sich auf ein Leistungsverzeichnis. `Item.FindInBill(Bill, Node)` gibt
  die Position eines geladenen LV mit derselben OZ und demselben Index, `QD.FindItemOf(Node,
  Item)` die Aufmaßzeilen zu einer Position des LV. Beide antworten `gfrFound`, `gfrNotFound`
  oder `gfrAmbiguous`, wie `FindItem` des LV. Ob das LV dasjenige ist, zu dem das Dokument
  erstellt wurde, entscheidet der Aufrufer (`RefBoQName` ist der Name, den das Dokument nennt).
- `Date`, `MethodDescription`, `OrderDescription`, `ProjectDescription` und `RefBoQName` lesen
  und setzen die Werte des Dokuments. Alles andere ist über `Document` erreichbar; nach einer
  Änderung seiner Struktur (Positionen oder Bereiche ergänzt oder entfernt, `RNoPart` oder
  `RNoIndex` geändert) `Refresh` aufrufen: es baut die Liste neu auf und gibt die vorher
  ausgegebenen Positionen frei.
- `SaveToFile` und `SaveToStream` schreiben GAEB DA XML für `OutputTarget`: das Ziel der Datei,
  oder 3.3 Ausgabe 2021-05 für eine Datei der 3.3 Ausgabe 2019-11, die nur gelesen wird. Es
  wird nichts konvertiert: das Dokument wird geschrieben, wie es ist, und im Standard gegen das
  Schema des Ziels geprüft.
- `LoadFromDA11File` und `LoadFromDA11Stream` nehmen die Optionen des DA11-Lesers (Zeichensatz,
  Größengrenze). `Source` ist die Erkennung der Eingabe.
- Ein Leistungsverzeichnis wird mit `ELandrixGaebError` abgewiesen.

## Mengenermittlung (X31)

Seit 1.7 wird die Mengenermittlung (Austauschphase 31, Dateien `.x31`) in ein eigenes
Syntaxmodell gelesen: `LandrixGaebXmlReadQDFile`, `LandrixGaebXmlReadQDStream` und
`LandrixGaebXmlReadQDBuffer` (Unit `LandrixGaebXmlReader`) liefern ein `TLandrixGaebXmlGAEBQD`.
Gelesen werden GAEB DA XML 3.2 (2013-10), 3.3 (2019-11, 2021-05, 2023-01) und 3.4 (2026-09);
`LandrixGaebTargetIsSupportedQD` beantwortet das für ein Ziel.

```pascal
procedure Rows(ABody: TLandrixGaebXmlBoQBodyQD);
var
  I, J: Integer;
  Item: TLandrixGaebXmlItemQD;
begin
  { ein Bereich enthält Bereiche oder eine Positionsliste }
  for I := 0 to ABody.BoQCtgy.Count - 1 do
    Rows(ABody.BoQCtgy[I].BoQBody);
  if ABody.HasItemlist then
    for I := 0 to ABody.Itemlist.Item.Count - 1 do
    begin
      Item := ABody.Itemlist.Item[I];
      for J := 0 to Item.QtyDeterm.QDetermItem.Count - 1 do
        WriteLn(string(Item.RNoPart), ': ', string(Item.QtyDeterm.QDetermItem[J].QTakeoff.Row));
    end;
end;

Doc := LandrixGaebXmlReadQDFile('aufmass.x31', Diags, 0, Det);
try
  { Doc.QtyDeterm.QtyDetermInfo.MethodDescription: REB23003-1979 oder REB23003-2009 }
  Rows(Doc.QtyDeterm.BoQ.BoQBody);
finally
  Doc.Free;
end;
```

Das Dokument verweist auf ein Leistungsverzeichnis und enthält es nicht: `QtyDeterm.BoQ`
wiederholt die Gliederung (`BoQBkdn`), die Bereiche und die Positionen mit ihrem `RNoPart`, und
eine Position trägt ihre Aufmaßzeilen, sofern sie welche hat (`QTakeoff/@Row`, 80 Zeichen im Aufbau der REB-VB 23.003).
Die Zeilen bleiben Text; die Bibliothek rechnet sie nicht aus. `CtlgAttachment/Attachment/Data`
bleibt, wie es in der Datei steht (`TLandrixXmlUtf8`), und wird nicht dekodiert.

Das Modell des Leistungsverzeichnisses und seine Fassade lesen diese Dateien nicht:
`LandrixGaebXmlReadFile` und `TLandrixGaebBillOfQuantities.LoadFromFile` lösen
`ELandrixGaebError` aus und nennen die Funktionen oben; ebenso weist `LandrixGaebXmlReadQDFile`
ein Leistungsverzeichnis ab.

## DA11 (REB-VB 23.003)

Seit 1.7 wird eine DA11-Datei, die Mengenermittlung nach REB-VB 23.003 in Sätzen zu 80 Spalten,
in das Modell der X31 gelesen (`TLandrixGaebXmlGAEBQD`, GAEB DA XML 3.3 Ausgabe 2021-05):
`LandrixGaebDA11ReadFile`, `LandrixGaebDA11ReadStream` und `LandrixGaebDA11ReadBuffer` (Unit
`LandrixGaebDA11Reader`). `LandrixGaebDetectFile` meldet eine solche Datei als `gfDA11` mit der
Ausgabe der REB-VB in `SourceVersion`.

```pascal
Doc := LandrixGaebDA11ReadFile('aufmass.d11', LandrixGaebDA11DefaultReadOptions, Diags, Det, Target);
try
  Doc.GAEBInfo.Date := '2026-12-23';   { vom Schema verlangt, DA11 hat kein Datum }
  LandrixGaebXmlWriteQDFile(Doc, Target, 'aufmass.x31', LandrixGaebXmlDefaultWriteOptions, Diags);
finally
  Doc.Free;
end;
```

| DA11 | X31 |
|---|---|
| Satz `00`, Spalten 3-10 (Auftrag) | `QtyDetermInfo/OrdDescr` |
| Satz `00`, Spalten 17-20 (Ausgabe der REB-VB) | `QtyDetermInfo/MethodDescription` (`REB23003-2009`) |
| Satz `00`, Spalten 21-71 (Überschrift) | `QtyDetermInfo/ProjDescr` |
| Satz `00`, Spalten 72-80 (OZ-Maske) | `BoQ/BoQBkdn`: ein Eintrag je Platzhalter `1` bis `4` (`BoQLevel`), `P` (`Item`) und `I` (`Index`); eine leere Maske ist `1122PPPPI` |
| Satz `11`, Spalten 3-11 (OZ) | die Bereiche und die Position: `RNoPart` je Teil der Maske, Leerzeichen als Nullen gelesen, `RNoIndex`; die Sätze einer OZ sind eine Position |
| Satz `11`, Spalten 12-80 | `QDetermItem/QTakeoff/@Row` hinter elf Leerzeichen; die Zeilen einer Position in Dateireihenfolge |
| Satz `99` | angenommen, nicht verlangt, ausgelassen |

- Gelesen wird nur die Ausgabe 2009 der REB-VB (im Satz `00` steht `2009`); eine Datei einer
  anderen Ausgabe, eine Datei mit unbrauchbarer OZ-Maske und eine Datei mit einem zweiten Satz
  `00` lösen `ELandrixGaebError` aus.
- Die Zeilen sind Text wie in einer X31-Datei: die Bibliothek rechnet sie nicht aus.
- Eine X31 ordnet die Zeilen nach Positionen und die Positionen nach Bereichen. Sätze einer OZ,
  die in der Datei nicht aufeinander folgen, kommen in ihrer Position zusammen. Eine Position
  steht in ihrem Bereich, in der Reihenfolge der ersten Sätze dort; ein Bereich steht an der
  Stelle seines ersten Satzes. Die Reihenfolge der Positionen und der Zeilen über Positionen
  hinweg ist deshalb nicht die der Datei.
- `GAEBInfo/Date` bleibt fehlend (`GAEB-D11-001`): vor dem Schreiben oder Prüfen setzen.
- Der Zeichensatz wird wie bei GAEB 90 bestimmt (`Charset` und `OemCodePage` der Optionen).
- Die Fassade des Leistungsverzeichnisses liest DA11 nicht:
  `TLandrixGaebBillOfQuantities.LoadFromFile` löst `ELandrixGaebError` aus und nennt
  `TLandrixGaebQuantityDetermination.LoadFromFile` und die Funktionen oben.

| Regel | Schwere | Bedeutung |
|---|---|---|
| `GAEB-D11-001` | Information | `GAEBInfo/Date` bleibt fehlend |
| `GAEB-D11-002` | Warnung | Sätze einer anderen Art als `00`, `11` und `99`, ausgelassen |
| `GAEB-D11-003` | Fehler | Satz `11` mit einer OZ, die leer ist oder nicht zur Maske passt, ausgelassen |
| `GAEB-D11-004` | Warnung | Steuerzeichen durch Leerzeichen ersetzt |

Der Satzleser ist der von GAEB 90 und meldet, was er findet, unter seinen Regeln
`GAEB-D90-FILE-001` bis `005` (Zeichensatz, Zeilenenden, Satzlängen, Steuerbytes).
