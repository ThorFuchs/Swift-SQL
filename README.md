# Swift-SQL

An engine-independent Swift syntax layer for SQL, with a concrete bounded AST,
parameter-pack authoring DSL and SQLite emitter. The experimental implementation
includes the F1 SELECT baseline and explicitly selected subsets of later query,
JSON/FTS, mutation and schema profiles. SQL semantics stay explicit; execution
belongs to the consumer.

**Experimental implementation. No stable API or production release.**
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

## F1 baseline surface

| Area | Admitted forms |
| --- | --- |
| SELECT | Projection, aliases, `*`, `table.*`, DISTINCT |
| Sources | Named table with optional schema and alias; INNER/LEFT JOIN with ON/USING; CROSS JOIN without constraint |
| Clauses | WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET |
| Expressions | Column references, bindings, literals, unary/binary operators, NULL tests, IN/NOT IN, BETWEEN, COLLATE, grouping |
| Functions | count/count(*), sum, total, avg, min/max, length, lower/upper, abs, coalesce, nullif, typeof, hex; checked arities, with DISTINCT only in admitted forms |
| Authoring | Typed descriptors, KeyPath lookup, role-checked builder, host if/else/for and immutable modifiers |
| Output | One SQL string plus separate, numbered, occurrence-ordered bindings |

Additional bounded forms for CTEs, subqueries, windows, compound queries,
JSON/FTS, DML and DDL are available only in explicitly selected experimental
profiles. They are partial, and syntax admission does not prove a native
provider or execution capability. Vector providers, schema macros and result
mapping remain outside the admitted subset. See the
[capability audit](Documentation/CAPABILITY-AUDIT.md) and its
[132-family matrix](Documentation/CAPABILITY-FAMILY-MATRIX.md) for the actual
scope, evidence and open work.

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
python3 -B Tools/build_capability_matrix.py --check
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
Swift version. WASI has a separately recorded consumer run; Apple deployment
and execution gates remain open.

## Language documentation

- [DocC catalog](Sources/SQL/SQL.docc/SQL.md): authored API reference and nine topical guides.
- [Language specifications and feature registers](Specification/README.md): F1 and experimental F2A–F3B subsets.
- [Swift-SQL F1 Language Specification](Specification/Swift-SQL-F1.html): normative,
  standalone project Editor's Draft in W3C-style HTML, with stable rule IDs,
  grammar and linked conformance witnesses. Not a W3C publication.
- [External consumer witness](Tools/ConsumerWitness/README.md): Linux and WASI.
- [SQLite qualification adapter](Adapters/SQLite/README.md): separate package,
  pinned consumer revision, no change to the root dependency graph.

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

- [Capability audit and current profile overview](Documentation/CAPABILITY-AUDIT.md)
- [Architecture](Documentation/ARCHITECTURE.md)
- [Modern Swift design audit R2](Documentation/DSL-AUDIT-R2.md)
- [F1 implementation and qualification](Documentation/F1-IMPLEMENTATION.md)
- [Roadmap](ROADMAP.md)
- [R0/R1 grammar mapping in Swift-SQLite](https://github.com/ThorFuchs/Swift-SQLite/tree/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax)
- [Original compiler design witnesses](Experiments/BuilderWitness/README.md)

The experimental adapter is a separate qualification seam, not a shipping
root product. This repository does not change the shipping Swift-SQLite engine,
its existing Predicate API or its zero-dependency contract. See [F1b evidence](Evidence/F1b/README.md).
