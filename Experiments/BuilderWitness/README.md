# Native language feasibility witnesses

Host: Swift 6.2.1 release, x86_64 Linux. No Swift 6.4 toolchain available in
this audit environment. These are deliberately small language experiments,
not SQL AST, emitter or database tests. Source files are standalone executables.

Run in this directory:

```sh
swiftc -swift-version 6 -strict-concurrency=complete -strict-memory-safety -Werror StrictMemorySafety BuilderWitness.swift -o /tmp/sql-builder-witness
/tmp/sql-builder-witness
swiftc -swift-version 6 -strict-concurrency=complete -strict-memory-safety -Werror StrictMemorySafety TypedSurfaceWitness.swift -o /tmp/sql-typed-witness
/tmp/sql-typed-witness
# Both commands below must fail compilation:
swiftc -swift-version 6 -typecheck -D NEGATIVE BuilderWitness.swift
swiftc -swift-version 6 -typecheck -D NEGATIVE TypedSurfaceWitness.swift
# Linux micro-benchmark; GNU time required:
python3 benchmark.py
```

Actual positive runs: PASS (four fixtures across A/B/C), PASS (typed KeyPath
members, alias qualification, heterogeneous declared projection shape).
Actual negatives: exit 1 each. Pack role rejected because Ordering does
not conform to ProjectionContent; nonexistent member rejected with an
ambiguous type diagnostic (not yet satisfactory). All positive witnesses
compiled with strict memory safety as error. [Receipt](receipt.json) records
all 36 individual benchmark samples transcribed from the actual final run.
The benchmark is not an end-to-end compiler/engine benchmark.

The production representation must not use the toy strings, Optional
conformance or two-optional Choice storage as a substitute for audited AST
roles. Use a sealed branch enum and bounded nodes; measure actual code.
