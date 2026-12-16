# R2 — modern Swift DSL design audit

2026-12-16. Evidence classes: DESIGN, SOURCE-REVIEW, WITNESS (native Swift
6.2.1 Linux), HOLD (Swift 6.4/production SQL). No API freeze or implementation
admission. R0: 132 grammar families, 30 independent SQL checks PASS, vector
and native renderer HOLD. Those are not DSL execution tests.

Historical audit snapshot: later [F1 implementation](F1-IMPLEMENTATION.md) and
[native Swift 6.4.2 receipts](../Evidence/F1/README.md) add actual SQL-emitter
evidence. The original measurements below remain unchanged.

## Primary references

- [Swift 6.4 release](https://www.swift.org/blog/swift-6.4-released/)
- [Swift language reference 6.4](https://docs.swift.org/latest/documentation/the-swift-programming-language/)
- [Swift API design guidelines](https://www.swift.org/documentation/api-design-guidelines/)
- [WWDC26 What's new in Swift](https://developer.apple.com/videos/play/wwdc2026/262/)
- [WWDC26 What's new in SwiftUI](https://developer.apple.com/videos/play/wwdc2026/269/)
- [WWDC26 Swift Group Lab](https://developer.apple.com/videos/play/wwdc2026/8001/)
- [ContentBuilder](https://developer.apple.com/documentation/swiftui/contentbuilder)
- [Apple TN3211](https://developer.apple.com/documentation/technotes/tn3211-resolving-swiftui-source-incompatibilities-for-state-and-contentbuilder)
- Swift Evolution [SE-0289](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0289-result-builders.md),
  [SE-0348](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0348-buildpartialblock.md),
  [SE-0393](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0393-parameter-packs.md),
  [SE-0408](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0408-pack-iteration.md),
  [SE-0351](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0351-regex-builder.md),
  [SE-0458](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0458-strict-memory-safety.md),
  [SE-0507](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0507-borrow-accessors.md),
  [SE-0527](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0527-rigidarray-uniquearray.md).

Apple ContentBuilder defers content-role constraints to conditional
conformances; it is a SwiftUI API, not a new Swift syntax keyword. Avoid
SwiftUI dependency and concrete SwiftUI TupleContent/availability coupling.
Apple's type-checking improvements are not measured results for our DSL.

## Frontier projects — findings, not dependencies

Point-Free StructuredQueries v0.39.2 (latest release at inspection):
- [QueryExpression](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Sources/StructuredQueriesCore/QueryExpression.swift)
  has a primary associated QueryValue type.
- [QueryFragment](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Sources/StructuredQueriesCore/QueryFragment.swift)
  stores raw/typed binding segments and emits SQL and binds.
- [QueryFragmentBuilder](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Sources/StructuredQueriesCore/QueryFragmentBuilder.swift)
  uses clause-specific builder overloads and heterogeneous pack expansion.
- [Select](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Sources/StructuredQueriesCore/Statements/Select.swift)
  carries typed result tuples and joined table packs, explicitly optionalizing
  output/table types for outer joins. This is a credible design challenge
  for our typed projection layer, not a requirement to replicate all types.
- [TableMacro](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Sources/StructuredQueriesMacros/TableMacro.swift)
  generates members/conformances; [manifest](https://github.com/pointfreeco/swift-structured-queries/blob/0.39.2/Package.swift)
  uses SwiftSyntax dependencies. Macro isolation matters.

[Vapor SQLKit](https://github.com/vapor/sql-kit) is a broad SQL serializer/
builder toolkit with explicit [dialect abstraction](https://github.com/vapor/sql-kit/blob/main/Sources/SQLKit/Database/SQLDialect.swift).
Learn from identifier quoting, bind ordering, dialect capabilities, grammar
roles; do not inherit raw-fragment centric semantics or NIO dependency.
[RegexBuilder SE-0351](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0351-regex-builder.md)
is the most compelling standard-library analogy: native alternative syntax
for an existing language, typed results, reusable components, and source
locations for diagnostics. Avoid legacy fixed-arity overload families.

## Audit findings and dispositions

| ID | Finding | Disposition |
|---|---|---|
| R2-01 | Role-list builder is simple, but every child may trigger a constrained conversion; partial blocks can create inference/copy costs. | Promote pack/conditional-conformance B to leading challenger; retain A oracle. |
| R2-02 | Result type of hetero content must not become the persisted statement type. | Normalize at each clause boundary to concrete AST; bounded traversal, no Any. |
| R2-03 | Fixed typed projections and runtime variable lists have different output contracts. | Separate APIs; optionalization and codec admission in consumer. |
| R2-04 | Swift macro availability is not dependency isolation. | Handwritten schema/keypath first; macro authoring separate, test resolved graph. |
| R2-05 | Role check doesn't prove schema, affinity or SQL semantic type. | Explicit three validation boundaries. No arbitrary static coercion. |
| R2-06 | Native engine extensions need structured dialect-specific grammar. | Checked functions/module signatures and explicit extension nodes, no raw escape in coverage claims. |
| R2-07 | SQL identifiers/values/literals/parameters are different roles. | Preserve precise bytes and binding order, test SQLite DQS disabled or equivalent strict admission; do not change existing defaults silently. |
| R2-08 | Generic AST equality/Hashable can conflate canonical Unicode spellings or floating point bit patterns. | Define exact syntax identity and separate source metadata; do not promise a generic synthesized identity. |
| R2-09 | Parentheses, unary +, collation, JSON provenance, expression indexes and NULL are not mere formatting. | Never rewrite algebraically; differential SQL oracle and planner witness for indexes. |
| R2-10 | Recursive enums and host loops can allocate before emission or overflow stack on teardown. | Explicit input limits and negative stress, bounded flattening, safe arena experiment only if necessary. |
| R2-11 | No reason to expose async/actor/unsafe implementation for pure emission. | Sendable values, strict memory safety and typed throws in core. |
| R2-12 | New stdlib APIs may have deployment availability limitations even on new toolchains. | macOS15/iOS18/Linux/WASI gates; use modern internals only with qualified availability. |
| R2-13 | Builder diagnostics can become remote generic constraint failures. | Negative compile corpus and source-aware diagnostics (fileID/line/column) without leaking file paths or bind contents. |
| R2-14 | Blanket specialization/inlining can enlarge binaries or freeze internals. | Measure release cross-module costs, use selectively. |

SQLite references for R2-07/R2-09: [compile options](https://sqlite.org/compile.html),
[expression indexes](https://sqlite.org/expridx.html),
[expressions](https://sqlite.org/lang_expr.html), [JSON](https://sqlite.org/json1.html).

## Native witnesses

[BuilderWitness](../Experiments/BuilderWitness/README.md) compiles and executes
three builder variants. Pack B uses unconstrained buildBlock, a heterogeneous
Group<each Item>, deferred role conformance, pack iteration, conditional/optional
content and loops. Four combinations of flag and dynamic array all normalize
to the same ordered toy projection list as A and C. Wrong role fails to compile.
KeyPath/schema witness compiles typed alias and heterogeneous projection pack;
unknown member fails compilation (diagnostic quality not yet good). Neither
test is a SQL emitter. No 6.4-specific feature was compiled.

36 typecheck process samples, 12 shapes, all exit 0. Median wall seconds:

| children | A list | B pack | C partial |
| --- | ---: | ---: | ---: |
| 1 | .184 | .108 | .156 |
| 20 | .142 | .140 | .137 |
| 100 | .153 | .138 | .243 |
| 500 | 1.165 | .532 | 2.958 |

At 500, B is promising (~2.19x faster than A in this specific micro-witness).
Not a Swift 6.4 measurement, production claim, incremental build or runtime
throughput result. Common definitions in all samples; startup, host conditions
and caching not isolated. Three repetitions per cell, flat static lists only.

## Swift 6.4 feature disposition

Core: ordinary result builders, immutable values, role wrappers, generic
keypaths, Sendable, typed throws, strict memory safety. Candidate B: packs
and conditional conformances, with static and dynamic list tests. Optional:
macro schema generation, compiler-friendly projection packs. Swift 6.4
borrow/mutate accessors (SE-0507), Ref/MutableRef, Span/RawSpan, Iterable
(SE-0516), Containers UniqueArray/RigidArray (SE-0527) are valuable
candidates for internal buffers and traversal; only adopt after real
profiling and platform floor probes. Keep copyable AST. @specialized and
@inline(always) only measured, not blanket; Swift Build and SBOM checks for
reproducibility. Do not use underscored compiler features or require
experimental flags in the released core. Integer generics may express
fixed vector dimension in a separate adapter, never inferred SQL typing.

## Exit criteria for next wave

Implement small bounded engine-free SELECT core, compare A and B on actual
SQL nodes (including mixed roles, nested expressions, branches, dynamic lists),
negative compilation and emitted AST/text/bind equivalence. Qualify Swift
6.4.2 macOS/Linux, iOS deployment floor, WASI separately. Verify native
SQLite 3.54.1 and actual Apple capabilities and candidate 3.55.0 in a
consumer harness, including original independent SQL oracle; no provider
winner or native extension admission implied. Then qualify richer SQL
grammar, projection shape and optional macros separately. No reverse parser
on critical path. See [roadmap](../ROADMAP.md).
