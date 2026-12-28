# Query construction

## INSERT values

The experimental F3A profile admits structured INSERT VALUES or DEFAULT
VALUES and structured query sources, optional SQLite conflict actions and RETURNING selections. Emission
produces ``RenderedMutation``, a distinct type that carries SQL and bindings but
no execution authority. It is not accepted automatically by the existing
``RenderedSQL`` query adapter; the consumer owns write transactions, policy,
result handling and native error handling. SQLite decides duplicate-column and
constraint behavior.

```swift
import SQL

let values = ValuesQuery([[.bind(.integer(1)), .bind(.text("Ada"))]])
let insert = Insert(into: QualifiedName("people"), columns: [Identifier("id"), Identifier("name")], values: values)
    .returning([.expression(.column(QualifiedName("id")), alias: nil)])
let result = try insert.emit(profile: .f3a)
precondition(result.sql == "INSERT INTO \"people\" (\"id\", \"name\") VALUES (?1, ?2) RETURNING \"id\"")
precondition(result.bindings == [.integer(1), .text("Ada")])
```

An INSERT query source can be a ``Query`` containing SELECT, compound, VALUES
or WITH syntax. SQLite checks the source width and native name resolution.

```swift
import SQL

let source = Select { Bind(.integer(2)); Bind(.text("Lin")) }
let insert = Insert(into: QualifiedName("people"), columns: [Identifier("id"), Identifier("name")], query: .select(source))
let result = try insert.emit(profile: .f3a)
precondition(result.sql == "INSERT INTO \"people\" (\"id\", \"name\") SELECT ?1, ?2")
precondition(result.bindings == [.integer(2), .text("Lin")])
```

## UPDATE and DELETE

``Update`` accepts ordered column assignments, an optional target alias,
optional SQLite conflict action, WHERE and RETURNING. ``Delete`` supports an
optional alias, WHERE and RETURNING. Both emit ``RenderedMutation``; SQLite and
the consumer determine effects, transaction policy and returned rows. Omitting
WHERE retains SQLite's native all-rows behavior.
INSERT may add ``Insert/onConflictDoNothing(target:)`` with an optional nonempty
column target. SQLite resolves uniqueness conflicts; NOT NULL and other unrelated
errors are not suppressed. UPSERT is unavailable after DEFAULT VALUES.
For INSERT SELECT, SQLite's parsing rules may require a WHERE clause before
ON CONFLICT. ``Insert/onConflictDoUpdate(target:assignments:predicate:)`` adds scalar
assignments and an optional update predicate; use a qualified column expression
for SQLite’s `excluded` relation. SQLite uses ABORT for errors in DO UPDATE.
An ordered ``AssignmentContribution`` list also supports row-value and
query-valued tuple assignments in DO UPDATE. Conflict targets with expressions,
collations or WHERE, and multiple UPSERT clauses remain outside these forms.
UPDATE can also use one structured named FROM source. SQLite determines which
source row supplies values when multiple rows match a target row.
Ordered ``AssignmentContribution`` values can mix single-column assignments
with ``TupleAssignment`` row values. The tuple's column and row widths must
match. ``QueryTupleAssignment`` additionally accepts a structured query; SQLite
checks its result width and determines its native update behavior.

```swift
import SQL

let update = Update(QualifiedName("people"), assignments: [Assignment(Identifier("name"), value: .bind(.text("Lin")))])
    .where(Expression.column(QualifiedName("id")).eq(Bind(.integer(1))))
let result = try update.emit(profile: .f3a)
precondition(result.sql == "UPDATE \"people\" SET \"name\" = ?1 WHERE (\"id\" = ?2)")
precondition(result.bindings == [.text("Lin"), .integer(1)])
```

```swift
import SQL

let id = Expression.column(QualifiedName([Identifier("excluded"), Identifier("id")]))
let name = Expression.column(QualifiedName([Identifier("excluded"), Identifier("name")]))
let tuple = TupleAssignment([Identifier("id"), Identifier("name")], row: RowValue([id, name]))
let result = try Insert(into: QualifiedName("people"), columns: [Identifier("id"), Identifier("name")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("Lin"))]]))
    .onConflictDoUpdate(target: [Identifier("id")], contributions: [.tuple(tuple)]).emit(profile: .f3a)
precondition(result.sql == "INSERT INTO \"people\" (\"id\", \"name\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO UPDATE SET (\"id\", \"name\") = (\"excluded\".\"id\", \"excluded\".\"name\")")
precondition(result.bindings == [.integer(1), .text("Lin")])
```

```swift
import SQL

let excludedName = Expression.column(QualifiedName([Identifier("excluded"), Identifier("name")]))
let result = try Insert(into: QualifiedName("people"), columns: [Identifier("id"), Identifier("name")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("Lin"))]]))
    .onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("name"), value: excludedName)]).emit(profile: .f3a)
precondition(result.sql == "INSERT INTO \"people\" (\"id\", \"name\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO UPDATE SET \"name\" = \"excluded\".\"name\"")
precondition(result.bindings == [.integer(1), .text("Lin")])
```

```swift
import SQL

let result = try Insert(into: QualifiedName("people"), columns: [Identifier("id")], values: ValuesQuery([[.bind(.integer(1))]]))
    .onConflictDoNothing(target: [Identifier("id")]).emit(profile: .f3a)
precondition(result.sql == "INSERT INTO \"people\" (\"id\") VALUES (?1) ON CONFLICT (\"id\") DO NOTHING")
precondition(result.bindings == [.integer(1)])
```

```swift
import SQL

let source = Query.select(Select([.expression(.bind(.integer(2)), alias: nil), .expression(.bind(.text("Lin")), alias: nil)]))
let assignment = QueryTupleAssignment([Identifier("id"), Identifier("name")], query: source)
let result = try Update(QualifiedName("people"), contributions: [.queryTuple(assignment)]).emit(profile: .f3a)
precondition(result.sql == "UPDATE \"people\" SET (\"id\", \"name\") = (SELECT ?1, ?2)")
precondition(result.bindings == [.integer(2), .text("Lin")])
```

```swift
import SQL

let tuple = TupleAssignment([Identifier("id"), Identifier("name")], row: RowValue([.bind(.integer(2)), .bind(.text("Lin"))]))
let result = try Update(QualifiedName("people"), contributions: [.tuple(tuple)]).emit(profile: .f3a)
precondition(result.sql == "UPDATE \"people\" SET (\"id\", \"name\") = (?1, ?2)")
precondition(result.bindings == [.integer(2), .text("Lin")])
```

## WITH before a change

``Insert/with(_:recursive:)``, ``Update/with(_:recursive:)`` and
``Delete/with(_:recursive:)`` put common table expressions in front of the
change. Its queries, an UPDATE source and RETURNING can read them by name. SQLite
rejects a common table expression as the table to change. The prefix comes first
in the SQL, so its bindings come first too, wherever you call the method.

```swift
import SQL

let old = CommonTableExpression(Identifier("old"), columns: [Identifier("id")],
    body: .select(Select([.expression(.column(QualifiedName("id")), alias: nil)])
        .from(TableReference(QualifiedName("people")))
        .where(Expression.column(QualifiedName("age")).greaterThan(Bind(.integer(90))))))
let result = try Delete(from: QualifiedName("visits"))
    .where(.inSubquery(.column(QualifiedName("person")), Select([.expression(.column(QualifiedName("id")), alias: nil)]).from(TableReference(QualifiedName("old")))))
    .with([old]).emit(profile: .f3a)
precondition(result.sql == "WITH \"old\" (\"id\") AS (SELECT \"id\" FROM \"people\" WHERE (\"age\" > ?1)) DELETE FROM \"visits\" WHERE (\"person\" IN (SELECT \"id\" FROM \"old\"))")
precondition(result.bindings == [.integer(90)])
```

## Explaining a statement

``Explain`` shows how SQLite would run a query or a change, for example whether
it uses an index. SQLite only compiles the statement, so explaining a DELETE
deletes nothing. The result is a ``RenderedSQL``. Its rows are meant for people:
their format can change with every SQLite version, so don't parse them in an app.

```swift
import SQL

let query = Select([.expression(.column(QualifiedName("name")), alias: nil)])
    .from(TableReference(QualifiedName("people")))
    .where(Expression.column(QualifiedName("id")).eq(Bind(.integer(7))))
let plan = try Explain(.query(.select(query))).emit(profile: .f2b)
precondition(plan.sql == "EXPLAIN QUERY PLAN SELECT \"name\" FROM \"people\" WHERE (\"id\" = ?1)")
precondition(plan.bindings == [.integer(7)])
```

``ExplainMode/program`` lists the instructions of SQLite's virtual machine instead.
Before a change, choose a profile that admits it, such as ``SQLiteProfile/f3a``.
Some connections refuse an explained change in a read transaction, because SQLite
reports it as a writing statement.

## FTS5 table-valued queries

An FTS5 table can be used as an explicitly aliased FROM source or JOIN with
one structured search expression. The table name is a quoted identifier; the
bound search value is interpreted by SQLite's FTS5 query language and is not a
literal-search guarantee. SQLite determines provider availability and context.

```swift
import SQL

let query = Select { Expression.column(QualifiedName([Identifier("f"), Identifier("body")])) }
    .fromFTS5(QualifiedName("docs_fts"), query: .bind(.text("red")), as: Identifier("f"))
let result = try query.emit(profile: .f2d)
precondition(result.sql == "SELECT \"f\".\"body\" FROM \"docs_fts\"(?1) AS \"f\"")
precondition(result.bindings == [.text("red")])
```

## JSON table-valued sources

The F2D profile admits aliased `json_each`, `json_tree`, `jsonb_each` and
`jsonb_tree` sources and JOINs with one JSON input and an optional path. The
arguments are structured expressions and may refer to a preceding table where
SQLite allows it. SQLite checks JSON, paths and source semantics; JSONB
container results remain opaque BLOBs.

```swift
import SQL

let query = Select { Expression.column(QualifiedName([Identifier("j"), Identifier("value")])) }
    .from(JSONTableFunction.each, arguments: [.bind(.text("[1,2]"))], as: Identifier("j"))
let result = try query.emit(profile: .f2d)
precondition(result.sql == "SELECT \"j\".\"value\" FROM json_each(?1) AS \"j\"")
precondition(result.bindings == [.text("[1,2]")])
```

Build projections, sources, joins, grouping and ordering with explicit SQL clauses.

The emitted clause order is SELECT, FROM, JOIN, WHERE, GROUP BY, HAVING,
ORDER BY, LIMIT and OFFSET, regardless of Swift modifier order.
JOIN contributions preserve their order. Calling a singleton modifier twice
records an error instead of silently replacing it.

## Joins and aggregation

```swift
import SQL

struct Items: Sendable {
    let category = Field<Int64>("category")
}
struct Categories: Sendable {
    let id = Field<Int64>("id")
    let label = Field<String>("label")
}

let i = Table("items", schema: Items()).aliased(as: "i")
let c = Table("categories", schema: Categories()).aliased(as: "c")
let n = Expression.countAll()
let query = Select { c.label; n.as("n") }
    .from(i)
    .join(Join(.inner, c.reference, constraint: .on(i.category.eq(c.id))))
    .groupBy { c.label }
    .having(n.greaterThan(Bind(.integer(1))))
    .orderBy { n.desc(); c.label.asc() }
let result = try query.emit()
precondition(result.sql == "SELECT \"c\".\"label\", count(*) AS \"n\" FROM \"items\" AS \"i\" INNER JOIN \"categories\" AS \"c\" ON (\"i\".\"category\" = \"c\".\"id\") GROUP BY \"c\".\"label\" HAVING (count(*) > ?1) ORDER BY count(*) DESC, \"c\".\"label\" ASC")
precondition(result.bindings == [.integer(1)])
```

INNER and LEFT require ON or nonempty USING in this profile. CROSS admits
no join constraint. HAVING legality and aggregate grouping remain native
SQL questions. A query may have no FROM source, but JOIN requires FROM.

The experimental F2B profile adds LEFT OUTER, RIGHT, RIGHT OUTER, FULL
and FULL OUTER with ON or nonempty USING, and NATURAL, NATURAL LEFT,
NATURAL RIGHT and NATURAL FULL without a separate constraint. SQLite chooses
NATURAL columns by matching names and determines outer-join NULL extension.
This is a deliberately bounded subset of SQLite's accepted join grammar.

```swift
import SQL

let query = Select { AllColumns() }
    .from(TableReference(QualifiedName("a")))
    .join(Join(.full, TableReference(QualifiedName("b")), constraint: .using([Identifier("id")])))
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"a\" FULL JOIN \"b\" USING (\"id\")")
precondition(result.bindings.isEmpty)
```

The same profile separates sources with a comma: use ``JoinKind/comma`` and
put the condition into WHERE. SQLite reads commas and join keywords from left
to right, so the ON of a later join can name every earlier source.

```swift
import SQL

let left = Expression.column(QualifiedName([Identifier("a"), Identifier("id")]))
let right = Expression.column(QualifiedName([Identifier("b"), Identifier("id")]))
let query = Select { AllColumns() }
    .from(TableReference(QualifiedName("a")))
    .join(Join(.comma, TableReference(QualifiedName("b")), constraint: .none))
    .where(left.eq(right))
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"a\", \"b\" WHERE (\"a\".\"id\" = \"b\".\"id\")")
```

Joins run from left to right. ``JoinGroup`` puts joined sources in parentheses, so
they are joined first. Here every row of `a` stays, even without a match in both
`b` and `c`:

```swift
import SQL

func id(_ table: String) -> Expression {
    .column(QualifiedName([Identifier(table), Identifier("id")]))
}
let group = JoinGroup(TableReference(QualifiedName("b")))
    .join(Join(.inner, TableReference(QualifiedName("c")), constraint: .on(id("b").eq(id("c")))))
let query = Select { AllColumns() }
    .from(TableReference(QualifiedName("a")))
    .join(.left, group, constraint: .on(id("a").eq(id("b"))))
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"a\" LEFT JOIN (\"b\" INNER JOIN \"c\" ON (\"b\".\"id\" = \"c\".\"id\")) ON (\"a\".\"id\" = \"b\".\"id\")")
```

## Explicit table index requirements

The experimental F2B syntax profile adds a named index requirement or
`NOT INDEXED` to a named source, including joined sources. SQLite checks
whether an index exists and can be used. `NOT INDEXED` still permits rowid
lookup. This is a requirement, not a performance hint or authorization.

```swift
import SQL

let source = TableReference(QualifiedName("items"), alias: Identifier("i"),
                            index: .indexedBy(Identifier("items_by_name")))
let query = Select { AllColumns() }.from(source)
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"items\" AS \"i\" INDEXED BY \"items_by_name\"")
precondition(result.bindings.isEmpty)
```

## Scalar and EXISTS subqueries

The F2B profile admits structured scalar subqueries and EXISTS, including
correlated column references. Swift-SQL preserves names and binding order;
SQLite resolves correlation and validates the scalar result shape. Query and
expression nesting share construction and emission budgets.
Use `inSubquery` or `notInSubquery` for scalar or ``RowValue`` membership
against a Select; SQLite checks result width and determines NULL and
empty-result behavior.

An explicitly aliased derived SELECT can also be used as a FROM source. The
source shares construction and emission budgets and bindings with its outer
query. Further JOINs may follow it; native SQLite resolves its columns.
JOIN can itself take an explicitly aliased Select. ``Select/joinContributions``
exposes the complete mixed order; the existing ``Select/joins`` view contains
the named-table contributions in relative order.

```swift
import SQL

let inner = Select { Bind(.integer(7)).as("n") }
let n = Expression.column(QualifiedName([Identifier("q"), Identifier("n")]))
let result = try Select { Bind(.integer(3)); n }.from(inner, as: Identifier("q")).emit(profile: .f2b)
precondition(result.sql == "SELECT ?1, \"q\".\"n\" FROM (SELECT ?2 AS \"n\") AS \"q\"")
precondition(result.bindings == [.integer(3), .integer(7)])
```

```swift
import SQL

let inner = Select { Bind(.integer(7)).as("n") }
let result = try Select { AllColumns() }.from(TableReference(QualifiedName("items")))
    .join(.cross, inner, as: Identifier("q"), constraint: .none).emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"items\" CROSS JOIN (SELECT ?1 AS \"n\") AS \"q\"")
precondition(result.bindings == [.integer(7)])
```

```swift
import SQL

let inner = Select { Bind(.integer(7)) }
let query = Select { Bind(.integer(2)); Expression.scalarSubquery(inner) }
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT ?1, (SELECT ?2)")
precondition(result.bindings == [.integer(2), .integer(7)])
```

```swift
import SQL

let candidates = Select { Bind(.integer(2)) }
let query = Select { Bind(.integer(2)).inSubquery(candidates) }
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT (?1 IN (SELECT ?2))")
precondition(result.bindings == [.integer(2), .integer(2)])
```

```swift
import SQL

let row = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let query = Select { row.inSubquery(Select { Bind(.integer(1)); Bind(.integer(2)) }) }
let result = try query.emit(profile: .f2b)
precondition(result.sql == "SELECT ((?1, ?2) IN (SELECT ?3, ?4))")
precondition(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(2)])
```

## VALUES statements

``ValuesQuery`` represents VALUES with one or more equally sized nonempty rows,
as a top-level statement or an explicitly aliased FROM or JOIN source. It preserves expression order and bindings;
SQLite determines result storage classes and configured native limits.

```swift
import SQL

let result = try ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))],
                              [.bind(.integer(2)), .bind(.text("y"))]]).emit(profile: .f2b)
precondition(result.sql == "VALUES (?1, ?2), (?3, ?4)")
precondition(result.bindings == [.integer(1), .text("x"), .integer(2), .text("y")])
```

```swift
import SQL

let values = ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]])
let column = Expression.column(QualifiedName([Identifier("v"), Identifier("column1")]))
let result = try Select { column }.from(values, as: Identifier("v")).emit(profile: .f2b)
precondition(result.sql == "SELECT \"v\".\"column1\" FROM (VALUES (?1), (?2)) AS \"v\"")
precondition(result.bindings == [.integer(1), .integer(2)])
```

```swift
import SQL

let result = try Select { AllColumns() }.from(TableReference(QualifiedName("items")))
    .join(.cross, ValuesQuery([[.bind(.integer(1))]]), as: Identifier("v"), constraint: .none)
    .emit(profile: .f2b)
precondition(result.sql == "SELECT * FROM \"items\" CROSS JOIN (VALUES (?1)) AS \"v\"")
precondition(result.bindings == [.integer(1)])
```

## Compound SELECT

``CompoundSelect`` constructs a top-level sequence of Select and ValuesQuery
terms with explicit UNION, UNION ALL, INTERSECT or EXCEPT. Terms share the whole-statement budgets and
binding order. This form rejects ORDER BY and LIMIT in individual terms;
use its explicit compound-wide `orderBy` and `limit` modifiers. SQLite
checks whether compound ordering expressions match result columns. A ``Query``
can wrap Select, CompoundSelect, ValuesQuery or WithSelect for admitted subquery and source
roles, while preserving shared limits. SQLite does not allow compound ORDER BY
or LIMIT when the rightmost term is VALUES. ``CompoundSelect/contributions``
exposes all subsequent terms; ``CompoundSelect/terms`` exposes only Select terms.

```swift
import SQL

let result = try CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) }).emit(profile: .f2b)
precondition(result.sql == "SELECT ?1 UNION ALL SELECT ?2")
precondition(result.bindings == [.integer(1), .integer(2)])
```

```swift
import SQL

let query: Query = .compound(CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) }))
let result = try Select { Bind(.integer(2)).inSubquery(query) }.emit(profile: .f2b)
precondition(result.sql == "SELECT (?1 IN (SELECT ?2 UNION ALL SELECT ?3))")
precondition(result.bindings == [.integer(2), .integer(1), .integer(2)])
```

```swift
import SQL

let result = try CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) })
    .orderBy([OrderingTerm(.ordinal(1), direction: .descending)])
    .limit(.bind(.integer(1))).emit(profile: .f2b)
precondition(result.sql == "SELECT ?1 UNION ALL SELECT ?2 ORDER BY 1 DESC LIMIT ?3")
precondition(result.bindings == [.integer(1), .integer(2), .integer(1)])
```

```swift
import SQL

let result = try CompoundSelect(ValuesQuery([[.bind(.integer(1))]]))
    .appending(.unionAll, Select { Bind(.integer(2)) }).emit(profile: .f2b)
precondition(result.sql == "VALUES (?1) UNION ALL SELECT ?2")
precondition(result.bindings == [.integer(1), .integer(2)])
```

## Common table expressions

``WithSelect`` prefixes a SELECT, compound or VALUES query with ordered structured CTEs. Each CTE can
contain a Select, CompoundSelect, ValuesQuery or WithSelect, optional column names and an
explicit materialization hint. SQLite determines name resolution, recursive
legality and termination; library syntax limits do not impose execution budgets.
WITH queries can themselves be used in admitted ``Query`` roles and nested CTE bodies.
Directly consecutive WITH prefixes are rejected; place a nested WITH in an
explicit query position instead.

```swift
import SQL

let cte = CommonTableExpression(Identifier("numbers"), columns: [Identifier("n")],
    materialization: .materialized, body: .values(ValuesQuery([[.bind(.integer(1))]])))
let result = try WithSelect([cte], body: Select { AllColumns() }
    .from(TableReference(QualifiedName("numbers")))).emit(profile: .f2b)
precondition(result.sql == "WITH \"numbers\" (\"n\") AS MATERIALIZED (VALUES (?1)) SELECT * FROM \"numbers\"")
precondition(result.bindings == [.integer(1)])
```

```swift
import SQL

let cte = CommonTableExpression(Identifier("x"), columns: [Identifier("n")],
    body: .values(ValuesQuery([[.bind(.integer(7))]])))
let inner = WithSelect([cte], body: Select { Expression.column(QualifiedName("n")) }
    .from(TableReference(QualifiedName("x"))))
let result = try Select { Expression.scalarSubquery(.withSelect(inner)) }.emit(profile: .f2b)
precondition(result.sql == "SELECT (WITH \"x\" (\"n\") AS (VALUES (?1)) SELECT \"n\" FROM \"x\")")
precondition(result.bindings == [.integer(7)])
```

```swift
import SQL

let cte = CommonTableExpression(Identifier("x"), body: .values(ValuesQuery([[.bind(.integer(1))]])))
let result = try WithSelect([cte], body: .values(ValuesQuery([[.bind(.integer(2))]]))).emit(profile: .f2b)
precondition(result.sql == "WITH \"x\" AS (VALUES (?1)) VALUES (?2)")
precondition(result.bindings == [.integer(1), .integer(2)])
```

## Projection and order

Use ``AllColumns`` only for projection. `distinct()` adds SELECT DISTINCT.
Sort direction and null placement are represented by ``OrderingTerm``.
Explicit ordinals are positive and, when projection width is known, in range.
An integer literal used as an ORDER BY expression can also denote a position
under native SQLite semantics; a bound integer is a bound scalar.

```swift
import SQL

let output = try Select { Literal(.integer(9)); Literal(.text("a")) }
    .distinct()
    .orderBy([OrderingTerm(.ordinal(2), direction: .descending)])
    .limit(Bind(.integer(4)), offset: Bind(.integer(2)))
    .emit()
precondition(output.sql == "SELECT DISTINCT 9, 'a' ORDER BY 2 DESC LIMIT ?1 OFFSET ?2")
precondition(output.bindings == [.integer(4), .integer(2)])
```

Use explicit `and` or `or` expressions instead of adding WHERE twice.

## Dropping schema objects

The experimental F3B profile admits ``SchemaDrop`` for tables, indexes, views
and triggers, with optional `IF EXISTS`. Names are structured and quoted; no
bind parameters are admitted in this grammar. Emission produces a distinct
``RenderedSchema`` value and never executes the statement. Consumers own the
execution and transaction policy. SQLite determines dependencies, foreign-key
behavior and errors. Admitting `DROP TRIGGER` does not admit trigger definitions.

```swift
import SQL

let drop = SchemaDrop(.view, name: QualifiedName([Identifier("main"), Identifier("old_view")]), ifExists: true)
let result = try drop.emit(profile: .f3b)
precondition(result.sql == "DROP VIEW IF EXISTS \"main\".\"old_view\"")
precondition(result.bindings.isEmpty)
```

## Creating views

``SchemaView`` constructs a view from a structured query, with optional `TEMP`,
`IF NOT EXISTS` and a nonempty explicit column list. SQLite determines query
legality, column widths, name resolution and existing-object behavior. The
stored schema definition cannot contain bind parameters: emission rejects them,
even inside nested queries, rather than converting runtime values into SQL.
The result is ``RenderedSchema`` and carries no execution authority.

```swift
import SQL

let query = Query.select(Select([.expression(.literal(.integer(7)), alias: nil)]))
let view = SchemaView(QualifiedName("answer"), columns: [Identifier("n")], query: query)
let result = try view.emit(profile: .f3b)
precondition(result.sql == "CREATE VIEW \"answer\" (\"n\") AS SELECT 7")
precondition(result.bindings.isEmpty)
```

## Creating a table from a query

``SchemaTableAs`` constructs `CREATE TABLE AS` with optional `TEMP` and
`IF NOT EXISTS` and a structured query. Unlike a stored view definition,
SQLite permits bound values in the source query; they remain separate ordered
bindings. SQLite derives table columns and declared types from the query and
determines native behavior. The ``RenderedSchema`` result grants no execution
or transaction authority.

```swift
import SQL

let source = Query.select(Select([.expression(.bind(.integer(42)), alias: Identifier("n"))]))
let statement = SchemaTableAs(QualifiedName("results"), query: source)
let result = try statement.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"results\" AS SELECT ?1 AS \"n\"")
precondition(result.bindings == [.integer(42)])
```

## Creating a table from columns

``SchemaTable`` creates a bounded ordered list of ``SchemaColumn`` definitions.
The current ``SQLDeclaredType`` subset is INTEGER, REAL, TEXT, BLOB, NUMERIC
and ANY; a column may omit its type. ``SchemaColumnConstraint`` currently supports
PRIMARY KEY, NOT NULL and UNIQUE in source order. SQLite determines duplicate
names, constraint interactions, indexes and native errors. More type names
and constraint clauses remain outside this subset. The emitted
``RenderedSchema`` contains no bindings and grants no execution authority.

```swift
import SQL

let table = SchemaTable(QualifiedName("people"), columns: [
    SchemaColumn(Identifier("id"), type: .integer, constraints: [.primaryKey]),
    SchemaColumn(Identifier("name"), type: .text, constraints: [.notNull, .unique]),
])
let result = try table.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"people\" (\"id\" INTEGER PRIMARY KEY, \"name\" TEXT NOT NULL UNIQUE)")
precondition(result.bindings.isEmpty)
```

## Defaults and collations

``SchemaColumn`` can carry an explicitly authored ``SchemaDefault/literal(_:)``
and a named collation. Literal defaults can represent NULL, integer, finite
real, text and blob values; bound parameters cannot inhabit this role. The
emitter never converts bindings into literals. Text and identifiers are quoted,
and invalid literal values are diagnosed. SQLite determines whether the named
collation is registered and how it affects comparisons and uniqueness.

```swift
import SQL

let label = SchemaColumn(Identifier("label"), type: .text,
    defaultValue: .literal(.text("O'Brien")), collation: Identifier("NOCASE"), constraints: [.unique])
let result = try SchemaTable(QualifiedName("people"), columns: [label]).emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"people\" (\"label\" TEXT DEFAULT 'O''Brien' COLLATE \"NOCASE\" UNIQUE)")
precondition(result.bindings.isEmpty)
```

``SchemaDefault/expression(_:)`` lets SQLite compute the value for every inserted
row, for example the current time. The expression can't use other columns,
subqueries or bindings. ``SchemaColumnConstraint/autoincrementPrimaryKey`` never
reuses the key of a deleted row; without it, SQLite can.

```swift
import SQL

let result = try SchemaTable(QualifiedName("notes"), columns: [
    SchemaColumn(Identifier("id"), type: .integer, constraints: [.autoincrementPrimaryKey]),
    SchemaColumn(Identifier("made"), type: .text, defaultValue: .expression(.keyword(.currentTimestamp)), constraints: [.notNull]),
]).emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"notes\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, \"made\" TEXT DEFAULT (CURRENT_TIMESTAMP) NOT NULL)")
```

## Column references

``SchemaReference`` represents a column `REFERENCES` target with an optional
single target column and optional ON DELETE and ON UPDATE actions. The five
explicit ``SchemaReferenceAction`` values are syntax choices. SQLite foreign
key enforcement is controlled by the consumer's connection; this API neither
enables nor probes it. SQLite resolves the parent key and determines action
behavior. Native SQLite fixtures cover all five ON DELETE and ON UPDATE actions
with enforcement enabled, plus an explicit disabled control. For a key over
several columns or a deferred check, use ``SchemaForeignKey``. MATCH is not
part of either form.

```swift
import SQL

let reference = SchemaReference(Identifier("parent"), column: Identifier("id"), onDelete: .cascade)
let child = SchemaTable(QualifiedName("child"), columns: [SchemaColumn(Identifier("parent_id"), type: .integer, reference: reference)])
let result = try child.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"child\" (\"parent_id\" INTEGER REFERENCES \"parent\" (\"id\") ON DELETE CASCADE)")
precondition(result.bindings.isEmpty)
```

## Column checks

``SchemaCheck`` supplies a structured named or unnamed column `CHECK`
condition. The condition shares the table's limits and rejects bind parameters,
including in nested expressions. SQLite determines expression legality and
constraint behavior; in particular, SQLite rejects subqueries in CHECK and a
NULL result does not fail the constraint. For a condition over several columns,
use the same value as a ``SchemaTableConstraint/check(_:)``.

```swift
import SQL

let positive = SchemaCheck(.binary(.column(QualifiedName("n")), .greaterThan, .literal(.integer(0))), name: Identifier("positive"))
let table = SchemaTable(QualifiedName("items"), columns: [SchemaColumn(Identifier("n"), type: .integer, check: positive)])
let result = try table.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"items\" (\"n\" INTEGER CONSTRAINT \"positive\" CHECK ((\"n\" > 0)))")
precondition(result.bindings.isEmpty)
```

## Generated columns

``SchemaGenerated`` supplies a structured generated-column expression with an
explicit ``SchemaGeneratedStorage`` choice of `VIRTUAL` or `STORED`. Bind
parameters are rejected during schema emission, including inside nested
expressions. SQLite determines generated-expression legality: it rejects
subqueries, nondeterministic functions and incompatible defaults, and requires
at least one ordinary column. Creation and subsequent data operations remain
consumer-owned.

```swift
import SQL

let doubled = SchemaGenerated(.binary(.column(QualifiedName("n")), .multiply, .literal(.integer(2))), storage: .stored)
let table = SchemaTable(QualifiedName("items"), columns: [SchemaColumn(Identifier("n"), type: .integer), SchemaColumn(Identifier("doubled"), type: .integer, generated: doubled)])
let result = try table.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"items\" (\"n\" INTEGER, \"doubled\" INTEGER GENERATED ALWAYS AS ((\"n\" * 2)) STORED)")
precondition(result.bindings.isEmpty)
```

A generated expression may use the admitted structured JSON function syntax.
Native support requires a SQLite runtime with the relevant JSON functions;
this example does not assert index or query-plan behavior.

```swift
import SQL

let extracted = Expression.call(JSONFunction.extract, [.column(QualifiedName("doc")), .literal(.text("$.n"))])
let generated = SchemaGenerated(extracted, storage: .stored)
let table = SchemaTable(QualifiedName("documents"), columns: [SchemaColumn(Identifier("doc"), type: .text), SchemaColumn(Identifier("n"), type: .integer, generated: generated)])
let result = try table.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"documents\" (\"doc\" TEXT, \"n\" INTEGER GENERATED ALWAYS AS (json_extract(\"doc\", '$.n')) STORED)")
precondition(result.bindings.isEmpty)
```

## Table constraints and options

A ``SchemaTableConstraint`` covers what a single column can't express: a
primary key, `UNIQUE` or foreign key over several columns, and a `CHECK` that
compares columns. Constraints follow the columns in source order, and each can
have a name. A foreign key without referenced columns refers to the parent's
primary key. If it names them, both lists need the same length.
`initiallyDeferred` moves the check to the commit, so rows that refer to each
other can be inserted in any order.

`withoutRowID` and `strict` are table options. SQLite requires a primary key
for a table without a rowid. In a strict table it rejects values that don't fit
the declared type, and every column needs one of INTEGER, REAL, TEXT, BLOB or
ANY. SQLite reports both when it creates the table.

```swift
import SQL

let table = SchemaTable(QualifiedName("tags"), columns: [
    SchemaColumn(Identifier("document"), type: .integer, constraints: [.notNull]),
    SchemaColumn(Identifier("name"), type: .text, constraints: [.notNull]),
], constraints: [
    .primaryKey([SchemaKeyColumn(Identifier("document")), SchemaKeyColumn(Identifier("name"))]),
    .foreignKey(SchemaForeignKey([Identifier("document")], references: Identifier("documents"), onDelete: .cascade)),
], withoutRowID: true, strict: true)
let result = try table.emit(profile: .f3b)
precondition(result.sql == "CREATE TABLE \"tags\" (\"document\" INTEGER NOT NULL, \"name\" TEXT NOT NULL, PRIMARY KEY (\"document\", \"name\"), FOREIGN KEY (\"document\") REFERENCES \"documents\" ON DELETE CASCADE) WITHOUT ROWID, STRICT")
precondition(result.bindings.isEmpty)
```

## Creating indexes

``SchemaIndex`` creates a structured index over a nonempty list of
``SchemaIndexTerm`` expressions, with optional `UNIQUE`, `IF NOT EXISTS`,
collations, directions and a ``SchemaIndexPredicate``. Bind parameters are
rejected during schema emission in both terms and the partial predicate.
SQLite determines expression legality, collation availability, index effects
and query plans; subqueries and nondeterministic functions are rejected in the
native contexts tested. JSON expression indexes require a native JSON provider.

```swift
import SQL

let value = Expression.call(JSONFunction.extract, [.column(QualifiedName("doc")), .literal(.text("$.n"))])
let predicate = SchemaIndexPredicate(.binary(value, .greaterThan, .literal(.integer(0))))
let index = SchemaIndex(QualifiedName("idx"), on: Identifier("docs"), terms: [SchemaIndexTerm(value, direction: .descending)], predicate: predicate)
let result = try index.emit(profile: .f3b)
precondition(result.sql == "CREATE INDEX \"idx\" ON \"docs\" (json_extract(\"doc\", '$.n') DESC) WHERE (json_extract(\"doc\", '$.n') > 0)")
precondition(result.bindings.isEmpty)
```

## Altering a table

``SchemaAlter`` renames a table or a column, and adds or drops a column.
Each name is an identifier role and the emitted ``RenderedSchema`` has no
bindings or execution authority. SQLite determines dependency rewrites,
column eligibility, native errors and transaction effects.

```swift
import SQL

let alter = SchemaAlter(QualifiedName("people"), operation: .renameColumn(from: Identifier("old"), to: Identifier("name")))
let result = try alter.emit(profile: .f3b)
precondition(result.sql == "ALTER TABLE \"people\" RENAME COLUMN \"old\" TO \"name\"")
precondition(result.bindings.isEmpty)
```

An added column takes a whole ``SchemaColumn``. Existing rows get its default. SQLite
refuses a unique column. If the table has rows, it also refuses a required column
without a default and a default from an expression.

```swift
import SQL

let state = SchemaColumn(Identifier("state"), type: .text, defaultValue: .literal(.text("new")), constraints: [.notNull])
let result = try SchemaAlter(QualifiedName("people"), operation: .addColumn(state)).emit(profile: .f3b)
precondition(result.sql == "ALTER TABLE \"people\" ADD COLUMN \"state\" TEXT DEFAULT 'new' NOT NULL")
```

## Creating an FTS5 table

``SchemaVirtualTable`` admits `CREATE VIRTUAL TABLE` only for modules whose
argument grammar is typed. The first admitted module is FTS5: columns, optional
`UNINDEXED`, and ``FTS5TableOptions`` for the tokenizer, prefix indexes, content
mode, `columnsize`, `detail`, `locale` and `tokendata`. Option keys are fixed
vocabulary, text values are quoted for FTS5, and the result has no bindings or
execution authority. Whether the engine was built with FTS5, reserved column
names, option conflicts and tokenizer behavior are native checks. Special
FTS5 INSERT commands such as `rebuild` stay with the consumer.

```swift
import SQL

let table = SchemaVirtualTable(QualifiedName("docs"), using: .fts5(
    columns: [FTS5Column(Identifier("title")), FTS5Column(Identifier("path"), unindexed: true)],
    options: FTS5TableOptions(
        tokenizer: .porter(.unicode61(removeDiacritics: .complete)),
        prefixLengths: [2, 3],
        content: .external(Identifier("files"), rowid: Identifier("id")),
        detail: .columns
    )
))
let result = try table.emit(profile: .f3c)
precondition(result.sql == "CREATE VIRTUAL TABLE \"docs\" USING fts5(\"title\", \"path\" UNINDEXED, tokenize = 'porter unicode61 remove_diacritics 2', prefix = '2 3', content = 'files', content_rowid = 'id', detail = columns)")
precondition(result.bindings.isEmpty)
```

## Searching vectors with SQLite-Vector

``SQLiteVectorScan`` describes a `vector_full_scan` or `vector_quantize_scan`
source of the SQLite-Vector 1.2.0 provider. It is admitted only by the
``SQLiteProfile/sqliteVector`` profile. Table and column are names, emitted as
the text arguments the provider expects; the query vector and the optional
count are ordinary expressions, usually bindings. The provider returns the
columns `id` and `distance`. Registering the provider and preparing a column
with `vector_init` or `vector_quantize` stay with the consumer that owns the
connection; another provider such as sqlite-vec is not substituted.

```swift
import SQL

let id = Expression.column(QualifiedName([Identifier("v"), Identifier("id")]))
let distance = Expression.column(QualifiedName([Identifier("v"), Identifier("distance")]))
let nearest = Select { id; distance }
    .from(SQLiteVectorScan(.full, table: Identifier("docs"), column: Identifier("emb"),
                           query: .bind(.blob([0, 0, 128, 63, 0, 0, 0, 0])), count: .bind(.integer(5))),
          as: Identifier("v"))
    .orderBy([OrderingTerm(.expression(distance))])
let result = try nearest.emit(profile: .sqliteVector)
precondition(result.sql == "SELECT \"v\".\"id\", \"v\".\"distance\" FROM vector_full_scan('docs', 'emb', ?1, ?2) AS \"v\" ORDER BY \"v\".\"distance\"")
precondition(result.bindings == [.blob([0, 0, 128, 63, 0, 0, 0, 0]), .integer(5)])
```

## Using math, percentile and RTree features

The ``SQLiteProfile/engineExtensions`` profile admits three optional SQLite
engine features: the math functions (``MathFunction``), the percentile
aggregates (``PercentileFunction``) and RTree tables
(``SchemaVirtualTableModule/rtree(id:dimensions:auxiliary:coordinates:)``).
The ``SQLiteProfile/sqliteVector`` profile includes them. Admission is syntax
only: the engine must be compiled with `SQLITE_ENABLE_MATH_FUNCTIONS`,
`SQLITE_ENABLE_PERCENTILE` and `SQLITE_ENABLE_RTREE`, as Swift-SQLite's
vendored engine is.

```swift
import SQL

let value = Expression.column(QualifiedName("v"))
let summary = Select {
    AggregateCall.median(value)
    AggregateCall.percentile(.continuous, value, .bind(.real(0.9)))
    Expression.call(.sqrt, [.call(.pow, [value, .literal(.integer(2))])])
}.from(TableReference(QualifiedName("samples")))
let query = try summary.emit(profile: .engineExtensions)
precondition(query.sql == "SELECT median(\"v\"), percentile_cont(\"v\", ?1), sqrt(pow(\"v\", 2)) FROM \"samples\"")
precondition(query.bindings == [.real(0.9)])

let boxes = SchemaVirtualTable(QualifiedName("boxes"), using: .rtree(
    id: Identifier("id"),
    dimensions: [RTreeDimension(minimum: Identifier("min_x"), maximum: Identifier("max_x"))],
    auxiliary: [Identifier("label")]))
let schema = try boxes.emit(profile: .engineExtensions)
precondition(schema.sql == "CREATE VIRTUAL TABLE \"boxes\" USING rtree(\"id\", \"min_x\", \"max_x\", +\"label\")")
```
