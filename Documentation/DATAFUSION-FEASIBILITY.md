# Could Swift-SQL support DataFusion?

State of 2026-12-27, checked with Apache DataFusion 56.0.0. This is a feasibility check.
Swift-SQL doesn't support DataFusion, and this document doesn't change that.

**Answer:** yes, for plain queries, but only with a profile of its own. The SQL written for
SQLite must not simply be sent to DataFusion: some statements run there without an error and
return other results.

**Recommendation:** don't build it. DataFusion is written in Rust and would need its own
bridge to Swift. For analytics on Apple platforms an engine in C or C++, such as DuckDB, is
the closer candidate, because Xcode can build it directly. Whether Swift-SQL should write SQL
for DuckDB is a separate question with its own comparison.

## What was measured

The [comparison](../Experiments/DataFusionFeasibility/compare.py) ran 127 query statements
that Swift-SQL emits for SQLite, unchanged, and compared the rows with those of SQLite
3.54.1. The other 188 checked statements change data or schemas, or have to fail, and were
not run. 14 more short statements check everyday expressions such as `LIKE` and division.
The [full result](../Evidence/F5/datafusion.json) lists every statement.

| Result in DataFusion | Statements |
| --- | --- |
| Same rows and value types | 44 |
| Same values, but `true` and `false` instead of 1 and 0 | 3 |
| Other results, without an error | 8 |
| Refused with an error | 72 |

DataFusion was set to sort NULL first, as SQLite does. With its own default, three more
statements return other results. A check statement often combines several forms and counts
as refused if one of them is missing, so the table shows less overlap than there is. One
statement returns several rows without `ORDER BY`, and they came back in another order in
one of three runs.

## What works unchanged

- Quoted names, aliases and the numbered values `?1`, `?2`
- `WHERE`, `GROUP BY`, `HAVING`, `ORDER BY`, `LIMIT` and `OFFSET`
- `INNER`, `LEFT`, `RIGHT` and `CROSS JOIN` with columns that name their table
- Derived tables, `VALUES`, `UNION`, `INTERSECT`, `EXCEPT` and plain `WITH`
- Scalar and correlated subqueries, and `EXISTS`
- `CASE`, common aggregates with `FILTER`, and the common window functions once NULL sorts
  first

## What silently differs

These matter most, because nothing fails:

| Form | SQLite | DataFusion |
| --- | --- | --- |
| `'Swift' LIKE 'swift'` | true | false, upper and lower case differ |
| Largest integer + 1 | becomes a real number | wraps around to the smallest integer |
| Column without table name after `FULL JOIN` with `USING`, `NATURAL FULL` or `NATURAL RIGHT JOIN` | value from either side | can be NULL |
| Comparing a number with a text | depends on column and value types | converts, so `'1'` equals 1 |
| Row values that contain NULL | result can be NULL | true or false |
| `substr` with a negative start | counts from the end | returns the whole text in the checked case |
| `TRUE` when a column has that name | the column | the constant |

## What is refused

- 40 statements use a function or table function that DataFusion doesn't have under this
  name, such as the JSON functions, `typeof`, `total`, `group_concat`, `hex`, `date` and FTS5.
- 12 use syntax it doesn't parse, such as `MATCH`, `GLOB`, `INDEXED BY`, frame `EXCLUDE` and
  `MATERIALIZED`.
- The rest hits stricter rules: a number is not a condition, two result columns can't have
  the same name, every selected column must be grouped, and a bound value sometimes needs a
  `CAST` because its type isn't known. Dividing by zero is an error instead of NULL.

## What support would still take

1. A separate profile that admits only the forms above and refuses the rest. It must not
   reuse the SQLite profiles.
2. Fixed choices for the silent differences: always write `NULLS FIRST` or `NULLS LAST`,
   require the table name after `USING`, and leave out `LIKE`, row values and `substr` with
   a negative start until they have their own rules.
3. A `CAST` around bound values, or typed values from the caller.
4. A separate adapter package for the engine, which is written in Rust. The core stays free
   of dependencies.
5. A comparison with real DataFusion for every admitted form, as SQLite has today, pinned to
   one version.

## Limits of this check

- One engine version on Linux, through its Python package, with small tables of integers and
  texts. Dates, decimals, nested types, files and speed were not looked at.
- How to call DataFusion from Swift was not examined.

## Repeat it

```sh
python3 -m venv .venv
.venv/bin/pip install -r Experiments/DataFusionFeasibility/requirements.txt
swift run --quiet SQLOracleFixtures > fixtures.json
.venv/bin/python Experiments/DataFusionFeasibility/compare.py --fixtures fixtures.json \
    --null-ordering nulls_min --output datafusion.json
```
