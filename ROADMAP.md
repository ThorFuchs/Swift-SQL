# Swift-SQL roadmap

Architecture baseline R2 and executable F1 candidate, 2026-12-16. No release commitment.

## Codex execution handoff

The detailed implementation work queue, complete 132-family scoped register,
reproduction protocol, and checkpoint template are in [Handoff/README.md](Handoff/README.md).
Start with H0; the roadmap below remains the architectural wave overview.

## Current implementation

F1a, most of F2 and F3, and the SQLite adapter are implemented. The
[README](README.md#what-it-covers) names the covered forms and the
[family ledger](Handoff/FAMILY-LEDGER.json) the missing ones.

F1a: dependency-free SQL module, bounded concrete SELECT AST/emitter, typed descriptors, parameter-pack builder, native Swift Testing,
compile-negative corpus and independent SQLite oracle. See the
[implementation contract](Documentation/F1-IMPLEMENTATION.md) and `Evidence/F1/`
for exact qualification scope. Linux/WASI external consumer and Linux SQLite adapter witnesses are recorded
in [F1b evidence](Evidence/F1b/README.md), macOS and iOS runs in
[platform evidence](Evidence/Platforms/README.md). [Authoring costs](Documentation/AUTHORING-COSTS.md) cover heap requests, time and compile cost;
incremental builds and graphical IDEs remain open. The 132-family inventory is not an implementation claim.

| Wave | Deliverable | Gate |
| --- | --- | --- |
| F0 | Source/design inventory, R0/R1/R2 | Design complete for start; exact pinned feature/signature ledger still open |
| F1a | Real engine-independent AST + bounded emitter | SELECT/FROM/WHERE/joins/group/having/order/limit and typed bindings; handwritten descriptors; Swift Testing and strict safety |
| F1b | A vs B vs C builder qualification | Actual AST equivalence, negative roles, runtime/compile/memory/code size and IDE diagnostics; 6.4.2 macOS/Linux, iOS floor/WASI witnesses |
| F1d | Living language documentation | DocC + independent project specification; source coverage, warning-free build, executable examples, rule-link checks |
| F2 | Rich expressions, CTE, windows, compound queries, subqueries, JSON/FTS | Pinned dialect profiles and independent native engine oracle |
| F3 | DML/RETURNING and DDL syntax | Explicit grammar roles, disposable effect tests; execution remains consumer-owned |
| F4 | Optional typed result packs, schema macros, authoring conveniences | No core macro dependency; test macro expansion, host/platform and graph; no ORM |
| F5 | SQLite and analytical dialect adapter qualification | Existing raw SQL and consumer safety preserved; DuckDB queries with their own rules |
| Later | SQL-to-Swift importer / reverse projection | Optional authoring tool; not needed by forward emitter |

F1 includes a narrow separate SQLite adapter witness before F5; do not change the
shipping Swift-SQLite manifest or existing Predicate semantics on this basis.
All API names experimental. No publication/merge/release of implementation
until gates and dependency contracts are reviewed.
