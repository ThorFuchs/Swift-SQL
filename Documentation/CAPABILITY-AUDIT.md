# Capability-Audit: erster Repository-Überblick

**Bestandsaufnahme vom 18. Dezember 2026.** Geprüfte Codebasis ist der
Feature-Branch `work/f1-sql-core` auf `abb54e4d756d3cded225e124c9b29978a6af7a18`;
dieses Audit ergänzt eine Abdeckungskorrektur im selben Arbeitsstand. Die API
ist experimentell. Das Dokument beschreibt vorhandene, ausdrücklich begrenzte
Teilformen und ihre Belege, keine vollständige SQLite-Konformität oder Freigabe.
Spätere Builder-Messungen und begrenzte F3C-Erweiterungen wurden nach dem
ursprünglichen Audit ergänzt; dessen Hashbeleg gilt für die damalige Dokumentfassung.

## Kurzüberblick

Swift-SQL enthält einen Swift-Wertsyntaxbaum mit begrenzter Konstruktion und
SQLite-Emitter. Der Root-Produktionsumfang ist das SwiftPM-Produkt und Modul
`SQL`: keine externen Paketabhängigkeiten und keine Datenbankverbindung.
Konstruktion, Syntaxzulassung, native Engine-Fähigkeit und Ausführungsbefugnis
sind getrennte Aussagen. Der Consumer besitzt Verbindung, Transaktion,
Autorisierung, Ausführung und Ergebnisverarbeitung.

| Frage | Befund |
| --- | --- |
| Was lässt sich erzeugen? | Begrenzte SELECT-/Ausdrucksformen und ausdrücklich gewählte Teilmengen für zusammengesetzte Abfragen, Fenster, JSON/FTS, DML und DDL. |
| Was wird zurückgegeben? | SQL-Text und geordnete Bindings als getrennte Werte: `RenderedSQL`, `RenderedMutation` oder `RenderedSchema`. |
| Was läuft nativ? | Ausgewählte erzeugte Statements wurden auf Linux gegen SQLite **3.54.1** und unabhängige Referenzen ausgeführt. Das ist keine Aussage über jede SQLite-Version oder jeden Provider. |
| Wie wird ausgeführt? | Der separate experimentelle SQLite-Adapter nimmt `RenderedSQL` entgegen und delegiert an die vorhandene Consumer-Transaktion. DML- und Schema-Ausführung sind nicht durch diesen Adapter qualifiziert. |
| Ist das freigegeben? | Nein. Die API ist experimentell; Apple-Plattform- und weitere Qualifikationsgates sind offen. [Issue #2](https://github.com/ThorFuchs/Swift-SQL/issues/2) bleibt offen. |

Die vollständige lesbare [Familienmatrix](CAPABILITY-FAMILY-MATRIX.md) enthält
alle 132 ursprünglichen IDs mit zugelassenen und offenen Teilformen. Die
Präfixe stehen für Ausdrücke (`E`), Abfragen (`Q`), Schreiboperationen (`W`),
Schema (`D`), Administration (`A`), Funktionen (`FN`), JSON (`J`), Volltext
(`T`), Vektoren (`V`) und weitere Erweiterungen (`X`). Maßgeblich
für konkrete Einträge und Evidenzverweise bleibt das
[Familien-Ledger](../Handoff/FAMILY-LEDGER.json). Der Matrixgenerator wird auch
im CI-Skript auf Übereinstimmung geprüft. Nach der unten dokumentierten
F3C-Erweiterung stehen **100 auf PARTIAL**, **16 auf HOLD**, je **6 auf OWNER bzw.
DEFERRED** und **4 auf EXCLUDED**. Kein Eintrag ist als familienweit `PASS`
markiert. Diese Zahlen sind keine Prozent- oder Fertigstellungsquote: Eine
Familie kann mehrere unterschiedlich qualifizierte Formen enthalten.

## Profile: was ausdrücklich gewählt werden muss

Die festen Profile erweitern sich kumulativ:

```text
baseline → f2a → f2b → f2c → f2d → f3a → f3b → f3c
```

Alle festen Profile nennen aktuell SQLite 3.54.1 als Syntaxziel. `emit()`
verwendet standardmäßig `.baseline`; spätere Formen müssen ausdrücklich über
`emit(profile: .f2a)` bis `.f3c` angefordert werden. Ein allein mit
`SQLiteProfile(version:)` erzeugtes Versionsprofil schaltet die späteren
experimentellen Wellen nicht frei. `admits` prüft Syntaxzulassung, nicht die
Version einer verbundenen Engine oder das Vorhandensein einer Extension.
Siehe [Profilimplementierung](../Sources/SQL/Dialects/SQLiteProfile.swift) und
[DocC: Dialects and execution](../Sources/SQL/SQL.docc/DialectsAndExecution.md).

| Profil | Enthaltene, teilweise qualifizierte Bereiche | Wichtige Grenze |
| --- | --- | --- |
| `.baseline` | SELECT, benannte Quellen und grundlegende Joins/Klauseln, Ausdrücke, Bindings und die feste F1-Funktionsmenge. | Kein allgemeines SQL; spätere Profilformen werden abgewiesen. `NULLS FIRST/LAST` hat eine eigene Versionsprüfung. |
| `.f2a` | Zusätzliche Operatoren, CASE/CAST, Zeilenwerte, mehr geprüfte skalare Funktionen und caller-beschriebene Skalarfunktionsaufrufe. | Funktionsbeschreibung registriert oder prüft keinen nativen Provider. |
| `.f2b` | Unterabfragen, abgeleitete Quellen, VALUES, UNION/INTERSECT/EXCEPT, WITH/RECURSIVE und weitere Join-/Indexformen. | Komma-FROM, strukturierte EXPLAIN-Wrapper und WITH vor DML bleiben offen. |
| `.f2c` | Aggregate mit FILTER/teilweise ORDER BY, benannte und Inline-Fenster, Frames und ausgewählte Analysefunktionen. | Nur die angegebenen Signaturen und gültigen Kombinationen; Fenster-DISTINCT und andere nicht zugelassene Kombinationen werden abgewiesen. |
| `.f2d` | Ausgewählte JSON-/JSONB-Skalar-, Mutations-, Aggregat- und Tabellenfunktionen sowie FTS5-Abfrage-/Hilfsfunktionen. | Eine passende native JSON-/FTS5-Fähigkeit und ein vorhandener Provider sind gesondert nötig. |
| `.f3a` | Strukturierte INSERT-, UPDATE- und DELETE-Teilmengen, RETURNING und begrenztes UPSERT. | Keine vollständige DML-Grammatik; Ausführung ist separat. |
| `.f3b` | Strukturierte CREATE-/ALTER-/DROP-Teilmengen für Tabellen, Indizes und Views. | Keine vollständige Schema-Grammatik; native Zulässigkeit und Schema-Ausführung bleiben separat. |
| `.f3c` | FTS5-Tabellendefinition mit benannten Spalten, UNINDEXED, IF NOT EXISTS sowie typisierten detail-/columnsize-Optionen. | FTS5 muss nativ verfügbar sein; weitere Moduloptionen und Ausführung bleiben separat. |

Die vollständigen Signaturen stehen in [F1-Funktionen](../Specification/F1-FUNCTIONS.json),
[F2A-Funktionen](../Specification/F2A-FUNCTIONS.json) und den
[Profil-Feature-Registern](../Specification/README.md). Die Register enthalten
auch Arity-, Rollen- und Ausschlussregeln; die Tabelle oben ersetzt sie nicht.

## Was im Detail vorhanden ist

### SELECT und Ausdrücke

- `Select` unterstützt nichtleere Projektionen mit Aliasen und Wildcards,
  `DISTINCT`, benannte Quellen, Joins, `WHERE`, `GROUP BY`, `HAVING`,
  `ORDER BY`, `LIMIT` und `OFFSET` in den jeweils zugelassenen Formen.
- `Identifier`, `QualifiedName`, `Bind`, `Literal`, `Field<Value>` und
  `Table` halten Namen, Werte und Rollen auseinander. Der Swift-Builder
  unterstützt hostseitige `if`/`else`/`for`-Beiträge und normalisiert in einen
  konkreten Syntaxbaum. Ein Swift-Feldtyp beweist weder SQLite-Speicherklasse
  noch Ergebnis-Nullability.
- Vorhanden sind unter anderem arithmetische und logische Operatoren,
  Vergleiche, NULL-Prüfungen, COLLATE, Listen-IN und BETWEEN. F2A ergänzt
  bitweise Operatoren, `IS DISTINCT FROM`, LIKE/GLOB, CASE, CAST, JSON-Operatoren
  und strukturierte Zeilenwertvergleiche/-mitgliedschaft. `MATCH` und `REGEXP`
  benötigen im nativen Kontext einen passenden Provider.
- F2B ergänzt skalare und korrelierte Unterabfragen, EXISTS und IN-Subqueries,
  `VALUES`, abgeleitete Quellen, zusammengesetzte Abfragen, CTEs und
  Materialisierungshinweise. Details und native Einschränkungen stehen in
  [F2B](../Specification/Swift-SQL-F2B.html) und
  [F2B-FEATURES.json](../Specification/F2B-FEATURES.json).
- F2C unterstützt ausgewählte Aggregate und Fensterfunktionen wie
  `row_number`, `rank`, `dense_rank`, `ntile`, `lag`, `lead`, `first_value`,
  `last_value` und `nth_value`, einschließlich zugelassener Frames. Welche
  FILTER-, ORDER- und Fensterkombinationen gelten, steht in
  [F2C-FEATURES.json](../Specification/F2C-FEATURES.json).

### JSON und FTS5

F2D enthält begrenzte JSON-/JSONB-Aufrufe für Konstruktion, Extraktion,
Änderung und Inspektion, JSON-Aggregate sowie `json_each`/`json_tree` und ihre
zugelassenen JSONB-Varianten. FTS5 enthält unter anderem `MATCH`, eine
Tabellenabfrage mit einem Suchargument und ausgewählte Hilfsfunktionen wie
`bm25`, `highlight` und `snippet`. Argumentrollen und Arity sind im
[F2D-Register](../Specification/F2D-FEATURES.json) festgelegt.

Die Oracle-Tests haben ausgewählte JSON- und FTS5-Formen auf dem aufgezeichneten
SQLite-Build tatsächlich ausgeführt. Das registriert keine Extension beim
Consumer und beweist keine Verfügbarkeit auf anderen Plattformen. Die begrenzte F3C-Form für `CREATE VIRTUAL TABLE ... USING fts5`
unterstützt benannte Spalten, `UNINDEXED`, `IF NOT EXISTS` sowie `detail` und `columnsize`; Tokenizer- und
weitere Moduloptionen bleiben offen. Siehe [F3C](../Specification/Swift-SQL-F3C.html)
und die Qualifikationsbelege für [Tabellen](../Evidence/F3C/fts5-table.json)
und [Optionen](../Evidence/F3C/fts5-detail-columnsize.json).
JSON-Ausdrücke in generierten Spalten und einem partiellen Ausdrucksindex sind
nur für die konkret belegten Fälle abgedeckt.

Ein vorhandenes Beispiel für die explizite Profilwahl:

```swift
import SQL

let query = Select {
    Expression.call(JSONFunction.extract, [.bind(.text("{\"a\":1}")), .bind(.text("$.a"))])
}
let output = try query.emit(profile: .f2d)
// output.sql == "SELECT json_extract(?1, ?2)"
// output.bindings == [.text("{\"a\":1}"), .text("$.a")]
```

Das Beispiel erzeugt SQL; es führt selbst keine Datenbankabfrage aus. Das
[externe Consumer-Witness](../Tools/ConsumerWitness/Sources/SQLConsumerWitness/main.swift)
prüft dieselbe Form ausführbar.

### Datenänderungen: F3A

`Insert`, `Update` und `Delete` erzeugen `RenderedMutation`. Vorhanden sind
unter anderem `VALUES`, `DEFAULT VALUES` und strukturierte Query-Quellen für
INSERT; `INSERT OR ...`; UPDATE-Zuweisungen einschließlich Zeilen- und
Query-Tupeln; eine begrenzte `UPDATE FROM`-Quelle; WHERE und RETURNING.
UPSERT unterstützt eine einzelne `DO NOTHING`- oder `DO UPDATE`-Klausel mit
optionalem spaltenbasiertem Konfliktziel, `excluded`, zulässigen Zuweisungen
und optionalem Update-WHERE.

Offen sind unter anderem mehrere UPSERT-Klauseln, Ausdrucks-/Collation-/
Prädikat-Konfliktziele, `WITH` vor DML sowie `UPDATE`/`DELETE ORDER BY LIMIT`.
Die genaue Oberfläche und Referenzfälle stehen in
[F3A-FEATURES.json](../Specification/F3A-FEATURES.json),
[F3A-Spezifikation](../Specification/Swift-SQL-F3A.html) und
[F3A-Evidenz](../Evidence/F3A/). SQLite entscheidet weiterhin über
Zieltabellen, Konfliktsemantik, Query-Breite und native Fehler.

### Schema: F3B

Vorhanden sind begrenzte strukturierte Formen für:

- `CREATE TABLE` mit optional TEMP/IF NOT EXISTS und geordneten Spalten;
  Typvokabular `INTEGER`, `REAL`, `TEXT`, `BLOB`, `NUMERIC` oder kein Typ;
  einfache Spalten-PRIMARY-KEY-, NOT-NULL- und UNIQUE-Constraints.
- Literale Defaults, benannte Collations, einzelne Spalten-REFERENCES mit
  ausgewählten Aktionen, Spalten-CHECK und generierte VIRTUAL-/STORED-Spalten.
  Foreign-Key-Durchsetzung bleibt eine Consumer-Verbindungseinstellung.
- `CREATE TABLE AS` mit strukturierter Query, `CREATE VIEW`, `CREATE INDEX`
  einschließlich Ausdruckstermen und optionalem partiellem Prädikat,
  `WITHOUT ROWID`/`STRICT`, `ALTER TABLE` für Umbenennen, Spalte hinzufügen
  oder entfernen und `DROP TABLE/INDEX/VIEW/TRIGGER`.

Tabellenweite PRIMARY-KEY-/UNIQUE-/CHECK-/FOREIGN-KEY-Constraints,
Triggerdefinitionen und virtuelle Tabellendefinitionen sind nicht als
vollständig implementiert zu verstehen. SQLite prüft die tatsächliche
Zulässigkeit, zum Beispiel `STRICT`-Typen, ALTER-Einschränkungen, bestehende
Daten und Abhängigkeiten. In gespeicherten View-, CHECK-, generierten Spalten-
und Indexdefinitionen werden Bindings rekursiv abgewiesen; `CREATE TABLE AS`
kann dagegen separate Query-Bindings enthalten. Siehe
[F3B-FEATURES.json](../Specification/F3B-FEATURES.json),
[F3B-Spezifikation](../Specification/Swift-SQL-F3B.html) und
[F3B-Evidenz](../Evidence/F3B/).

## Grenzen und Zuständigkeiten

- Der Kern ist kein ORM, kein Reverse-Parser und kein Datenbanktreiber. Er
  bietet keine beliebigen Raw-SQL-Fragment-Callbacks. Bestehende Raw-SQL- und
  Transaktionswege des Consumers bleiben eigenständig.
- Ein ausgegebenes SELECT ist keine Read-only- oder Autorisierungsentscheidung.
  Der Adapter besitzt keine Transaktion und ändert die Policy nicht.
- Vektorprovider, RTree, allgemeine virtuelle Tabellen und optionale
  Math-/Perzentilfunktionen sind eigene offene Qualifikationsbereiche;
  SQLite-Vector und sqlite-vec sind unterschiedliche Provider. Triggergrammatik
  und weitere Engines sind vertagt. ATTACH/DETACH, Statement-Listen,
  Extension-Loading und SQLite-FFI gehören nicht zum DSL-Umfang.
- Native Registrierung von Funktionen, FTS-Administration, PRAGMA,
  Transaktionen, VACUUM und ähnliche Betriebsoperationen sind vom Consumer
  zu entscheiden. Ein beschriebener Skalarfunktionsname beweist keinen
  registrierten oder autorisierten Funktionsaufruf.
- Konstruktion hat harte Grenzen von 128 Ebenen, 100.000 logischen Knoten und
  4.096 Listenelementen. Emission hat separat konfigurierbare Limits; der
  Default umfasst unter anderem 1.048.576 SQL-Bytes und 999 Bindings.
  Grenzen und Diagnosen stehen in [Diagnostics.swift](../Sources/SQL/Syntax/Diagnostics.swift).
- Bindungswerte bleiben getrennt und in Vorkommensreihenfolge; derzeit werden
  dichte nummerierte `?N`-Platzhalter erzeugt. Benannte, sparse oder
  wiederverwendete Parameter-Slot-Identität ist nicht qualifiziert.
  UTF-8-Identität wird nicht normalisiert. NUL ist in gebundenem Text möglich,
  während NUL in Identifiern und Textliteralen diagnostiziert wird.

## Nachweise und noch offene Gates

| Nachweis | Tatsächlich belegter Umfang | Grenze |
| --- | --- | --- |
| Linux Core und SQLite | Lokale Audit-/CI-Läufe: Swift 6.4.2, je 114 Tests in Debug/Release, neun Compile-Negativfälle, 262 native SQLite-3.54.1-Fälle, DQS-Gegenkontrollen. [Auditlauf](../Evidence/Audit/capability-audit.json), [früherer CI-Lauf](../Evidence/F5/ci-local-validation.json) | Quellhashgebundene Läufe; keine pauschale Aussage für andere Engines oder alle Syntaxkombinationen. |
| Dokumentation | 84 ausführbare DocC-/Spezifikationsbeispiele im aktuellen Auditlauf. [Beleg](../Evidence/Audit/capability-audit.json) | Beispielausführung ist keine native SQLite-Ausführung. |
| Linux und WASI | Strikter externer Consumer auf Linux und als WASI-Executable mit WasmKit 0.3.1 ausgeführt. [Beleg](../Evidence/F5/linux-wasi-automation.json) | Kein nativer SQLite-Adapter auf WASI abgeleitet. |
| SQLite-Adapter | Separater Adapter gegen gepinnte Swift-SQLite-Revision `57e5063bb584c343d70843277741f6977acc59c3`; je 16 Debug-/Release-Tests im aufgezeichneten Linux-Lauf. [Beleg](../Evidence/F3B/table-options.json) | Kein Bestandteil des Root-Produktgraphen; Apple und DML-/Schema-Adapter sind nicht qualifiziert. |
| Hosted CI | GitHub meldet den [Linux-/WASI-Lauf für `abb54e4`](https://github.com/ThorFuchs/Swift-SQL/actions/runs/50303564112) erfolgreich. Der vorangehende Lauf ist [als API-Status belegt](../Evidence/F5/hosted-ci-3b7693f.json). | Die gehosteten Rohartefakte waren über die Cloud-Netzwerkregeln nicht unabhängig herunterladbar; die Runner-Imageversion ist veränderlich. |
| Performance / Diagnose | Lokale [dynamische](../Evidence/F4/runtime-builder.json) und [statische](../Evidence/F4/static-builder.json) Builder-Messungen, begrenzte [Allocator-Beobachtungen](../Evidence/F4/glibc-requested-bytes.json) und [SourceKit-LSP-Proben](../Evidence/F4/sourcekit-isolated-diagnostics.json). | Eine [spätere Messung](../Evidence/F4/glibc-windowed-builder.json) grenzt beobachtete glibc-Aufrufe auf das Builder-Schleifenfenster ein; ein weiterer [Vergleich](../Evidence/F4/nested-reused-builder.json) prüft mehrfach verwendete verschachtelte Ausdrücke auch nativ. Keine vollständige Allokationszählung, allgemeine Performance-Rangliste oder grafische IDE-Qualifikation. Der LSP-Server meldete keine Dokumentversionen. |
| Apple | Ein [konkreter Folgepfad](Qualification/APPLE-FOLLOWUP.md) ist vorbereitet. | Tatsächliche macOS-/iOS-SDK-, Deployment-, Laufzeit-, Consumer- und Apple-SQLite-Nachweise fehlen weiterhin. |

Aktuelle Reproduktion und erforderliche getrennte Gates stehen in
[Handoff/QUALIFICATION.md](../Handoff/QUALIFICATION.md). Die Remote-CI-Status-
und Archivangaben oben gelten für die genannten Commits, nicht automatisch für
spätere Änderungen.

## Audit-Funde und Abgleich

1. Die bisherige Root-README bezeichnete CTEs, Fenster, JSON sowie DML/DDL
   pauschal als spätere Arbeit. Sie ist jetzt als Einstieg aktualisiert; die
   historischen F1-Dokumente bleiben historische Baselines.
2. Im Ledger stand `FN08` trotz vorhandener caller-beschriebener Skalarfunktion
   auf `HOLD`. Der Eintrag ist jetzt `PARTIAL` mit F2A-Spezifikation, Tests und
   nativen Provider-/Missing-Provider-Gegenproben. Aggregate, Fenster,
   Registrierung und Providerverfügbarkeit bleiben offen.
3. Frühere Resttexte in `E25`, `E26`, `E27`, `Q01`, `Q04`, `Q09`, `Q12`,
   `Q17` und `D01` widersprachen später belegten Teilformen. Sie wurden gegen
   die jeweiligen Feature-Register, Swift-Tests und Oracle-Fixtures präzisiert;
   keine Familie wurde dadurch als vollständig abgeschlossen markiert.

Dieses erste Audit ist eine quellen- und beleggestützte Übersicht, keine neue
vollständige semantische Prüfung aller 132 Familien. Ein späterer Audit muss
Änderungen an Code, Ledger, Profilen, nativen Fähigkeiten und Plattformgates
erneut gegen den dann aktuellen Commit prüfen.
