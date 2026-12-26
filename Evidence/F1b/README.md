# F1b — executable documentation and consumer qualification
**16 December 2026 — PASS for the following scoped Linux and WASI gates.**
Base F1a commit: e4a99cb6a8f4c1d70ab5df21f0701a021c246404.
The F1a receipts in Evidence/F1 are historical and remain unchanged.

| Area | Observed result |
| --- | --- |
| Root strict Swift 6.4.2 regression | 37/37 debug and 37/37 optimized; zero external dependencies |
| Compile-negative role witnesses | 4/4 expected diagnostic rejections and positive control |
| Independent native SQLite 3.54.1 oracle | 20/20 |
| External Linux SwiftPM consumer | Optimized, strict concurrency/memory safety, execution PASS |
| External WASI SwiftPM consumer | Official 6.4.2 Wasm SDK, WasmKit 0.3.1, optimized build and execution PASS |
| Separate SQLiteSwift adapter | 3/3 debug and 3/3 optimized, exact revision and engine 3.54.1 |
| API source coverage | 322/322 public symbol-graph entries have doc comments with synthesized members skipped |
| DocC | 347 render data records, conversion with warnings-as-errors PASS |
| Executable documentation | 11 DocC examples and 1 specification example, all assertions PASS |
| Specification | 21 stable normative rule IDs; local links, unique IDs and rule-to-evidence links PASS |

## Receipts

- [core-qualification.json](core-qualification.json) — full regression, sources,
  compiler, target, limits and negative diagnostics.
- [sqlite-oracle.json](sqlite-oracle.json) — independent engine comparisons.
- [documentation.json](documentation.json) — artifacts, source hashes and
  DocC coverage. The complete generated coverage includes 347 entries, 314
  marked as having abstracts; the remaining entries are generated protocol
  implementation groupings, synthesized raw-value constructors, and nine
  guide articles (all have introductory text in their render JSON).
  This is why the 322/322 explicit source-comment measure is distinct from
  DocC's full coverage report. Parameter-level prose coverage is not claimed.
- [consumer-qualification.json](consumer-qualification.json) — external
  optimized witnesses, SDK and adapter provenance, source fingerprints and
  native SQLite identity.

The core qualification's notAdmitted list is scoped to the core driver itself;
the separate consumer and documentation receipts provide additional evidence.
The Linux adapter uses a task-local Git mirror of the exact signed upstream
commit, reconstructed and verified against GitHub's commit and tree IDs.
The remote URL and exact revision in its manifest were not modified. No
credential or local mirror configuration is committed. The SDK signature was
cryptographically verified with the official Swift release key; the local GPG
trust model did not independently certify the key.

Documentation compilation and native queries are separate gates. Examples
assert emitted SQL and binding identity, not native execution of each tutorial
statement. The ordinary native Linux SwiftPM consumer emitted two safeExec
signal-reset warnings from the toolchain; exit and witness assertions passed.
No full Apple or native SQLite-on-WASI validation is implied.

- [authoring-costs-linux.json](authoring-costs-linux.json) and
  [authoring-costs-macos.json](authoring-costs-macos.json) (added 26 December 2026): heap
  requests, time and compile cost, explained in [Authoring costs](../../Documentation/AUTHORING-COSTS.md).
  Their source hashes are those of commit `bcab432`. The macOS receipt comes from a
  [hosted run](https://github.com/ThorFuchs/Swift-SQL/actions/runs/51912631509/job/160501211170); its
  `held` values were removed, because the allocator's statistics there leave out most small blocks.

## Reproduce

See the [documentation driver](../../Tools/build_documentation.py),
[external package witness](../../Tools/ConsumerWitness/README.md) and
[SQLite adapter README](../../Adapters/SQLite/README.md).
Keep Swift pinned at 6.4.2 for this receipt; the original Swift and oracle
provenance is in Evidence/F1. The adapter manifest pins its upstream revision.
Source hashes are of the final candidate, not the pre-documentation F1a tree.

## Open gates

- Actual macOS and iOS SDK/deployment/consumer runs; native SQLite system
  version and engine capability discovery there.
- Full A/B/C runtime throughput, allocations, code size and IDE measurements.
- F2 rich grammar and extension capability ledger; backward importer remains
  deferred. No release, no merge, no claim of complete SQL or official standard.
