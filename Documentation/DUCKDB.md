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
| `LIKE`, `lower`, `upper` | `translate` for the ASCII letters | SQLite ignores the case of ASCII letters in `LIKE` and changes only these |
| `a % b`, `CAST(a AS INTEGER)`, shifts | `CAST(trunc(a) AS BIGINT)` | DuckDB rounds where SQLite cuts, and small numbers have 32 bits |
| `CAST(a AS REAL)`, `round(a)` | `CAST(a AS DOUBLE)` | `REAL` has 32 bits in DuckDB |
| `date`, `time`, `datetime`, `unixepoch`, `strftime` | a cast to `TIMESTAMP` | DuckDB has no functions of this form |
| `sqrt`, `ln`, `pow` and similar | `nullif(…, 'nan')` | SQLite returns NULL where there is no result |
| `median`, `percentile`, `percentile_cont` | `quantile_cont` | The same calculation under another name |
| `group_concat` with ORDER BY | `string_agg` | Another name |
| `IS`, `iif`, `trim`, `unicode`, `octet_length` | `IS NOT DISTINCT FROM`, `CASE` and similar | Missing in DuckDB, or different at the edges |
| VALUES as a source | `AS "v"("column1", "column2")` | DuckDB calls the columns `col0`, `col1` |

## What is refused

- Division without a visibly real operand, because SQLite divides integers as
  integers. Write `CAST(a AS REAL) / b` or `1.0 * a / b`.
- `INTERSECT` after `UNION` or `EXCEPT`, because DuckDB runs `INTERSECT` first.
- Text, numbers or BLOBs together in one comparison, `CASE`, `coalesce` or
  `VALUES` column, as far as the syntax shows the types.
- Joining a condition or a real number to text, and `IN` with an empty list.
- The operators `MATCH`, `REGEXP`, `->` and `->>`, `%` with a real number, and
  shifts by anything but a number from 0 to 63.
- `CAST` to `NUMERIC` or `BLOB`, or of a text value to a number.
- `GLOB`, `COLLATE`, row values, `INDEXED BY`, `TRUE`, `FALSE` and the keywords
  for the current time.
- `LIKE` with an `ESCAPE` that is a letter, `%`, `_` or not a visible text.
- `min` and `max` with several arguments, `total`, `typeof`, `hex`, `quote`,
  `format`, `char`, `julianday`, `timediff`, `random` and functions about the
  connection.
- `round` to more than twelve digits, `mod`, `log` with a base and
  `percentile_disc`. A percentage has to be a literal.
- Text aggregates without ORDER BY, because DuckDB doesn't promise an order.
- JSON, FTS5, vector search and functions of the caller.
- Changes, schema statements and `EXPLAIN` have no DuckDB form.

### Dates

The date functions read `2024-05-06`, optionally with a time such as `10:30`,
`10:30:15` or `10:30:15.250` after a space or `T`. DuckDB's own `DATE` and
`TIMESTAMP` columns work as well. For any other text DuckDB stops with an error,
also where SQLite returns NULL or knows more forms, such as `now` or a time zone.

Admitted modifiers are the literals `start of day`, `start of month`,
`start of year` and a count of days, hours, minutes or seconds such as `-7 days`.
Months and years are refused: SQLite moves 31 January by a month into March,
DuckDB to the end of February. Results outside the years 0 to 9999 differ.

`strftime` takes a literal format with `%Y %m %d %H %M %S %T %I %p %j %w %u %W %U %V %%`.

## What can still differ

The rules see the query, not the tables. The caller has to know these:

- A value bound to a column needs the type of the column. DuckDB converts
  `"n" = '1'` to a number comparison, SQLite decides by the column's affinity.
- Conditions return `true` and `false` instead of 1 and 0.
- `UNION`, `CASE` and `coalesce` give all values one type, so 1 can become 1.0.
- A column with conditions or real numbers gives other text when joined to text.
- Sums, averages and percentiles of real numbers can differ in the last digits, and
  so can `round` once the digits before and after the point add up to about 15.
- `floor` and `ceil` return a real number for integers and lose digits above 2⁵³.
- `%` returns an integer for real columns.
- `CAST(… AS REAL)` reads the texts `nan`, `inf` and `1_000` as numbers.
- A large integer compared with a real number is rounded first.
- `length` counts the characters after a NUL character too.
- `rowid` starts at 0 instead of 1.

DuckDB stops with an error, where SQLite goes on, when integers overflow, when a
scalar subquery returns several rows, for a negative `LIMIT`, for a bound value in
`ORDER BY`, for calculations with text or conditions, for `LIKE` and text functions on
numbers, and for a text that isn't a complete number in `CAST`.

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
