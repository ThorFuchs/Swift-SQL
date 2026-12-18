# Qualification protocol — Codex execution

This protocol is the work to run, not a new PASS claim. The starting source
and historical receipts are pinned in [the briefing](README.md). Run each
lane against an identified clean source tree. Separate qualification
of the language layer, emission, consumer, actual engine semantics,
platform deployment and distribution. Report PASS / FAIL / HOLD / N/A with
reproducible evidence, never inferred PASS.

## A. H0 preflight and provenance

1. Fetch current remote (without overwriting local work), identify branch,
   HEAD/tree, dirty status and ancestry from the frozen F1b commit.
   If a shallow checkout lacks that commit, fetch sufficient ancestry.
2. Run the lightweight handoff validator. Obtain actual Swift executable,
   version, target, toolchain source/hash/signature, host OS/CPU,
   free storage and SDK inventory. Actual versions must be recorded even if
   a preflight fails. Use task-local or already provisioned installations;
   no unreviewed privilege escalation, disabling TLS verification,
   untrusted downloads, global environment changes or destructive cache
   removal. Preserve enough disk space for builds and raw logs.
3. Reuse trusted Swift 6.4.2 / WASI 6.4.2 tools if available; previous
   [Swift receipt](../Evidence/F1/swift-toolchain.json) and
   [Wasm SDK receipt](../Evidence/F1b/consumer-qualification.json)
   specify official archive URLs, sizes, SHA-256 and signature fingerprints.
   The earlier workstation paths were scratch paths, not dependencies of
   this repo. Recreate in the new environment with appropriate verified tools.
   On an incompatible compiler, document HOLD; do not lower Package.swift.
4. Pin an actual native SQLite 3.54.1 oracle (not just CLI version). Read
   [prior provenance](../Evidence/F1/sqlite-engine-provenance.json) for the
   official amalgamation archive URL and SHA3 checks, exact source ID, local
   compiler invocation, compile options and DQS-negative control. Rebuild
   verified source into a task-local lib directory if needed. Record the
   actual Python sqlite3 module linkage and `sqlite3.sqlite_version`,
   actual SQLite source ID, compile options and probes; check that
   `Connection.setconfig` supports mandatory DQS checks. A host SQLite
   with a different version can give separate exploratory evidence,
   never baseline admission. The independent oracle library and the actual
   Swift-SQLite consumer's engine are separate receipts.

Example preflight (run from checkout root in a shell; no modifications):

```bash
git status --short --branch
git rev-parse HEAD HEAD^{tree}
git merge-base --is-ancestor 7dc117815bebca2935e3be987ae00b82da47e415 HEAD
python3 -B Handoff/validate_handoff.py
swift --version
swiftc -print-target-info
swift sdk list
python3 --version
df -h .
```

The validator checks the frozen Git object, historical input hashes and
inventory seed structure. It is not a SQL test or proof of current source
qualification. At H0 initial untouched transfer only, use
`--require-current-source-match` to confirm source bytes still match F1b.
After real implementation, compare receipts to the new tested tree instead.

## B. Root core and native semantics

Existing reproducible Linux baseline run (choose actual verified local paths;
use a Python with the required SQLite configuration API):

```bash
# Example variables only; configure for the new host.
export ORACLE_PYTHON=/usr/bin/python3
export SQLITE_LIB=/path/to/verified/sqlite-3.54.1/lib
python3 -B Tools/qualify.py \
  --oracle-python "$ORACLE_PYTHON" \
  --sqlite-library-dir "$SQLITE_LIB" \
  --require-sqlite-version 3.54.1 \
  --output-dir .qualification/H0/core
```

On other platforms use an explicit actual native engine/Python and record
its own profile, version/SDK/source ID. The Linux library path option uses
LD_LIBRARY_PATH, not an assurance of linkage on Apple. Do not disable DQS
qualification or manipulate system SQLite.

The driver currently uses strict flags exactly as follows:

```bash
swift test -c debug \
  -Xswiftc -strict-concurrency=complete \
  -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety
swift test -c release \
  -Xswiftc -strict-concurrency=complete \
  -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety
```

The driver also records manifest/actual dependency graph (zero external deps),
positive and compile-negative witnesses, emitted oracle fixtures, native
expected rows and outcomes. Add cases to its real registered test corpus,
not just unexecuted files. Preserve debug and optimized tests; the four
existing role-negative files must still reject with the intended useful
constraint/member diagnostic. Use a compile-positive control to exclude a
broken environment or unrelated diagnostic. Native SQLite execution must use
the actual Swift-emitted statement and its real ordered binds; independently
author reference SQL and expected result/side-effect fixtures. Avoid deriving
reference SQL from emitter implementation or accepting equal wrong results.
For unordered native results define multiset vs order requirements explicitly;
ordered queries need deterministic tie behavior in fixture. Record semantic
failures, engine version, feature capability, and performance separately.

Per feature/subform:

| Witness | Required proof |
| --- | --- |
| API/AST | Real external Swift call site, normalized inspectable role/node, branch/list behavior |
| Deterministic output | Exact UTF-8 bytes, ordered parameter values, explicit grammar |
| Compile-negative | Illegal role or name rejected at intended boundary; positive control |
| Runtime-negative | Invalid structural, signature, profile, name/value or budget case fails typed diagnostic without partial output |
| Native oracle | Independent SQL, expected result/storage class/effect, native preparation/actual engine |
| Construction safety | At limit/one over; deeply nested and shared subtrees, total budgets across recursive forms, no unbounded failed retention |
| Native capability | Runtime positive/negative, actual compile options/signature/version; missing feature is HOLD or typed profile rejection |
| Documentation | Stable normative rule, public type/member doc, executed example and evidence link |

Stress wide lists, deep mixed statement/expression trees, repeated subtrees,
Unicode normalization differences, NUL, quote escaping, literal-only contexts,
NaN/infinities, int bounds, zero-length values, exact binding payload/resource
limits; test teardown separately from emission. Build cancellation/time/resource
limits in disposable consumer fixtures; trust no input as SQL fragments.
For DML/DDL compare BEFORE/AFTER database effects, constraints, transaction
success/rollback and native errors on disposable databases.

## C. Documentation gate

```bash
python3 -B Tools/build_documentation.py \
  --output-dir .qualification/H0/documentation
```

Actual compiler, Public Symbol Graph with synthesized members skipped, DocC
warnings-as-errors, render graph, rule IDs/links and external compilation +
runtime assertions for each example. H0 must generalize hardcoded F1-specific
example checks and negative corpus so later profiles/examples cannot be omitted.
Keep the existing F1 spec examples and assertions. Scope public symbol comment
coverage, parameter documentation, generated render record/abstract metrics,
and example execution separately. No fake example that prints PASS instead of
verifying results. Examples asserting SQL/bind identity are not native queries;
cover native examples through the independent oracle where appropriate.

## D. Consumer and dialect qualification

### Pure SQL external consumers (actual execution)

Run a separate SwiftPM consumer in strict mode with a clean scratch path.

```bash
ROOT="$PWD"
swift run --package-path Tools/ConsumerWitness \
  --scratch-path "$ROOT/.qualification/H0/linux-consumer" -c release \
  -Xswiftc -strict-concurrency=complete \
  -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety SQLConsumerWitness

# Official matching Wasm SDK installed in the selected toolchain's SDK path:
swift build --package-path Tools/ConsumerWitness \
  --scratch-path "$ROOT/.qualification/H0/wasm-consumer" \
  --swift-sdk swift-6.4.2-RELEASE_wasm -c release \
  -Xswiftc -strict-concurrency=complete \
  -Xswiftc -strict-memory-safety \
  -Xswiftc -Werror -Xswiftc StrictMemorySafety
BIN="$(swift build --package-path Tools/ConsumerWitness \
  --scratch-path "$ROOT/.qualification/H0/wasm-consumer" \
  --swift-sdk swift-6.4.2-RELEASE_wasm -c release --show-bin-path)"
wasmkit --version
wasmkit run "$BIN/SQLConsumerWitness.wasm"
```

If SDK is installed task-locally use the same explicit `--swift-sdks-path`
on both Swift build invocations. Record WASM hash/size, runtime version,
actual witness PASS and exit status; no native SQLite execution inferred.
Grow the external witness as API evolves; verify no internal @testable seams.

### SQLiteSwift external adapter

Separate nested checkout-only package, exact dependency revision as pinned.
See [adapter README](../Adapters/SQLite/README.md).

```bash
ROOT="$PWD"
swift test --package-path Adapters/SQLite \
  --scratch-path "$ROOT/.qualification/H0/adapter" -c debug
swift test --package-path Adapters/SQLite \
  --scratch-path "$ROOT/.qualification/H0/adapter" -c release
```

Record upstream resolved commit, native engine and options, row/byte budget
errors, exact TEXT/BLOB/storage classes, authorization/transaction and raw SQL
compatibility. Baseline tests already check byte roundtrips and native schema
error; broaden beyond them. If checkout access is restricted, use only a
verified exact-revision mirror and record its provenance; never disable TLS,
change production manifest to an unpinned dependency, or commit mirror paths,
credentials or lockfiles generated under a path mirror. Compare root and
optional product graphs; native consumer settings are distinct from strict
core flags. Explicitly decide productization before incorporating into shipping
Swift-SQLite. Read-only query wrapper is not authority.

### Apple (open gate, actual Apple environment required)

Run with Swift 6.4.2 and matching Xcode/SDK. Capture xcodebuild version,
SDKs, actual compiler/target triple, package deployment flags, macOS 15 /
iOS 18 build floors. Actual macOS external consumer and tests; actual
iOS simulator/device consumer where available. Compile at deployment floors
does not prove execution on those OS releases. Report separately actual
Apple system SQLite version/source/compile options/function and module probes;
do not infer Linux SQLite profile on Apple. If unavailable, report platform
HOLD and a Mac Studio/iOS follow-up command packet. Do not claim native app
execution from Linux cross compilation.

### Extension and other profiles

For each extension, record owner-approved provider, exact upstream version/
revision, archive/binary checksum, provenance/license, native library/engine
configuration and version, documented grammar/signatures and actual native
positive/negative capability probes. Separate syntax profile, runtime presence
and authorization. Isolated disposable test runner only; no enabling arbitrary
extension loading in shipping core. SQLite-AI vector and sqlite-vec are not
interchangeable. If unavailable use HOLD; don't mock results as native passes.
Version upgrades (including SQLite 3.55.0 candidate) are separate differential
qualification, not an implicit rebaseline. DataFusion needs distinct profile
and execution witnesses; no full shared-engine semantic equivalence assumed.

## E. Performance and modern Swift authoring

Baseline typecheck sampler:

```bash
python3 -B Tools/builder_benchmark.py \
  --output .qualification/H0/builder-benchmark.json
```

The existing 27 samples are limited typecheck subprocess observations, not
runtime throughput, allocations or IDE evidence. Extend into matched
A/B/C builders with actual DSL queries and identical assertions: 20/100/500
children, dynamic lists, branches, nested mixed expressions, reused queries,
failure limits. Record host, compiler, config, sample count, warm/cold state,
raw distributions/median, peak RSS/actual allocation method, code size,
optimized emission throughput, IDE diagnostics and availability separately.
If required measurement tool or platform unavailable say HOLD; do not report
estimated allocations or cross-platform speed comparison as measured. New Swift
features adopted only after comparable evidence; protect correctness and
resource ceilings. Macro expansions and optional graphs have separate gates.

## F. Checkpoint evidence and CI

Use .qualification/<wave>/<lane> for raw logs/artifacts and commit compact
receipts in Evidence/<wave>/ only (not external binaries, secrets, credential
paths, full build directories). Use [return template](RETURN-TEMPLATE.md),
hash source inputs including new signature/feature ledger, examples,
spec, tests and tool code; capture tree before/after to detect mutable runs.
For expected negatives include the intended diagnostic and positive control,
not just nonzero exit. Store actual emitted SQL/bind fixtures and independent
reference IDs without user data. Preserve historic receipts; never overwrite
a PASS to hide a later regression. A code/docs change after qualification
requires checking exact current input hashes and rerunning affected lanes.

CI tasks: pinned reproducible Linux, Apple, WASI and documentation checks;
version/provenance of workflow inputs/actions/toolchains verified, no
requires-privilege ad hoc global install or silently downgraded manifest,
dependency graph inspection and artifact retention. Run actual CI for recorded
head and platform where available. No status manufacture. Remote branch must
match reviewed local Git tree before progress checkpoint. Release-candidate
packet lists every unresolved feature/platform/provider gate, not “green” in
the abstract.
