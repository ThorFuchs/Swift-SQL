# Swift-SQL — architecture baseline R2

Date: 2026-12-16. Proposed architecture, not frozen API or release admission.
The first consumer profile is SQLite. The core is independent of every engine.

The first executable candidate is described in [F1 implementation](F1-IMPLEMENTATION.md)
and [its qualification receipts](../Evidence/F1/README.md). This baseline remains
the architectural contract; its grammar inventory is not a completeness claim.

## Scope and direction

Swift DSL -> normalized SQL AST -> validated dialect emitter -> SQL + typed binds
-> consumer adapter -> native database preparation and execution.

A query is a value, not a live database handle. SQL source text remains a
first-class alternative at the consumer. No ORM, schema mutation by inference,
query optimizer, execution, parser or reverse compiler in the forward core.
No portability claim merely because a statement renders for two dialects.

Core module candidate: SQL. Internal file groups Syntax, DSL, Dialects, Emission.
Separate macro authoring package/manifest if necessary to keep the default
SwiftPM resolved graph genuinely empty. Consumer adapters must not change the
existing Swift-SQLite core's zero-dependency contract without explicit review.

## Representation and type system

- Canonical copyable, Sendable value syntax: closed recursive expression enum,
  statement/relation/clause structs, role-specific wrappers. Preserve children,
  precedence, grammar forms, literals, parameters, aliases, and explicit order.
  No raw fragment or emitter closure as a canonical node. Keep source diagnostics
  outside structural identity; use byte-exact identifier/text comparisons where
  required, not Swift String's canonical-equivalence equality. Explicitly define
  floating-point representation/NaN policy before promising equality or hashing.
- Typed authoring edges: schema Field<Value>, ColumnRef<Value>, SelectionItem,
  OrderingTerm, Assignment, JoinConstraint. These types encode grammar roles
  and declared value expectations, not proof of actual SQLite schema or result
  storage class. Untyped/dynamic expressions remain admissible explicitly.
- Preferred challenger: shared content builder with a heterogeneous parameter
  pack; validate role via conditional conformances at the clause boundary and
  immediately normalize to the concrete AST. Keep list builder A as reference;
  partial-block C as comparison. No public type-state explosion or generic
  syntax tree retained across all clauses. Fixed typed projection packs are an
  optional separate consumer abstraction; runtime-shaped projection remains
  independent. Outer joins, aggregate and nullability semantics need evidence.
- Immutable fluent modifiers represent named clauses; duplicate singleton
  clauses diagnose (never overwrite/merge implicitly). No implied AND, JOIN,
  filter, order, implicit type affinity or eager SQL expression evaluation.
  Distinguish SQL CASE from host if; SQL AND/OR from Swift short-circuiting.
  Prefer .eq/.isNull/.isDistinctFrom etc over ambiguous host operators.
- Handwritten typed schema descriptors plus KeyPath dynamic-member access are
  a promising first surface. Macros may generate equivalent descriptors, never
  SQL execution or implicit object graph persistence. Explicit SQL names and
  aliases; no string-based dynamic-member fallback for typed schema.
- Public AST remains reusable and Copyable. Consider a uniquely owned internal
  emitter buffer, borrowed inspection and consuming builders only after data
  from release benchmarks and target-availability checks.

## Three distinct validation boundaries

1. Swift grammar-role validation where statically expressible.
2. Emission checks for structural completeness, dialect capability requirements,
   identifier/literal validity, parameter layout and resource budgets.
3. Native prepare/execute checks for actual schema, dynamic types, connection
   authorization, read/write policy, transaction and execution budgets.

No constructible AST or rendered statement grants execution authority.

## Dialects and extensibility

Start with a common syntax vocabulary and explicit SQLite feature/profile data.
SQL standard reference is ISO/IEC 9075:2023, not a blanket conformance claim.
Separate syntax profile/version, runtime capability receipt and consumer policy.
Represent JSONB, FTS5, vector provider-specific functions/modules as explicit
nodes or checked signatures. Distinguish function names, identifiers, literals,
module grammar, and SQL binds. Reject unsupported features; no silent substitute.
Extensions should use bounded structured nodes and validated function/module
metadata, not public arbitrary serialization callbacks. Test DataFusion later
on an explicitly admitted common subset; do not make SQLite types core types.

SQL output: one statement, canonical grammar order, correct identifier quoting,
explicit literal-only positions, separate typed binds. Initial portable bind
domain: NULL, Int64, finite Double (special values policy to qualify), UTF-8 text,
bytes. Preserve exact values and bind order. Wider numeric/decimal/temporal
types require explicit profile/adapter design, no conversion to Double by default.
Byte-exact TEXT transport must be verified at the consumer boundary. A renderer
may not conflate an ordinal/literal with a bind. SQLite expression indexes and
JSON provenance are concrete examples where structural transformations matter.

## Safety and performance

Use Swift 6 language mode, strict concurrency, typed errors for emission;
strict memory safety SE-0458 as a core gate. No unsafe API, unchecked Sendable,
unsafe flags in shipping manifest, or global mutable renderer state. Debug/test
may use harness-only flags. Enforce checked byte/node/depth/bind budgets, including
large literal payloads and overflow-safe size arithmetic. Validate before
allocation where possible; distinguish host builder code (not a sandbox) from
bounded normalization and emission. Stress deep nesting including destruction,
not just rendering; consider flat indexed storage if recursive nodes fail.
Native engine keeps authorization and execution limits.

Sources: [R2 audit](DSL-AUDIT-R2.md), [R0 grammar inventory](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/GRAMMAR-MAPPING.md),
[R1 design](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/SWIFT-6.4-DSL-REVIEW.md).
