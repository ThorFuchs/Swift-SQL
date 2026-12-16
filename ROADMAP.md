# Swift-SQL roadmap

Architecture baseline R2, 2026-12-16. No release commitment.

| Wave | Deliverable | Gate |
| --- | --- | --- |
| F0 | Source/design inventory, R0/R1/R2 | Design complete for start; exact pinned feature/signature ledger still open |
| F1a | Real engine-independent AST + bounded emitter | SELECT/FROM/WHERE/joins/group/having/order/limit and typed bindings; handwritten descriptors; Swift Testing and strict safety |
| F1b | A vs B vs C builder qualification | Actual AST equivalence, negative roles, runtime/compile/memory/code size and IDE diagnostics; 6.4.2 macOS/Linux, iOS floor/WASI witnesses |
| F2 | Rich expressions, CTE, windows, compound queries, subqueries, JSON/FTS | Pinned dialect profiles and independent native engine oracle |
| F3 | DML/RETURNING and DDL syntax | Explicit grammar roles, disposable effect tests; execution remains consumer-owned |
| F4 | Optional typed result packs, schema macros, authoring conveniences | No core macro dependency; test macro expansion, host/platform and graph; no ORM |
| F5 | SQLite and analytical dialect adapter qualification | Existing raw SQL and consumer safety preserved, DataFusion common subset only |
| Later | SQL-to-Swift importer / reverse projection | Optional authoring tool; not needed by forward emitter |

F1 can include a narrow SQLite oracle seam before F5; do not change the
shipping Swift-SQLite manifest or existing Predicate semantics on this basis.
All API names experimental. No publication/merge/release of implementation
until gates and dependency contracts are reviewed.
