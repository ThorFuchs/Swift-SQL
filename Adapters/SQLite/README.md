# SQLite adapter (opt-in trait)

Experimental. `SQLSQLiteAdapter` is a product of the root Swift-SQL package,
compiled only when a consumer enables the `SQLiteAdapter` package trait. With
the trait off the module is empty and SwiftPM does not resolve Swift-SQLite, so
the default graph of the SQL core stays empty. Swift-SQLite is required
`from: "1.7.0"` with its own default traits (none).

```swift
dependencies: [
    .package(url: "https://github.com/ThorFuchs/Swift-SQL.git", revision: "<commit>",
             traits: ["SQLiteAdapter"]),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "SQL", package: "Swift-SQL"),
        .product(name: "SQLSQLiteAdapter", package: "Swift-SQL"),
    ]),
]
```

SQLiteQuery converts RenderedSQL into SQL and exact SQLiteRawValue bindings.
It delegates to the caller's SQLiteTransaction.queryRaw. It neither owns a
connection nor changes transaction, resource, observation, model or error
semantics. Existing raw SQL usage remains unchanged. The value carries no
execution authority: a consumer decides which transaction (read or write) it
passes, so DML/DDL authority stays with the consumer.

Run from the root checkout with Swift 6.4.2:

    swift test --traits SQLiteAdapter --filter SQLSQLiteAdapterTests

Tests exercise the actual SQLiteSwift public API and native engine, including
NFC/NFD text, NUL, empty text and blob, integer extrema, raw SQL setup, row and
byte limits, and native strict-DQS schema failure. Native engine version and
source ID are printed; Linux requires 3.54.1 or later. On Apple
platforms SQLiteSwift links system SQLite; its engine must be qualified there
independently. No change to the Swift-SQLite shipping package is proposed.

On Apple platforms, system SQLite accepts double-quoted strings. A misspelled column
that is emitted without its table, such as `"titel"`, is then read as the text `titel`
instead of failing. Open the database with `rejectsDoubleQuotedStrings = true`
(Swift-SQLite 1.8 or later), or qualify columns with their table.

`Tools/qualify_platforms.py` runs these tests on Linux, macOS and an iOS simulator and
records the engine's version, source ID and compile options. `Tools/AdapterWitness` is the
external package that enables the trait for it.

History: until 2026-12 the adapter was a nested checkout-only package
(`Adapters/SQLite/Package.swift`, pinned to Swift-SQLite 57e5063). The F1b
receipts in `Evidence/F1b` record that historical form.
