# Queries for DuckDB

`emit(profile: .duckDB2)` writes a query for DuckDB. The rules are experimental
and were compared with DuckDB 2.0.1. They follow one principle: a form is
admitted when DuckDB returned the same values as SQLite 3.54.1, and otherwise
refused with `SQLError.unsupportedInDuckDB`. Admitting more later doesn't break
callers.

```swift
import SQL

struct Sales: Sendable {
    let region = Field<String>("region")
    let amount = Field<Double>("amount")
}

let s = Table("sales", schema: Sales())
let output = try Select {
    s.region
    AggregateCall(.sum, s.amount.sqlExpression)
}
.from(s)
.groupBy { s.region }
.orderBy { s.region.desc() }
.emit(profile: .duckDB2)
// SELECT "sales"."region", sum("sales"."amount") FROM "sales"
// GROUP BY "sales"."region" ORDER BY "sales"."region" DESC NULLS LAST
```

The result is a `RenderedDuckDBSQL` with the SQL and its values. This separate
type keeps DuckDB SQL out of the SQLite adapter. Swift-SQL doesn't run it.

## What is written differently

| Form | In DuckDB | Reason |
| --- | --- | --- |
| ORDER BY without a place for NULL | `NULLS FIRST`, or `NULLS LAST` after `DESC` | DuckDB sorts NULL last |
| `a / b` | `a / nullif(b, 0)` | DuckDB returns infinity for a division by zero, SQLite NULL |
| A real literal, `1.5` | `1.5e0` | `1.5` is a decimal number in DuckDB |
| A comma in FROM | `CROSS JOIN` | The comma binds less than a join keyword in DuckDB |
| VALUES as a source | `AS "v"("column1", "column2")` | DuckDB calls the columns `col0`, `col1` |

## What is refused

- Division without a visibly real operand, because SQLite divides integers as
  integers. Write `1.0 * a / b`.
- `INTERSECT` after `UNION` or `EXCEPT`, because DuckDB runs `INTERSECT` first.
- Text, numbers or BLOBs together in one comparison, `CASE`, `coalesce` or
  `VALUES` column, as far as the syntax shows the types.
- Joining a condition or a real number to text, and `IN` with an empty list.
- The operators `%`, `<<`, `>>`, `IS`, `IS NOT`, `MATCH`, `REGEXP`, `->` and
  `->>`. `IS NULL` and `IS DISTINCT FROM` are admitted.
- `CAST`, `LIKE`, `GLOB`, `COLLATE`, row values, `INDEXED BY` and the date and
  time keywords.
- All functions except `count`, `sum`, `avg`, `min` and `max` with one argument,
  `length`, `abs`, `coalesce`, `ifnull`, `nullif` and the window functions.
- `ORDER BY` inside aggregates, JSON, FTS5, vector search, math and percentile
  functions, and functions of the caller.
- Changes, schema statements and `EXPLAIN` have no DuckDB form.

## What can still differ

The rules see the query, not the tables. The caller has to know these:

- A value bound to a column needs the type of the column. DuckDB converts
  `"n" = '1'` to a number comparison, SQLite decides by the column's affinity.
- Conditions return `true` and `false` instead of 1 and 0.
- `UNION`, `CASE` and `coalesce` give all values one type, so 1 can become 1.0.
- A column with conditions or real numbers gives other text when joined to text.
- Sums and averages of real numbers can differ in the last digits.
- A large integer compared with a real number is rounded first.
- `length` counts the characters after a NUL character too.
- `rowid` starts at 0 instead of 1.

DuckDB stops with an error, where SQLite goes on, when integers overflow, when a
scalar subquery returns several rows, for a negative `LIMIT`, for a bound value in
`ORDER BY`, and for calculations with text or conditions.

DuckDB can also read a file when a table name looks like one, such as `"data.csv"`.
Turn this off with `SET enable_external_access = false` if table names come from
outside.

## How it was checked

`Tools/duckdb_oracle.py` runs the query fixtures in DuckDB and compares the rows
with the ones from SQLite. Four fixtures differ in ways that the rules can't see;
the script names them and fails if they change. The
[receipt](../Evidence/DuckDB/queries.json) has every case.

```bash
pip install duckdb==2.0.1
swift run --quiet SQLOracleFixtures > fixtures.json
python3 Tools/duckdb_oracle.py --fixtures fixtures.json --output queries.json
```
