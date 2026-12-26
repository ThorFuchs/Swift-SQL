# F1 — executable SELECT core

2026-12-16. Experimental implementation following the R2 architecture audit.

## Package and authoring boundary

`SQL` is the only library product. Its syntax and authoring values are Sendable;
rendering is synchronous and throws `SQLError`. No database connection, actor,
task, macro expansion, execution adapter or raw SQL closure is stored in the tree.
The development executable SQLOracleFixtures uses Foundation to export fixtures;
Foundation is absent from the library. There are no external package dependencies.

The manifest uses Swift tools 6.4, language mode 6, macOS 15 and iOS 18 deployment
declarations. Deployment declarations are not SDK/device execution evidence.

SQLBuilder collects a heterogeneous parameter pack without requiring each builder
method to decide its grammar role. Conditional conformances decide whether the
result is ProjectionContent, ExpressionContent or OrderingContent. Each receiving
clause immediately normalizes into arrays of concrete nodes. The statement type
does not retain the generic Swift authoring tree. Branches use a sealed enum;
optional content and runtime arrays have conditional role conformances.

A wildcard is projection-only; a bare expression is not an ordering term.
`.asc()` / `.desc()` or OrderingTerm make that role explicit. Handwritten
Field<Value> and Table<Schema> supply compile-time spelling and declared value
expectations. KeyPath dynamic-member access has no String fallback for unknown
properties. `.column(\.field)` resolves collisions with Table's own properties.
Actual affinity, nullability and aggregate output types remain native/codec questions.

`SQL.Expression` is a concrete struct exposing a closed Syntax enum. Factories
track depth and logical node count. No public initializer bypasses them with an
arbitrary recursive tree. Syntax equality is deliberately not synthesized.
Identifier hashing and SQLValue equality use explicit UTF-8/IEEE-bit identity.
When Foundation is also imported, qualify `SQL.Expression` to avoid its name collision.

## Emission contracts

| Concern | F1 rule |
| --- | --- |
| Statement | One SELECT, canonical clause order, no trailing semicolon |
| Parameters | Numbered ?1 through ?N, one slot per occurrence, no value deduplication |
| Bind domain | NULL, Int64, finite Double, UTF-8 String and bytes |
| Literals | Explicit SQL literal; strings escape single quotes, blobs use hex, NUL text literal rejected |
| Names | Each Identifier is one component; a.b inside one Identifier stays one quoted name |
| Name roles | Columns have 1–3 components, tables 1–2, wildcard qualifier one Identifier |
| Empty names | Quoted empty identifiers are preserved; native schema resolution decides validity |
| Ordering | Explicit ordinal requires a positive output position; unknown wildcard width is native-validated |
| Repeated clauses | First duplicate singleton clause diagnoses; no replacement or implicit AND |
| Operators | Preserve child order and explicit grouping; no algebraic simplification |
| Errors | Structured diagnostics carry no identifier/literal/bind content |

An integer literal in ORDER BY retains SQLite's positional meaning even when
supplied through OrderTarget.expression. Explicit `.ordinal` adds intent and
range checks; it does not invent different native syntax. To express a bound
scalar sort expression, use a binding explicitly.

INNER/LEFT JOIN require ON or nonempty USING in this first profile. CROSS JOIN
admits no constraint. SQLite has additional permissive join forms; they remain
outside this subset. Aggregation legality, column existence, native functions,
collations and authorization are not proven by a successfully rendered statement.

SQLiteProfile.baseline names 3.54.1 syntax admission. NULLS FIRST/LAST checks the
documented 3.30.0 syntax boundary. This profile is not runtime discovery and does
not imply JSON, FTS or vector extension installation. Those are F2 work.

## Resource boundaries

Construction has hard ceilings of 128 expression levels, 100,000 logical syntax
nodes across a statement and 4,096 items in one normalized list. Failed input is
not retained; an invalid statement carries its first diagnostic and may retain
its already-admitted prefix. Repeated wrapping cannot retain an ever-deeper failed
expression. Qualified names are validated when admitted to normalized column/table
syntax. Caller-owned QualifiedName data is not implicitly admitted SQL syntax.

Emission additionally accepts an explicit SQLLimits value:

| Budget | Default | Accounting |
| --- | ---: | --- |
| SQL bytes | 1,048,576 | UTF-8 source including escaped quotes, separators and placeholders |
| Nodes | 100,000 | Statement, selection, expression, source, join and ordering visits; shared expressions count per occurrence |
| Expression depth | 128 | Root expression = 1; each child adds 1 |
| Bindings | 999 | Occurrences, independent of unique values or engine build limit |
| Binding bytes | 16,777,216 | UTF-8 text/blob bytes; integer/real each 8; NULL 0; repeated occurrences count again |
| Clause items | 4,096 | Projection, JOIN/USING lists, expression list and ordering list |

These are library budgets. SQLite may have lower configured column, function,
expression-depth or host-parameter limits. Native preparation remains required.
Negative limits diagnose. Growth checks subtract from nonnegative remaining
capacity before adding; blob hex sizing avoids multiplication overflow.

Host Swift loops and user-defined content conformances can execute arbitrary code
and allocate before normalization. Built-in contributions check bounds before
append; custom contributions are checked at clause boundaries. Already allocated
payloads are checked before the emitter grows its own buffer. This is not a host
code sandbox or a claim that SELECT syntax grants read-only execution authority.

## Verification design

1. Swift Testing covers exact emitted bytes/binds, reusable Sendable values,
   schema/member authoring, host branch/loop content, duplicate clauses and
   exact-boundary resource rejection. Construction stress includes teardown.
2. Four compile-negative witnesses require useful grammar/member diagnostics,
   with a positive control to distinguish correct rejection from a broken module.
3. SQLOracleFixtures emits actual SQL/binds from concrete ASTs. An independent
   Python catalog supplies handwritten SQL, expected binding sequence and result
   rows. Strict DQS is mandatory; a negative control rejects a missing quoted
   column. Index checks inspect whether the expected expression index is used.
4. Tools/qualify.py records compiler/target, empty dependency graph, debug and
   optimized strict-safety tests, negative compilation and the native oracle.
   It rejects a source tree that changes during its run.
5. Test-only list A and partial-block C builders compare with pack B on real
   nodes. Local typecheck measurements do not establish an IDE/runtime performance
   winner or a stable public builder ABI.

See `Evidence/F1/` for curated input hashes and receipts. The R2 toy-string witness
is retained as historical evidence and does not substitute for these tests.

## Remaining admission work

- macOS and the iOS simulator run in CI, see [platform evidence](../Evidence/Platforms/README.md).
  Real devices and the macOS 15 and iOS 18 runtimes remain open. Linux/WASI
  external consumer and pinned Linux SQLiteSwift public API tests are recorded
  separately in [F1b evidence](../Evidence/F1b/README.md).
- Native extension/provider functions, collations, schema and execution policy.
- Diagnostics in a graphical IDE. Heap requests, time and compile cost over representative
  statements are in [Authoring costs](AUTHORING-COSTS.md).
- Rich grammar F2/F3 and separately qualified typed result packs/macros F4.

No release or merge follows automatically from a passing local receipt.
