# Changelog

Until 1.0, a new minor version (0.2.0) can change the API. Patch versions (0.1.1) don't.

## 0.3.0

Queries for DuckDB, comma-separated sources and joins in parentheses. Statements written for 0.2.0 emit the same SQL as before.

- Sources in `FROM` can be separated by a comma, with the join kind `.comma`. `JoinKind` has this new case, so a `switch` over it without a `default` needs it.
- A join can take several joined sources in parentheses on its right side, with the new type `JoinGroup`: `a LEFT JOIN (b JOIN c ON …) ON …`. `JoinContribution` has the new case `.group`.
- `emit(profile: .duckDB2)` writes a query for DuckDB, experimental. Forms that would return other values there are refused, see [Queries for DuckDB](Documentation/DUCKDB.md).
  It covers `LIKE`, `CAST`, text, date, math and percentile functions.
- `SQLError` has the new case `.unsupportedInDuckDB`.
- A [documentation website](https://thorfuchs.github.io/Swift-SQL/) with guides, examples and the API reference of all three libraries.

## 0.2.0

More schema statements, `EXPLAIN` and typed query results. Statements written for 0.1.0 emit the same SQL as before.

- `SchemaTable` takes table constraints: `PRIMARY KEY`, `UNIQUE` and `FOREIGN KEY` over several columns, and `CHECK`, each with an optional name. Foreign keys can be deferred to the commit.
- `SchemaTable` takes the options `withoutRowID` and `strict`, and columns can have the type `ANY`.
- `SchemaAlter` adds a column with `.addColumn`.
- Columns can have a default from an expression, such as the current time, and the constraint `.autoincrementPrimaryKey`.
- `Insert`, `Update` and `Delete` take common table expressions with `with(_:recursive:)`.
- `Explain` wraps a query or a change in `EXPLAIN QUERY PLAN` or `EXPLAIN`.
- New product `SQLSQLiteResults`, behind the trait `SQLiteAdapter`: declare the result columns once with `SQLiteResultColumns`, then read the rows as typed tuples or your own structs.
- `SQLDeclaredType`, `SchemaColumnConstraint`, `SchemaDefault`, `SchemaAlterOperation`, `SQLiteFeature`, `SQLClause` and `SQLError` have new cases, so a `switch` over them without a `default` needs them.
- `SchemaTable.init` has more parameters, all with defaults. Calls still compile; only code that passes the initializer as a function needs a change.

## 0.1.0

The first tagged version. SQL statements are Swift values that emit one SQL string and its bindings.

- Queries: `SELECT` with joins, common table expressions, subqueries, compound queries, `VALUES` and window functions.
- Changes: `INSERT`, upsert, `UPDATE` and `DELETE`, with `RETURNING`.
- Schema: create, alter and drop tables, create indexes and views, and FTS5 tables.
- Functions: scalar, aggregate, date and time, JSON, FTS5 and vector scan.
- `SQLSQLiteAdapter`, behind the trait `SQLiteAdapter`, hands an emitted statement to a Swift-SQLite transaction. Without the trait the package has no dependencies.

The README names what is missing. For the exact forms, see the [family ledger](Handoff/FAMILY-LEDGER.json).
