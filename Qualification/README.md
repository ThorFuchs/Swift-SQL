# F1a R0 — native foundation witness

Scope: first SELECT slice, not a released package or F1/F2 admission.
Swift 6.2.1 Linux x86_64 was available locally; target Swift 6.4.2 remains HOLD.
The transitional tools-version 6.2 manifest is intentional for the witness;
raise it after qualification with the agreed toolchain. Core is standard-library
only; Foundation is used by the standalone JSON witness, not the library.

## Reproduction

```sh
swift --version
swift package show-dependencies --format json
swift test
swift test -c release
swift build --target SQL -Xswiftc -strict-concurrency=complete -Xswiftc -strict-memory-safety -Xswiftc -Werror -Xswiftc StrictMemorySafety
bash Qualification/negative_roles.sh
python3 Qualification/sqlite_oracle.py
```

The full `swift test` with strict-memory-safety warnings promoted to errors
failed in the SwiftPM-generated test runner (unsafe `open` C call). The strict
core build separately passed. Do not waive strict safety on our own source.

## Scope and known limitations

- SELECT with one source table, explicit INNER/LEFT/CROSS joins (ON/USING or
  CROSS without constraint), DISTINCT, WHERE, GROUP BY, HAVING, ORDER BY,
  LIMIT/OFFSET. Concrete expression nodes for binds/literals, columns, comparison,
  arithmetic, Boolean operations, BETWEEN, IN, and a small fixed function set.
  No arbitrary SQL fragments, parser, database connection, or execution policy.
- `SQLContentBuilder` uses parameter packs, conditional role conformances and
  explicit optional/choice/loop wrappers. The canonical SELECT is non-generic.
  The A/C builders remain experiments; real-AST comparative benchmarks are open.
- Typed schema field access asserts declared codec expectations, not SQL types.
  No static scope resolution, typed result decoding or outer-join optionalization.
- Identifier and value identity are byte-exact; finite REAL bindings preserve
  IEEE bit pattern. Literal decimal spelling uses Swift's Double formatting;
  broader native floating-point literal qualification is still open. TEXT NUL
  allowed as bind, rejected as SQL literal. Raw invalid UTF-8 is not represented.
- Emitter bounds SQL bytes, visited syntax nodes, recursion depth, number and
  total bytes of bindings. Bounds do not sandbox arbitrary host builder code,
  AST construction, hashing or destruction. Deep recursive teardown stress,
  normalization allocation limits and stronger diagnostic quality remain open.
- DialectProfile is only a first SQLite syntax-version selector; NULLS FIRST/LAST
  is gated. Full version/signature/compile-option ledger and runtime capability
  admission remain separate. Native engine checks schema and semantic validity;
  strict DQS configuration remains a consumer responsibility. No claim every
  constructible AST is valid native SQL. All public names remain experimental.
- Oracle executes actual Swift-emitted SQL with independently written SQL and
  expected rows, checking storage classes, UTF-8 payloads and floating-point
  bits. It uses host Python SQLite 3.46.1 with DQS disabled, not Swift-SQLite's
  pinned engine. Pinned 3.54.1/3.55.0, Apple/iOS, WASI, FTS/JSON/vector, 6.4
  ownership APIs, real compiler benchmarks and adapter integration are HOLD.

See receipt.json for the actual host results. No merge or release authorization.
