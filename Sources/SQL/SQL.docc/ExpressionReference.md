# Expression reference

## FTS5 auxiliary functions

The F2D profile admits checked `bm25`, `highlight`, `snippet` and
`fts5_get_locale` calls through ``FTS5Function``. The first argument is a
quoted table identifier, not a string binding; SQLite determines the required
FTS context and provider availability. A bound MATCH argument is SQL data but
still has FTS5 query-language semantics.

```swift
import SQL

let call = Expression.fts5(.highlight, table: Identifier("docs_fts"),
                           arguments: [.literal(.integer(0)), .bind(.text("[")), .bind(.text("]"))])
let result = try Select { call }.emit(profile: .f2d)
precondition(result.sql == "SELECT highlight(\"docs_fts\", 0, ?1, ?2)")
precondition(result.bindings == [.text("["), .text("]")])
```

## JSON and JSONB calls

The experimental `.f2d` profile admits the checked ``JSONFunction`` conversion,
validation, extraction, constructor, mutation-as-expression and inspection signatures. Paths are ordinary structured
expressions; SQLite validates and interprets them at execution. The core does
not inspect JSON content, reinterpret a BLOB as JSONB or insert `json()` calls.
Consequently, a text argument containing JSON and the result of an explicit
`json()` call can be treated differently by SQLite constructors.

```swift
import SQL

let call = Expression.call(JSONFunction.extract, [.bind(.text("{\"a\":1}")), .bind(.text("$.a"))])
let result = try Select { call }.emit(profile: .f2d)
precondition(result.sql == "SELECT json_extract(?1, ?2)")
precondition(result.bindings == [.text("{\"a\":1}"), .text("$.a")])
```

Functions such as `json_set` and `jsonb_patch` return SQL values; the core does
not execute database mutations. SQLite applies path/value pairs in its native
order and determines whether a value has JSON provenance.

```swift
import SQL

let call = Expression.call(JSONFunction.set, [.bind(.text("{}")), .bind(.text("$.a")), .bind(.text("[1]"))])
let result = try Select { call }.emit(profile: .f2d)
precondition(result.sql == "SELECT json_set(?1, ?2, ?3)")
precondition(result.bindings == [.text("{}"), .text("$.a"), .text("[1]")])
```

Typed JSON aggregates cover text and JSONB array and object forms, including
supported FILTER, argument ordering and non-DISTINCT window use. SQLite handles
input value provenance, object labels, empty inputs and JSONB representation.

```swift
import SQL

let call = AggregateCall.jsonGroupArray(.column(QualifiedName("value")))
    .ordered(by: [WindowOrdering(.column(QualifiedName("position")))])
let result = try Select { call }.emit(profile: .f2d)
precondition(result.sql == "SELECT json_group_array(\"value\" ORDER BY \"position\")")
precondition(result.bindings.isEmpty)
```

## String aggregates

The F2C profile admits `group_concat(value)` with optional DISTINCT,
`group_concat(value, separator)` and `string_agg(value, separator)` as typed
``AggregateCall`` values. They can be projected, filtered or used over a
window. DISTINCT window aggregates are rejected. SQLite determines aggregate
input order unless an admitted ordering structure specifies it.

Use `ordered(by:)` to place structured ordering expressions inside an admitted
aggregate call. This form rejects `count(*)` and window calls, as SQLite does;
it can be combined with FILTER. Ordering expressions are not output ordinals.

```swift
import SQL

let call = AggregateCall.groupConcat(.column(QualifiedName("value")))
    .ordered(by: [WindowOrdering(.column(QualifiedName("position")), direction: .descending)])
let result = try Select { call }.emit(profile: .f2c)
precondition(result.sql == "SELECT group_concat(\"value\" ORDER BY \"position\" DESC)")
precondition(result.bindings.isEmpty)
```

```swift
import SQL

let call = AggregateCall.groupConcat(.column(QualifiedName("value")), separator: .bind(.text("|")))
let result = try Select { call }.emit(profile: .f2c)
precondition(result.sql == "SELECT group_concat(\"value\", ?1)")
precondition(result.bindings == [.text("|")])
```

## Inline windows

The F2C profile admits `row_number`, `rank`, `dense_rank`, `percent_rank`,
`cume_dist` and the typed
aggregate calls over inline partition and ordering expressions. SQLite determines
placement, peer and default-frame semantics; no implicit tie breaker is added.
DISTINCT window aggregates are rejected.
`Expression.ntile(_:over:)` accepts one structured bucket-count expression;
SQLite validates its value when executing the query.
``WindowValueCall`` provides the fixed one-, two- and three-argument forms of
`lag` and `lead`, plus `first_value`, `last_value` and `nth_value`. SQLite
determines offset, fallback, NULL and default-frame behavior. In particular,
`last_value` uses the current default frame, not necessarily the last row of
the entire partition.

```swift
import SQL

let previous = Expression.window(.lagDefault(.column(QualifiedName("value")), .bind(.integer(1)), .bind(.integer(0))),
                                 over: WindowSpec(orderBy: [WindowOrdering(.column(QualifiedName("id")))]))
let result = try Select { previous }.emit(profile: .f2c)
precondition(result.sql == "SELECT (lag(\"value\", ?1, ?2) OVER (ORDER BY \"id\"))")
precondition(result.bindings == [.integer(1), .integer(0)])
```

An explicit ``WindowFrame`` supports ROWS, RANGE and GROUPS; single and
BETWEEN boundaries; and all four EXCLUDE forms. Offsets remain SQL expressions;
SQLite validates their values and the ordering context. The builder rejects
structurally reversed endpoints and does not infer a frame or tie breaker.

```swift
import SQL

let frame = WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .currentRow)
let window = WindowSpec(orderBy: [WindowOrdering(.column(QualifiedName("id")))], frame: frame)
let result = try Select { AggregateCall(.sum, .column(QualifiedName("value"))).over(window) }.emit(profile: .f2c)
precondition(result.sql == "SELECT (sum(\"value\") OVER (ORDER BY \"id\" ROWS BETWEEN ?1 PRECEDING AND CURRENT ROW))")
precondition(result.bindings == [.integer(1)])
```

Named windows are declared using ``NamedWindow`` and `Select.windows(_:)`.
Pass an ``Identifier`` to `over:` to emit `OVER name`, or use
`WindowSpec(base:)` to emit a parenthesized derived window. SQLite checks name
resolution and inheritance restrictions; these two forms can behave differently
when the named window already contains a frame.

```swift
import SQL

let name = Identifier("w")
let query = Select { Expression.window(.rank, over: name) }
    .windows([NamedWindow(name, WindowSpec(orderBy: [WindowOrdering(.column(QualifiedName("value")))]))])
let result = try query.emit(profile: .f2c)
precondition(result.sql == "SELECT (rank() OVER \"w\") WINDOW \"w\" AS (ORDER BY \"value\")")
precondition(result.bindings.isEmpty)
```

```swift
import SQL

let spec = WindowSpec(partitionBy: [.column(QualifiedName("grp"))],
                      orderBy: [WindowOrdering(.column(QualifiedName("score")))])
let result = try Select { Expression.window(.rank, over: spec) }.emit(profile: .f2c)
precondition(result.sql == "SELECT (rank() OVER (PARTITION BY \"grp\" ORDER BY \"score\"))")
precondition(result.bindings.isEmpty)
```

## Aggregate FILTER

``AggregateCall`` restricts FILTER to the admitted aggregate role. The F2C
profile supports one-argument count, sum, total, avg, min and max with optional
DISTINCT, plus count(*). SQLite determines aggregate placement and NULL behavior.

```swift
import SQL

let predicate = Expression.column(QualifiedName("kind")).eq(Bind(.text("work")))
let result = try Select { AggregateCall.countAll().filter(predicate) }.emit(profile: .f2c)
precondition(result.sql == "SELECT (count(*) FILTER (WHERE (\"kind\" = ?1)))")
precondition(result.bindings == [.text("work")])
```

## Caller-described scalar functions

``RegisteredScalarFunction`` describes the name and argument counts of a
consumer-provided function. It does not install, discover or authorize a native
function. This form is limited to positional scalar calls; SQLite checks the
actual function and runtime argument limits.

```swift
import SQL

let function = RegisteredScalarFunction(Identifier("my_function"), minimumArguments: 1, maximumArguments: 1)
let result = try Select { Expression.call(function, [.bind(.integer(4))]) }.emit(profile: .f2a)
precondition(result.sql == "SELECT \"my_function\"(?1)")
precondition(result.bindings == [.integer(4)])
```

Use the admitted operator and function vocabulary without introducing new SQL semantics.

The methods on ``SQLExpressible`` return concrete ``Expression`` values.
Operations retain operand order and explicit grouping.

| Swift method | SQL |
| --- | --- |
| eq / notEquals | = / <> |
| lessThan / lessThanOrEqual | < / <= |
| greaterThan / greaterThanOrEqual | > / >= |
| is / isNot | IS / IS NOT |
| and / or / not | AND / OR / NOT |
| adding / subtracting | + / - |
| multiplied(by:) / divided(by:) / remainder(dividingBy:) | multiplication / division / remainder |
| concatenating | concatenation, double vertical bar |
| negated / unaryPlus / bitwiseNot | unary - / + / ~ |
| isNull / isNotNull | IS NULL / IS NOT NULL |
| in / notIn | IN / NOT IN |
| between(_:and:) / notBetween(_:and:) | BETWEEN / NOT BETWEEN |
| collated / grouped | COLLATE / explicit parentheses |

There is no Swift Boolean conversion of SQL predicates. SQL comparison with
NULL is not equivalent to Swift optional equality. Empty IN lists retain
SQLite semantics rather than being rewritten into constants.

The experimental `.f2a` profile additionally admits binary bitwise AND, OR,
left and right shifts, and explicit `IS DISTINCT FROM` comparisons.
SQLite determines numeric conversion and shift
semantics. The F1 baseline rejects these operators.

```swift
import SQL

let result = try Select { Bind(.integer(6)).bitwiseAnd(Bind(.integer(3))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 & ?2)")
precondition(result.bindings == [.integer(6), .integer(3)])
```

```swift
import SQL

let result = try Select { Bind(.null).isDistinctFrom(Bind(.integer(1))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 IS DISTINCT FROM ?2)")
precondition(result.bindings == [.null, .integer(1)])
```

```swift
import SQL

let col = Expression.column(QualifiedName("score"))
let condition = col.between(Bind(.integer(1)), and: Bind(.integer(10)))
    .and(col.isNotNull())
let result = try Select { col }.where(condition).emit()
precondition(result.sql == "SELECT \"score\" WHERE ((\"score\" BETWEEN ?1 AND ?2) AND (\"score\" IS NOT NULL))")
precondition(result.bindings == [.integer(1), .integer(10)])
```

`LIKE` and `NOT LIKE` accept a separate pattern and, optionally, an `ESCAPE`
expression. Binding a pattern keeps it out of SQL source, but `%` and `_`
still have SQLite pattern semantics. SQLite checks the escape and may use a
connection-provided LIKE implementation.

```swift
import SQL

let result = try Select { Bind(.text("a_b")).like(Bind(.text("a!_b")), escape: Bind(.text("!"))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 LIKE ?2 ESCAPE ?3)")
precondition(result.bindings == [.text("a_b"), .text("a!_b"), .text("!")])
```

`GLOB` uses SQLite's glob patterns and normally matches case sensitively. A
bound pattern still contains glob syntax, and the connection may override the
native implementation.

`REGEXP` and `NOT REGEXP` are syntax only: SQLite does not provide a default
REGEXP function. A connection must register a provider, whose pattern language
and behavior are separate from the syntax profile. Binding a pattern does not
make that provider's pattern language literal.

`MATCH` and `NOT MATCH` also require a suitable native provider and context.
An FTS5 query string has its own search language even when bound as data. In
the tested FTS5 context, table and column `MATCH` work, while `NOT MATCH`
raises a native contextual error.

```swift
import SQL

let table = Expression.column(QualifiedName("docs_fts"))
let result = try Select { Expression.column(QualifiedName("body")) }
    .from(TableReference(QualifiedName("docs_fts")))
    .where(table.matches(Bind(.text("apple"))))
    .emit(profile: .f2a)
precondition(result.sql == "SELECT \"body\" FROM \"docs_fts\" WHERE (\"docs_fts\" MATCH ?1)")
precondition(result.bindings == [.text("apple")])
```

```swift
import SQL

let result = try Select { Bind(.text("abc")).regexp(Bind(.text("^a"))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 REGEXP ?2)")
precondition(result.bindings == [.text("abc"), .text("^a")])
```

```swift
import SQL

let result = try Select { Bind(.text("abc")).glob(Bind(.text("a*"))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 GLOB ?2)")
precondition(result.bindings == [.text("abc"), .text("a*")])
```

Explicit F2A keyword expressions preserve their SQLite spelling. `TRUE` and
`FALSE` can resolve to columns when schema names shadow them; current-time
keywords are evaluated by SQLite rather than substituted by Swift.

```swift
import SQL

let result = try Select { Expression.keyword(.trueLiteral); Expression.keyword(.currentDate) }.emit(profile: .f2a)
precondition(result.sql == "SELECT TRUE, CURRENT_DATE")
precondition(result.bindings.isEmpty)
```

Use structured `CASE` for SQL branching. Swift `if` selects syntax instead;
SQLite evaluates CASE arms and decides which result is selected. Each arm
counts as one logical node in addition to its expressions, and the number of
arms is subject to the clause-item limit.

```swift
import SQL

let expression = Expression.caseExpression(arms: [CaseArm(Bind(.integer(1)), then: Literal(.text("yes")))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT (CASE WHEN ?1 THEN 'yes' END)")
precondition(result.bindings == [.integer(1)])
```

Explicit `CAST` uses a closed set of type names. SQLite applies its own
conversion and affinity rules; constructing the expression does not convert
the bound value in Swift.

```swift
import SQL

let result = try Select { Bind(.text("12.9")).cast(as: .integer) }.emit(profile: .f2a)
precondition(result.sql == "SELECT CAST(?1 AS INTEGER)")
precondition(result.bindings == [.text("12.9")])
```

SQLite's JSON extraction operators are distinct: `->` produces JSON text or
NULL, while `->>` produces an SQL value or NULL. The syntax profile does not
prove that a connection has JSON support, and the library does not implicitly
wrap values or reinterpret BLOBs as JSONB.

```swift
import SQL

let result = try Select { Bind(.text("{\"a\":1}")).jsonValue(at: Bind(.text("a"))) }.emit(profile: .f2a)
precondition(result.sql == "SELECT (?1 ->> ?2)")
precondition(result.bindings == [.text("{\"a\":1}"), .text("a")])
```

F2A row values are separate from scalar expressions. Compare equally sized
rows explicitly; they cannot be projected directly. Each row wrapper counts
as a logical node and adds one depth level, and SQLite defines NULL comparison
semantics.

```swift
import SQL

let lhs = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let rhs = RowValue([.bind(.integer(1)), .bind(.integer(3))])
let result = try Select { lhs.compared(.lessThan, to: rhs) }.emit(profile: .f2a)
precondition(result.sql == "SELECT ((?1, ?2) < (?3, ?4))")
precondition(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(3)])
```

Rows can also be checked against an explicit list of equally sized rows.
Empty lists are retained with SQLite's native semantics.

```swift
import SQL

let lhs = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let rhs = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let result = try Select { lhs.inRows([rhs]) }.emit(profile: .f2a)
precondition(result.sql == "SELECT ((?1, ?2) IN ((?3, ?4)))")
precondition(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(2)])
```

Row `BETWEEN` also requires equally sized value and bounds; order and
binding occurrences are preserved.

```swift
import SQL

let value = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let lower = RowValue([.bind(.integer(1)), .bind(.integer(1))])
let upper = RowValue([.bind(.integer(1)), .bind(.integer(3))])
let result = try Select { value.between(lower, and: upper) }.emit(profile: .f2a)
precondition(result.sql == "SELECT ((?1, ?2) BETWEEN (?3, ?4) AND (?5, ?6))")
precondition(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(1), .integer(1), .integer(3)])
```

## Functions

Construct a call through `Expression.call`. F1 admits this closed vocabulary:

| Function spelling | Arguments |
| --- | --- |
| count, sum, total, avg | 1 |
| min, max | 1 or more |
| length, lower, upper, abs, typeof, hex | 1 |
| coalesce | 2 or more |
| nullif | 2 |

DISTINCT is admitted only for count, sum, total, avg, min and max with exactly
one argument. COUNT(*) uses `Expression.countAll()`. The selected SQLite
engine determines the return type and contextual legality.

The explicit F2A profile additionally admits `ifnull` with two arguments,
`substr` with two or three, and `octet_length` with one. Their availability
and behavior depend on the actual SQLite runtime.

F2A also admits `instr`, `replace`, `trim`, `ltrim`, `rtrim`, `unicode`,
`unhex`, and `quote` with the checked arities in the signature ledger.
For example, `unhex` returns a native SQLite BLOB or NULL; it does not turn
its result into a Swift value during construction.

The variadic `char`, `format`, `concat`, and `concat_ws` forms have separate
minimum argument counts. SQLite determines formatting, NULL handling and its
own runtime argument limits.

F2A also admits `round`, `sign`, `iif`, and `if` with checked argument counts.
`iif` and `if` are SQL function calls evaluated by SQLite; they do not execute
Swift branching during query construction.

`likelihood`, `likely`, and `unlikely` express SQLite planner hints. For
`likelihood`, the second argument must be a nonnegative finite REAL literal
from 0.0 to 1.0. SQLite does not accept a bound probability or an integer
token for that role. The query builder rejects those forms before emission.

```swift
import SQL

let expression = Expression.call(.likelihood, [.bind(.integer(7)), .literal(.real(0.25))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT likelihood(?1, 0.25)")
precondition(result.bindings == [.integer(7)])
```

SQLite utility calls such as `random`, `zeroblob`, `changes` and
`sqlite_version` are also explicit F2A syntax. Their results can depend on
the connection, runtime build or nondeterministic state; admission does not
inspect or authorize a connection.

F2A also admits SQLite's `date`, `time`, `datetime`, `julianday`,
`unixepoch`, `strftime` and `timediff` calls with checked arities. Time values
and modifiers retain SQLite semantics. Calls using the current time depend on
the native runtime; no Swift temporal conversion occurs.

```swift
import SQL

let expression = Expression.call(.unixEpoch, [.bind(.text("1970-01-01"))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT unixepoch(?1)")
precondition(result.bindings == [.text("1970-01-01")])
```

```swift
import SQL

let expression = Expression.call(.zeroBlob, [.bind(.integer(2))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT zeroblob(?1)")
precondition(result.bindings == [.integer(2)])
```

```swift
import SQL

let expression = Expression.call(.iif, [.bind(.integer(1)), .bind(.text("yes")), .bind(.text("no"))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT iif(?1, ?2, ?3)")
precondition(result.bindings == [.integer(1), .text("yes"), .text("no")])
```

```swift
import SQL

let expression = Expression.call(.concat, [.bind(.text("a")), .literal(.null), .bind(.text("b"))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT concat(?1, NULL, ?2)")
precondition(result.bindings == [.text("a"), .text("b")])
```

```swift
import SQL

let expression = Expression.call(.unhex, [.bind(.text("4142"))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT unhex(?1)")
precondition(result.bindings == [.text("4142")])
```

```swift
import SQL

let expression = Expression.call(.substring, [.bind(.text("abcdef")), .literal(.integer(2)), .literal(.integer(3))])
let result = try Select { expression }.emit(profile: .f2a)
precondition(result.sql == "SELECT substr(?1, 2, 3)")
precondition(result.bindings == [.text("abcdef")])
```

```swift
import SQL

let f = Expression.call(.coalesce, [.bind(.null), .literal(.text("fallback"))])
let result = try Select { f; Expression.countAll() }.emit()
precondition(result.sql == "SELECT coalesce(?1, 'fallback'), count(*)")
precondition(result.bindings == [.null])
```

JSON, FTS, vector functions, CASE, subqueries and window syntax are outside F1.
