# SQLite adapter (opt-in trait)

Experimental. `SQLSQLiteAdapter` is a product of the root Swift-SQL package,
compiled only when a consumer enables the `SQLiteAdapter` package trait. With
the trait off the module is empty and SwiftPM does not resolve Swift-SQLite, so
the default graph of the SQL core stays empty. Swift-SQLite is required
`from: "1.7.0"` with its own default traits (none).

```swift
dependencies: [
    .package(url: "https://github.com/ThorFuchs/Swift-SQL.git", from: "0.1.0",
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

## Reading rows into Swift types

`SQLSQLiteResults` is a second product behind the same trait. It uses the codecs of
`SQLiteSwiftModels`, so it stays separate from `SQLSQLiteAdapter`. You declare the
result columns once, put them into the statement and read the rows with them:

```swift
let columns = SQLiteResultColumns(
    .column(articles.id, as: .integer),
    .column(articles.title, as: .text),
    .optional(authors.column(\.name), as: .text)   // NULL without a matching author
)
let query = SQLiteQuery(try Select { columns }.from(articles)
    .join(Join(.left, authors.reference, constraint: .on(articles.authorID.eq(authors.id))))
    .emit())

let rows = try columns.rows(of: query, in: transaction)       // [(Int64, String, String?)]
let list = try columns.rows(of: query, in: transaction, as: Article.init)
```

- The compiler checks that a codec produces the type the column declares.
- SQLite decides what a row really holds. Reading refuses NULL without `optional`,
  another storage class, invalid UTF-8 and a different number of columns. A value
  that doesn't fit throws an error that names its column.
- Expressions such as aggregates have no Swift type. `.expression(_:named:as:)` states
  the expected one, and SQLite's value is checked when it is read.
- Swift can't see that a column becomes nullable through a LEFT JOIN. Use `.optional`
  there; otherwise the first NULL throws.
- For RETURNING, pass `columns.selections` to `returning(_:)` and read each row with
  `columns.decode(_:)`.
- Queries whose columns are only known at run time keep using `SQLiteQuery.query`.

There is no macro. One would need swift-syntax, and it could only repeat the declared
column types, because it can't see the database.

## Tests

Run from the root checkout with Swift 6.4.2:

    swift test --traits SQLiteAdapter --filter SQLSQLite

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
