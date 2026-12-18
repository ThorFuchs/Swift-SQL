# F1 qualification receipt — 2026-12-16

**PASS for the implemented Linux F1 subset.** This is not a release, Apple/WASI
admission, full SQL-language implementation or Swift-SQLite adapter qualification.

| Check | Observed result |
| --- | --- |
| Compiler | Native Swift 6.4.2, x86_64 Linux |
| SwiftPM graph | 0 external dependencies; SQL target has no dependencies or unsafe flags |
| Debug tests | 37 Swift Testing tests PASS |
| Optimized tests | 37 Swift Testing tests PASS |
| Safety flags | Swift 6, complete concurrency, strict memory safety, StrictMemorySafety warnings as errors |
| Negative compiler witnesses | 4/4 rejected for intended grammar/member reasons; positive control PASS |
| Native emitted-SQL oracle | 20/20 PASS against SQLite 3.54.1, strict DQS and negative control |
| A/B/C comparison | Four branch/list shapes agree on concrete nodes, SQL bytes and ordered binds |
| Typecheck samples | 27/27 PASS against real SQL module and mixed AST nodes |

## Receipts

- [qualification.json](qualification.json) — commands' exit results, actual
  compiler/target, source hashes and explicit unadmitted scopes. Expected negative
  compiler exits are 1; the diagnostic checks establish their PASS result.
- [sqlite-oracle-3.54.1.json](sqlite-oracle-3.54.1.json) — per-fixture native results,
  exact source ID, DQS negative control and expression-index plan evidence.
- [builder-benchmark.json](builder-benchmark.json) — 27 raw typecheck samples,
  generated-input/helper/module/source fingerprints and limitations.
- [swift-toolchain.json](swift-toolchain.json) — official archive provenance,
  hash, verified release signature and actual compiler version.
- [sqlite-engine-provenance.json](sqlite-engine-provenance.json) — official
  amalgamation provenance, published SHA3 verification, compiler options and
  isolated library linkage. Shipping consumer compile-flag parity is not claimed.

The final qualification required an unchanged source tree throughout its run.
Its source hashes cover Package.swift, Sources, Tests and Tools. Documentation
and evidence files are deliberately outside that hash set to avoid self-reference.
Raw local logs are excluded from Git. Workspace prefixes in two provenance
receipts are replaced with `<workspace>`; numeric measurements and hashes remain
unchanged. The benchmark's compiler_driver identifies the resolved binary;
its typecheck invocations use the required `swiftc` entry point.

## Real-AST builder samples

Median typecheck subprocess wall time, seconds; three samples per cell:

| Projection children | A: list | B: parameter pack | C: partial block |
| ---: | ---: | ---: | ---: |
| 20 | 0.202 | 0.257 | 0.278 |
| 100 | 0.377 | 0.292 | 0.500 |
| 500 | 4.492 | 3.110 | 7.998 |

This supports continuing with B as the implemented candidate. It does not
establish a universal performance winner. A was faster at 20 children. These
are one-host typecheck timings, not emission throughput, allocator, incremental
build or IDE measurements. Peak RSS is null because GNU time was unavailable.

## Reproduce

With Swift 6.4.2 and a Python interpreter dynamically linked to the explicitly
selected local SQLite 3.54.1 library:

```bash
python3 -B Tools/qualify.py \
  --oracle-python /usr/bin/python3 \
  --sqlite-library-dir /path/to/sqlite-3.54.1/lib \
  --require-sqlite-version 3.54.1 \
  --output-dir .qualification/f1

python3 -B Tools/builder_benchmark.py \
  --output .qualification/builder-benchmark.json
```

The native engine was compiled separately from the verified official amalgamation
with the flags in its provenance receipt. The library product does not embed it.
Without an exact engine environment, the oracle can collect host semantic
evidence, but the engine-version gate must remain explicitly unmatched.
