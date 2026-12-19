# Dialects and execution

Choose an explicit syntax profile and retain execution ownership in the consumer.

`SQLiteProfile.baseline` identifies SQLite 3.54.1 for F1 syntax admission.
It does not inspect an engine or install extensions. F1 tracks the
NULLS FIRST/LAST syntax boundary at SQLite 3.30.0.

Experimental profiles extend the admitted syntax cumulatively from `.f2a`
through `.f2b`, `.f2c`, `.f2d`, `.f3a`, `.f3b` and `.f3c`. The default remains
`.baseline`; later forms require an explicit profile. A profile constructed
with `SQLiteProfile(version:)` does not enable these later subsets. Profile
admission does not establish JSON or FTS5 availability, native statement
legality or authorization.

```swift
import SQL

let query = Select { Literal(.integer(1)) }
    .orderBy { Literal(.integer(1)).asc(nulls: .last) }
let old = SQLiteProfile(version: SQLiteVersion(3, 29, 0))
do {
    _ = try query.emit(profile: old)
    fatalError("Expected the syntax profile to reject NULLS LAST")
} catch SQLError.unsupportedFeature(.nullsOrdering) {
    // Upgrade the explicitly selected profile only if the engine warrants it.
}
let result = try query.emit(profile: .baseline)
precondition(result.sql == "SELECT 1 ORDER BY 1 ASC NULLS LAST")
```

The consumer owns engine discovery, preparation, exact parameter binding,
connection configuration, transactions, authorization, cancellation, result
limits and decoding. A SELECT is not by itself a read-only authorization
policy. Raw SQL remains a separate consumer entry point when the DSL does not
yet cover the required syntax.

The experimental SQLite integration lives in a separate package under
`Adapters/SQLite`; the core does not link SQLite. Its sole role is conversion
of rendered bindings and delegation to the caller's transaction.
Other dialects must independently qualify their admitted syntax and value
transport. A shared AST does not imply SQLite/DataFusion interchangeability.
