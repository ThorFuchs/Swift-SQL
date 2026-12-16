# Swift-SQL

An engine-independent, native Swift language layer for explicit SQL.

**Status:** F1a R0 experimental implementation on this branch; host qualification PASS with explicit HOLDs. No shipping release. See [qualification](Qualification/README.md) and [receipt](Qualification/receipt.json).

Swift value types, result builders and immutable modifiers construct SQL syntax.
A deterministic emitter produces SQL text and ordered typed bindings for an
explicit dialect profile. SQL remains the semantic authority. No ORM, inferred
joins, database engine, execution, or SQL parser is required on the forward path.

- [Architecture baseline](Documentation/ARCHITECTURE.md)
- [Swift language and DSL audit R2](Documentation/DSL-AUDIT-R2.md)
- [Roadmap](ROADMAP.md)
- [Native builder witnesses](Experiments/BuilderWitness/README.md)
- [Prior SQLite grammar inventory](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/GRAMMAR-MAPPING.md)
- [Prior Swift 6.4 review](https://github.com/ThorFuchs/Swift-SQLite/blob/c25516d9309b808c970104890510c871a9a89904/Experiments/SQLSyntax/SWIFT-6.4-DSL-REVIEW.md)

Target: Swift 6.4, language mode 6; macOS 15, iOS 18, Linux; WASI qualification
planned. The core aims for zero external dependencies and no unsafe code.
The experiments below were compiled on Swift 6.2.1 Linux x86_64, not Swift 6.4.
