# Swift-SQL — Codex implementation handoff H0
16 December 2026 · Engineering execution contract · Owner: Thorsten Fuchs

## 1. Mission

Take the verified F1 candidate from a bounded SELECT language to a coherent,
production-quality Swift SQL authoring package. Implement the outstanding
**in-scope** language families systematically, validate the actual Swift surface
against native engines, keep the living language specification and DocC current,
and prepare a reviewable release candidate. This is a build/test/document
assignment, not another design-only study or a mandate to release.

SQL is the language. Swift syntax is a native authoring notation for it, with
typed grammar roles, a concrete syntax value and deterministic forward emission.
The existing raw SQL path remains equally legitimate. The semantic contract is
native documented SQL, not the convenience semantics of a Swift query framework.
Do not add an ORM or an execution subsystem to the core.

Read [the architecture](../Documentation/ARCHITECTURE.md),
[the F1 implementation contract](../Documentation/F1-IMPLEMENTATION.md),
[the modern Swift audit](../Documentation/DSL-AUDIT-R2.md),
[the roadmap](../ROADMAP.md), [AGENTS.md](../AGENTS.md) and
[the F1 normative project draft](../Specification/Swift-SQL-F1.html) before
changing a public type.

## 2. Custody and exact starting state

| Item | Value |
| --- | --- |
| Repository | https://github.com/ThorFuchs/Swift-SQL |
| Feature branch to continue | work/f1-sql-core |
| Frozen tested starting commit | 7dc117815bebca2935e3be987ae00b82da47e415 |
| Frozen tested tree | beda48339bfa710da3a945958306c755c2aa8df8 |
| F1a commit | e4a99cb6a8f4c1d70ab5df21f0701a021c246404 |
| Main base at transfer | e24e7aa40ff136ac85cbdf676e96c9d97f384cbf |
| Existing draft PR | https://github.com/ThorFuchs/Swift-SQL/pull/1 |
| Existing platform/consumer issue | https://github.com/ThorFuchs/Swift-SQL/issues/2 |
| Swift release qualification pin | 6.4.2 (language mode Swift 6, tools 6.4) |
| Platform declarations | macOS 15, iOS 18; Linux and pure-core WASI qualification |
| First SQLite syntax/oracle profile | 3.54.1 |
| Swift-SQLite adapter dependency | 57e5063bb584c343d70843277741f6977acc59c3 |
| Upstream design inventory | Swift-SQLite c25516d9309b808c970104890510c871a9a89904 |

The handoff is a documentation-only descendant of that tested commit. Obtain
the current remote head, verify ancestry, inspect any changes made after the
handoff, and never reset a newer contributor's work to the historical hash.
Continue on the existing draft branch or a new reviewed descendant branch if
work must be isolated. Push fast-forward only after local verification; preserve
the draft PR and record each completed wave. Do not merge main, tag, publish,
change private visibility, or change shipping consumer repos without explicit
owner authorization. No need to wait for the owner at every local implementation
step when it stays inside this brief.

### Evidence actually on record

| Gate | Scope and observed result |
| --- | --- |
| F1 core | 37/37 debug + 37/37 optimized Swift Testing tests, strict safety flags |
| Role negatives | 4/4 intended diagnostics, positive control |
| Native oracle | 20/20 independently specified reference cases, SQLite 3.54.1, strict DQS |
| Linux consumer | Separate SwiftPM package, optimized actual execution, strict flags |
| WASI consumer | Official 6.4.2 SDK, WasmKit 0.3.1, optimized actual execution |
| SQLiteSwift adapter | 3/3 debug + 3/3 optimized, exact native engine 3.54.1 and upstream revision |
| DocC | 322/322 extracted public symbol-graph entries with source comments (synthesized members skipped); 347 render records; warnings-as-errors |
| Documentation examples | 11 DocC + one spec example compiled and executed as an external package |
| Specification | 21 stable normative rule IDs and rule-to-evidence links |

Read [F1b receipts](../Evidence/F1b/README.md) and the immutable
[F1a receipts](../Evidence/F1/README.md). The root driver and consumer adapter
receipts have different scopes. Native WASI database execution, Apple SDK
execution/floors, full SQL grammar, provider availability, throughput,
allocations/code size/IDE performance, full release admission are NOT proven.
The upstream adapter runs used upstream manifest settings, not the core's
strict compiler flags. Source symbol-comment coverage is not page/parameter
documentation coverage. Preserve historical receipts.

## 3. Non-negotiable architecture

- Core product **SQL** is a single engine-independent, deterministic,
  synchronous value-syntax/emission library. No Foundation, SwiftUI, SwiftSyntax,
  macro dependency, engine, C/Rust FFI, network, filesystem, actor/connection,
  runtime optimizer or ORM. Zero external package dependencies, including the
  actual default resolved graph. No unsafe API, unchecked Sendable or shipping
  unsafe manifest flags; Swift 6 strict concurrency/memory safety and typed errors.
- Authoring DSL, normalized AST, dialect syntax/profile, rendered SQL + ordered
  values, native consumer are distinct layers. Preserve copyable Sendable
  concrete values. Generic pack builders normalize at clause boundaries;
  do not retain a generic tree across the complete statement.
- Separate host control flow from SQL control flow: Swift if/for chooses syntax;
  SQL CASE/AND/OR/subquery semantics remain explicit. No implicit operators,
  filters, joins, schema creation, optional-to-NULL rewrite, type affinity,
  argument deduplication, grouping normalization, or algebraic simplification.
- Explicit grammar roles: identifier, expression, projection, ORDER BY ordinal,
  literal, bound value, relation, statement, constraint, assignment, column type,
  module argument, aggregate/filter/window spec. Use typed roles where Swift can
  enforce them; reject invalid structure on emission. Actual native schema,
  result affinity/nullability, function availability and legal aggregate contexts
  are native checks; never assert more than the static surface proves.
- Exactly one statement, deterministic grammar order and UTF-8 output; SQL text
  separate from ordered binding values. Preserve text/name UTF-8 identity and
  numeric/byte storage classes. Role-specific quoting and validated token
  vocabularies; no raw SQL fragment escape or arbitrary serializer callback
  added to the normalized tree. Wider numerics/time/decimal/provider types need
  a specified exact policy, never silent coercion to Double or text.
- Bound retention **and teardown** before retaining recursive children; count
  logical occurrences, check overflow before allocation, retain first diagnostic,
  fail without partial rendered output, no user data in errors. Extend the
  construction limits across mutually recursive query/subquery/expression,
  window, schema and statement graphs instead of resetting at each subtree.
  Environment Swift builder/custom conformance code is not sandboxed.
- Syntax profile/admission, runtime capability detection and execution
  authorization are three distinct contracts. A version number is not evidence
  of compile-time optional features, extension loading, connection policy or
  read-only execution. Do not infer SELECT grants authority. Consumer-owned
  transaction/connection/limits/rollback/observation/model APIs are unchanged.
- Prefer modern Swift 6.4 tools (result builders, packs, conditional conformance,
  typed throws, key paths, Sendable). Macro-generated schema authoring and
  typed result packs are isolated opt-in satellites only after evidence; no
  dependency in SQL. New ownership/containers/borrow features need measured
  benefit plus target checks. No speculative underscore or experimental
  language features in shipping code.
- Forward direction only. SQL-to-Swift importer, lossless token spelling and
  round-trip reverse compilation are a distinct later initiative. Canonical
  forward emission is deterministic, not a bijection from arbitrary Swift/SQL
  source. Canonical spelling normalization may be admitted explicitly; do
  not claim arbitrary SQL string equivalence.

## 4. Work queue and coverage ledger

Use [FAMILY-LEDGER.json](FAMILY-LEDGER.json) as the complete **132-family
historical inventory seed**, not an implementation assertion. Its IDs/forms
and original stages were extracted from the upstream pinned
[grammar mapping](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/GRAMMAR-MAPPING.md).
The later [R1 design](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/SWIFT-6.4-DSL-REVIEW.md)
is design evidence, not implementation. The new planned wave mapping is a
handoff proposal; do not treat original stages as a promised cutoff.

For every family, reconcile against the current tree and official pinned
SQLite grammar/function/module documentation; split broad rows into concrete
subforms with version/feature/arity/role constraints, tested call sites,
expected SQL/binds, independent native expected results, negative profile
cases, and explicit dispositions. Populate admittedSubforms, remainingSubforms,
and profileEvidence. A family with any unqualified subform is PARTIAL/HOLD
or explicitly limited by its profile, not silently counted as complete.
OWNER/EXCLUDED/DEFERRED require reason and owner boundary; ledger entries
remain, even if a capability is consciously out of scope. Use exact source URLs
and either versioned upstream source or archived hash; record access date.
Future families can be added explicitly without overwriting the original 132
IDs. Add a machine-readable exact signature/feature ledger (SQLite built-in
functions, grammar forms, modules, extensions) and validate it in qualification.

### H0 — admission, F0 reconciliation, core hardening (first action)

1. Verify the frozen tested tree and source SHA-256 receipts; validate seed
   with [validate_handoff.py](validate_handoff.py). Run fresh baseline
   qualification on the actual available host(s) before changing core source.
   See [QUALIFICATION.md](QUALIFICATION.md). Report PASS/HOLD, actual versions
   and tool limitations; do not downgrade the manifest or silently substitute.
2. Reconcile all 132 rows and tag F1 implemented subforms precisely. Important
   examples: F1 emits ?N per **occurrence** (not anonymous spelling, sparse or
   shared slot identity); E06 requires explicit future decision. E14 COLLATE,
   Q09 CROSS JOIN (no constraint) and Q10 USING (partial) already exist despite
   earlier roadmap stages. E18 LIKE/ESCAPE and E23 CAST are absent even though
   the historic inventory listed them around F1. Never guess from a stage label.
3. Audit F1 grammar, literal formatting/Unicode, limits, private constructor
   invariants, error precedence, independent oracle and coverage. Pin a modern
   source corpus; extend the native oracle rather than only adding golden
   string snapshots. Red-team invalid names, data in diagnostic text,
   multiplicative DAG sharing, deeply nested invalid values and cleanup.
4. Generalize the qualification harness without weakening existing checks:
   current Tools/qualify.py has a hardcoded four-file compile-negative list;
   make a controlled manifest of expected diagnostics/positive controls and
   require all registered files. Tools/build_documentation.py currently assumes
   F1-prefixed rule identifiers, has one hardcoded specification-example
   assertion and an external consumer package identity based on checkout name;
   support identified independent examples and new profile rules, no silently
   skipped examples, arbitrary checkout folder identity, warning-as-error
   DocC and deterministic stable rule/source/test links.
5. Produce H0 receipt and prioritized plan. H0 closes only when exact F1
   baseline evidence is reproduced where runnable, all ledger rows are
   reviewed for scope, and every remaining HOLD has a reason and action.
   An unavailable Apple SDK need not block Linux implementation, but it does
   block any claim of Apple or complete release qualification.

### F2A — expressive scalar grammar and signature registry

Implement atomic keyword literals (TRUE/FALSE/current-time forms, native
shadowing rules), explicit CAST type grammar, missing bitwise operators,
IS DISTINCT FROM variants, LIKE/ESCAPE/GLOB/MATCH/REGEXP admission,
JSON operators, searched/simple CASE, row values (context roles), richer
function call syntax. E06: keep the current deterministic occurrence bindings;
if named/reused/sparse parameters are in scope, specify distinct slot identity,
layout and native adapter contracts; do not silently change F1 Bind behavior.

Create profile-driven checked function signatures, including scalar vs
aggregate vs window/table-valued shape, arity/variadic rules, DISTINCT/star
admission and feature availability. Distinguish built-ins, validated
user-defined function names and registered metadata from arbitrary SQL text.
Cover text/bytes, numeric/NULL/control, utilities and date/time families
only with checked native references. Empty and invalid lists, CASE
first matching behavior, NULL semantics, CAST type declarations and
collation/affinity effects need oracle cases. Source-sensitive expressions
and expression indexes must not be rewritten. Include direct constructors,
fluent conveniences and role-safe DSL examples.

### F2B — queries, relations and recursive composition

Introduce the common structured query/relation layer that supports FROM
subquery/VALUES/table-valued function, qualified named sources, lists,
explicit JOIN variants and their precise ON/USING/NATURAL constraints,
INDEXED BY, scalar/correlated subqueries, EXISTS, IN subquery/table/function,
VALUES rows, compound SELECTs, WITH/RECURSIVE and explicit materialization
hints. EXPLAIN is a wrapper if admitted; execution and policy stay outside.
Retain existing simple Select authoring and canonical emission unless a
recorded migration note justifies a breaking experimental API change.

Design normalized recursive ownership first: query and expression trees must
share total statement node and depth accounting, parameter traversal in
canonical clause order, and rejection before retaining unbounded trees.
No accidental nested terminators, no dangling aliases or clause scoping
rewrites. Native tests must cover correlated aliasing, join null-extension,
set duplicate semantics, precedence/compound ORDER/LIMIT placement,
recursive CTE column shape and termination under controlled native budgets.
Do not invent SQLite's supported parenthesization from general SQL.

### F2C — analytic expressions / human-scale analytics

Aggregate FILTER/ORDER BY, named and inline OVER, named WINDOW clauses,
PARTITION BY, window ORDER, ROWS/RANGE/GROUPS, single/between frame bounds,
EXCLUDE rules and window signatures. Encode frame boundaries and roles with
types; native signature and placement checks remain native. Test peer
groups, ties, NULL ordering, deterministic tie-breaking in fixtures, frame
boundaries, filter vs WHERE semantics, window legality and profile rejection.

### F2D — JSON/JSONB and FTS5 read/query profile

Qualify JSON scalar/constructor/access/mutation-as-expression/aggregate/
table-valued function families and explicit JSON paths with the actual SQLite
engine. Preserve distinction between TEXT, JSON text produced by a function and
JSONB BLOB; no opaque BLOB reclassification or hidden json() wrap. Native
fixtures must test value-vs-JSON argument semantics, escaped path data,
missing vs JSON null, result bytes/storage classes, invalid inputs, nesting,
json_each/tree and version-gated variants. Swift-JSON integration is a later
consumer-level bridge, not a core dependency.

Qualify FTS5 MATCH / table query / bm25 and other checked functions against
engine compile options and actual trusted fixtures. A bound FTS query string
is data in SQL syntax but has its own search-language semantics; do not claim
literal-safe full-text search or a complete FTS mini-language. Use disposable
native fixtures for FTS tables until F3C qualifies their DDL. Operational
rebuild/merge/config commands remain consumer-owned. JSONB and FTS5 capability
receipts must differentiate engine availability, documented support and the
admitted authoring profile.

### F3A — DML

Add explicit INSERT/VALUES/multi-row/SELECT/DEFAULT, conflict actions,
UPSERT with indexed conflict target & predicates, DO NOTHING / DO UPDATE
with assignments and excluded relation, UPDATE/UPDATE FROM, tuple assignment,
DELETE, RETURNING, WITH prefix and build-option-gated ORDER/LIMIT forms.
Different statement types and result clauses, not a raw suffix to Select.
Specify duplicate columns, row width, assignment role and empty lists,
enforce limits across rows and subqueries, preserve conflict precedence and
native affinity. Native effect tests use ephemeral databases and explicit
before/after state + independent reference SQL; test rollback/error paths.
RETURNING rows and write results need a separate consumer policy decision;
the SELECT-only adapter must not silently gain DML authority.

### F3B — DDL and schema syntax

Implement the admitted D01–D12, D16–D17 forms: tables, columns & type names,
PK/unique/not-null/check/default/collation/references and actions, table
constraints, generated columns, STRICT/WITHOUT ROWID, indexes (expression/
partial), views, CTAS, supported ALTER/DROP. Use dedicated declared type-name,
literal-only and schema-expression roles. No bind parameter in positions SQLite
forbids parameters; reject instead of literalizing untrusted runtime data.
Schema definitions do not run on authoring or field descriptor construction.
Validate actual schema via native PRAGMAs/metadata or documented schema
inspection, fixture behavior, constraints, index plan, rename/drop, ordering,
foreign-key enforcement and rollbacks. Trigger grammar E30/D13/D14 is
explicitly later; record partial family scope for any DROP TRIGGER support.

### F3C — extension DDL; G-EXT — gated features and providers

F3C: typed virtual-table/module argument grammar and FTS5 DDL/options with
known module signatures, native engine and negative feature checks. Do not
admit arbitrary module grammar or inject unchecked token strings. Extension
loading and lifecycle/maintenance are consumer-owned, not core syntax.
G-EXT: qualify optional math/percentile, registered functions, RTree and known
optional table modules only where their actual versions/builds are pinned.

Vector search: consult the owner-approved SQLite-AI SQLite-Vector direction
from the storage architecture; verify exact provider repository, version/commit,
binary/source hashes, license, platform/build options and documented
signatures before admission. Treat vector_init/quantize/preload as operational
until ownership is explicitly resolved; scan/TVF grammar as structured
profile-specific syntax. Distinguish sqlite-vec as a **different** provider,
never silently substitute its MATCH/k, vec0 DDL or distance functions for
SQLite-Vector, or imply either supports the other's semantics. Deliberately
select which provider is required for first release; unavailable native SDKs
or no trustworthy build = HOLD, not a stub or a fake test. Hybrid search
(CTE/FTS/vector/window/fusion) follows independent component qualification.
Use small exact deterministic vectors/known rankings, dimensions, data types,
ties and errors; performance is separate from semantic admission. Large-scale
ANN, Turso, Tantivy and the full distributed asset store are separate future
work. No new Rust/C++ engine is part of Swift-SQL implementation.

### F4 — Swift-facing enhancements and performance

Complete A (list), B (pack/conditional roles) and C (partial block) comparison
with real ASTs, static/mixed/branch/dynamic shapes at controlled sizes, identical
SQL and bindings, wall time, peak RSS/allocations, emission throughput,
optimized code size, incremental build and IDE/diagnostic usefulness. Measure
repeatable baselines and changes; avoid prematurely switching builder or
rewriting tree storage from one local subprocess timing. Check macOS/Linux,
WASI, Apple deployment availability; report actual host/runtime/protocol.
Consider borrowed access/UniqueArray/RigidArray or other modern Swift 6.4
features only internally when data justifies them. Protect Swift API
ergonomics, not just throughput, with compiler role witnesses.

Optional typed projection pack/result-shape and schema macros: keep handwritten
descriptors and runtime-shaped queries independent. A macro prototype must
generate the equivalent descriptors without inferring engine/schema truth,
prove expansion and negative diagnostics, avoid implicit persistence and
permit explicit overrides/name collision handling. Separate manifest/package
for SwiftSyntax/host plugin; inspect enabled/disabled dependency graphs,
supported hosts and target deployment. No macro or result pack requirement in
core; native result affinity/nullability must be proved at decode boundary.
If no clear value or platform path, document HOLD/DEFER rather than add brittle
experimental API. Swift language advancement is a means, not a checklist.

### F5 — consumer productization, platforms and release candidate preparation

Keep the existing checkout-only adapter as a thin integration seam; decide
shipping package identity, version/dependency strategy, external checkout path
and optional products/traits based on verified SwiftPM capabilities. Do not
add new dependency to shipping Swift-SQLite without owner review. Preserve raw
SQL, exact Unicode/NUL/BLOB/NULL/real/integer transport, native errors and limits,
caller-owned prepare/commit/rollback, authorizer, transactions, observation and
model layers. Qualify auth/transaction boundaries and DML/DDL delegation under
disposable fixtures. Recheck actual pinned upstream revision and future upgrade
compatibility explicitly; never edit a consumer repo as an incidental step.
A DataFusion profile/Swift-Columnar adapter feasibility study may cover an
explicit common subset with its pinned engine and native oracle, not blanket
SQL portability, SQLite-compatible native types, DataFusion implementation or
Parquet/Arrow storage work in this repo. No additional engine deps in SQL.

Resolve #2: actual macOS Swift 6.4.2/Xcode SDK/toolchain, macOS 15/iOS 18
deployment builds and external consumer, iOS simulator/device run when
possible; distinguish SDK compile, simulator/device execution and system SQLite
version, features, options and authorization. Linux and WASI keep independent
runtime witnesses against current source. Native SQLite on WASI remains outside
core gate. Add automated requalification workflows only with reproducible,
pinned toolchain and exact SDK/image receipts; no fabricated green CI, no
unreviewed secret/permanent machine changes. Confirm default graph empty,
safe source checks and release artifact reproducibility, semver/API review,
public specification status/license/third-party notices, integration/upgrade
guidance and complete evidence. Propose release candidate and remaining
decisions to owner; do not set release tags, publish, convert PR or merge.

## 5. Continuous documentation and quality

Each wave is one coherent package of spec change, AST/API, renderer, tests,
profile/signatures, native oracle, negative controls, resource/adversarial tests,
DocC and ledger. Do not postpone documentation or weaken checked examples.
Maintain the [DocC catalog](../Sources/SQL/SQL.docc/SQL.md), [specification
directory](../Specification/README.md), stable rule IDs with editable normative
text and explicit scope, grammar mapping and rule-to-test mappings. Keep F1
normative meaning and historical evidence, use new profile/draft version or
explicit erratum for changes. Preserve examples and link validity: current
DocC spec link uses the feature branch; choose durable versioned links before
branch deletion/merge. Update generated DocC artifacts via tool only; no
checked-in build archives or generated full logs. Provide practical tutorial
and actual compiled external code for each substantial new grammar form.
The project Editor's Draft is W3C-style, not a W3C/ISO standard.

See [QUALIFICATION.md](QUALIFICATION.md) for reproduction and matrix, and
[RETURN-TEMPLATE.md](RETURN-TEMPLATE.md) for required closeout. Report actual
test IDs, distinct family and subform coverage, exact pin/location, passed and
held gates, warning diagnostics, discrepancies, owner decisions and next
work. Do not use blanket “all tests pass” as completeness proof.

## 6. What success means

A coherent forward SQL DSL with reviewed, explicit admission for every
in-scope grammar family; robust actual code, reproducible tests at native
engine boundaries, honest platform and feature matrix, complete living
documentation, reviewable API and deterministic emission contracts,
an optional consumer boundary with no core dependency regression, and a
concrete recommendation for release readiness. The broad inventory is a
scope contract, **not a promise to implement excluded/consumer-owned or
deferred domains**. A profile-supported subform that is not actually
implemented counts as missing. A provider whose trustworthy engine is
unavailable is explicitly HOLD. Report those decisions rather than declaring
100% SQL coverage or substituting unsupported capabilities.

Start H0, then advance waves in dependency order. Independent platform checks
may proceed against a pinned candidate, but preserve tested-tree custody and
requalify the integrated head. Use a short checkpoint at each wave; continue
safe in-scope work without waiting for extra approval. Stop and seek the owner
only for an actual scope/architecture/security/permission conflict, a breaking
published contract, an untrusted dependency, destructive external action,
or release/merge/publication.
