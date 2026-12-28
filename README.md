# Swift-SQL

An engine-independent Swift syntax layer for SQL: queries, changes and schema
statements as concrete values, a parameter-pack authoring DSL and a bounded
SQLite emitter. SQL semantics stay explicit; execution belongs to the consumer.

**[Website and documentation](https://thorfuchs.github.io/Swift-SQL/)**: examples with their output, guides and the API reference.

**Before 1.0.** A new minor version can change the API, see the [changelog](CHANGELOG.md).

```swift
.package(url: "https://github.com/ThorFuchs/Swift-SQL.git", from: "0.2.0")
```

Swift tools 6.4, Swift 6 language mode. Library product and module: `SQL`.
The core has no package dependencies, Foundation, SwiftUI, macro plugin,
database connection, parser or arbitrary SQL-fragment callback.

## A query is a value

```swift
import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

let d = Table("documents", schema: Documents()).aliased(as: "d")

let query = Select {
    d.id
    d.title
}
.from(d)
.where(d.category.eq(Bind(.text("research"))))
.orderBy {
    d.title.asc(nulls: .last)
    d.id.asc()
}
.limit(Bind(.integer(20)))

let output = try query.emit()
// output.sql:
// SELECT "d"."id", "d"."title" FROM "documents" AS "d"
// WHERE ("d"."category" = ?1)
// ORDER BY "d"."title" ASC NULLS LAST, "d"."id" ASC LIMIT ?2
// (Actual output is one line, without a terminating semicolon.)
// output.bindings: [.text("research"), .integer(20)]
```

`Field<Value>` states a declared Swift expectation. It does not create a schema,
prove SQLite storage classes or infer result nullability. A field that overlaps
a `Table` member is available through an explicit key path: `table.column(\.name)`.
In files importing Foundation, use `SQL.Expression` for explicit type annotations
to distinguish it from `Foundation.Expression`.

## What it covers

| Area | Forms |
| --- | --- |
| SELECT | Projection, aliases, `*`, `table.*`, DISTINCT, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET |
| Sources | Tables with optional schema and alias, joins, joins in parentheses, comma-separated sources, derived tables, `VALUES`, JSON table functions, FTS5 table queries |
| Combined queries | `WITH` and `WITH RECURSIVE`, UNION and the other compound operators, scalar, `EXISTS` and `IN` subqueries |
| Expressions | Columns, bindings, literals, operators, CASE, CAST, LIKE, GLOB, MATCH, row values, NULL tests, IN, BETWEEN, COLLATE |
| Functions | Scalar, math, date and time, aggregates with FILTER and ORDER BY, window functions with frames, JSON, FTS5 auxiliary functions, SQLite-Vector's full scan |
| Changes | INSERT from values or a query, upsert, UPDATE with FROM, DELETE, RETURNING, each after an optional `WITH` |
| Inspection | EXPLAIN and EXPLAIN QUERY PLAN for queries and changes |
| Schema | CREATE TABLE with column and table constraints, generated columns, STRICT and WITHOUT ROWID, CREATE TABLE AS, ALTER TABLE, indexes, views, FTS5 tables, DROP |
| Authoring | Typed descriptors, KeyPath lookup, role-checked builder, host if/else/for and immutable modifiers |
| Output | One SQL string plus separate, numbered, occurrence-ordered bindings |
| DuckDB (experimental) | Queries with [checked rules](Documentation/DUCKDB.md): the same values as in SQLite, or an error |

Not there yet: triggers and schema macros.
Transactions, PRAGMA and maintenance commands stay with the consumer. The
[family ledger](Handoff/FAMILY-LEDGER.json) lists the admitted and missing forms
of every statement, and [Evidence](Evidence) what was checked against SQLite.

## Contracts

- `Bind`, `Literal`, `Identifier`, name components and ordinals stay separate.
- Repeating a singleton clause diagnoses; use explicit SQL `.and(...)` to combine predicates.
- NULL, empty IN lists, unary plus, collation, grouping and operand order retain native SQL meaning.
- Identifier/text identity is UTF-8 byte identity. Non-finite real values are rejected.
- Recursive construction and retained syntax have hard ceilings; emission checks byte, node, depth and binding budgets.
- Host Swift builder code and custom authoring conformances are not a sandbox.
  SELECT syntax is not an execution-authorization or read-only guarantee.

See [F1 implementation contract](Documentation/F1-IMPLEMENTATION.md) for precise
limits, grammar boundaries and native-validation responsibilities.

## Build and qualify

```bash
swift test
python3 -B Tools/qualify.py --output-dir .qualification/f1
python3 -B Tools/builder_benchmark.py --output .qualification/builder-benchmark.json
```

Qualification pins Swift 6.4.2 by default, runs debug and optimized tests with
strict concurrency/memory-safety checking, verifies an empty dependency graph,
checks negative compilation and executes emitted SQL against independent native
SQLite references. The oracle requires Python with `Connection.setconfig` and
records its actual engine version; strict DQS is mandatory.

`--require-sqlite-version 3.54.1` requires the first consumer's exact baseline.
`--oracle-python` and `--sqlite-library-dir` select an explicit local oracle
environment. No tool rewrites the manifest or silently substitutes an older
Swift version. WASI requires a separate run.

`Tools/qualify_platforms.py --lane linux|macos|ios` runs the tests and the external
consumers per platform; [Evidence/Platforms](Evidence/Platforms/README.md) has the receipts.

## Language documentation

- [DocC catalog](Sources/SQL/SQL.docc/SQL.md): authored API reference and nine topical guides.
- [Swift-SQL F1 Language Specification](Specification/Swift-SQL-F1.html): normative,
  standalone project Editor's Draft in W3C-style HTML, with stable rule IDs,
  grammar and linked conformance witnesses. Not a W3C publication.
- [External consumer witness](Tools/ConsumerWitness/README.md): Linux and WASI.
- [SQLite adapter](Adapters/SQLite/README.md): optional `SQLSQLiteAdapter` and `SQLSQLiteResults` products
  behind the `SQLiteAdapter` package trait; the default dependency graph stays empty.

Generate the DocC archive and compile and execute every Swift tutorial and
specification example:

```bash
python3 -B Tools/build_documentation.py --output-dir .qualification/docs
```

The resulting SQL.doccarchive is in the output directory. DocC warnings are
errors; the qualification also checks public symbol documentation, rule IDs,
local specification links and exact example results. No documentation plugin
or executable artifact is committed to the shipping package.

## Engineering implementation handoff

See [Handoff/README.md](Handoff/README.md) for the frozen F1b baseline and
remaining implementation waves, [CODEX-PROMPT.md](Handoff/CODEX-PROMPT.md)
for the dedicated session launch prompt, and [FAMILY-LEDGER.json](Handoff/FAMILY-LEDGER.json)
for the 132 original grammar-family scope and coverage register.

## Architecture and evidence

- [Architecture](Documentation/ARCHITECTURE.md)
- [Modern Swift design audit R2](Documentation/DSL-AUDIT-R2.md)
- [F1 implementation and qualification](Documentation/F1-IMPLEMENTATION.md)
- [Queries for DuckDB](Documentation/DUCKDB.md)
- [What statements cost](Documentation/AUTHORING-COSTS.md)
- [Release 0.2.0: what was checked](Documentation/RELEASE-0.2.0.md)
- [Could Swift-SQL support DataFusion?](Documentation/DATAFUSION-FEASIBILITY.md)
- [Roadmap](ROADMAP.md)
- [R0/R1 grammar mapping in Swift-SQLite](https://github.com/ThorFuchs/Swift-SQLite/tree/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax)
- [Original compiler design witnesses](Experiments/BuilderWitness/README.md)

The experimental adapter is an opt-in product of the root package. Without the
`SQLiteAdapter` trait SwiftPM does not resolve Swift-SQLite, so the SQL core keeps
its zero-dependency graph. This repository does not change the shipping
Swift-SQLite engine or its existing Predicate API. See [F1b evidence](Evidence/F1b/README.md).
