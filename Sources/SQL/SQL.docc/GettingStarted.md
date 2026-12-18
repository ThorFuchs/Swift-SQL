# Getting started

Construct a typed SELECT and emit its SQL and bindings.

## Install

Add Swift-SQL to a Swift tools 6.4 or newer package using the reviewed
repository revision, then depend on the `SQL` product. Import `SQL` in your
source file. F1 is experimental; pin a reviewed revision rather than assuming
semantic-version stability. The core itself has no database dependency.

## Your first query

A field descriptor gives a Swift property a declared SQL name and a Swift
value expectation. A table descriptor supplies the qualification.

```swift
import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

let d = Table("documents", schema: Documents()).aliased(as: "d")
let query = Select { d.id; d.title }
    .from(d)
    .where(d.category.eq(Bind(.text("research"))))
    .orderBy { d.title.asc(); d.id.asc() }
    .limit(Bind(.integer(20)))

let result = try query.emit()
precondition(result.sql == "SELECT \"d\".\"id\", \"d\".\"title\" FROM \"documents\" AS \"d\" WHERE (\"d\".\"category\" = ?1) ORDER BY \"d\".\"title\" ASC, \"d\".\"id\" ASC LIMIT ?2")
precondition(result.bindings == [.text("research"), .integer(20)])
```

Modifiers return new values. The query opens no connection and has no execution
authority. Do not interpolate the binding sequence back into SQL.

- Important: `Field<Value>` is an expectation, not a runtime schema proof.
  SQLite decides whether that column exists and how values compare.

When a field name overlaps a Table member (such as name or alias), use
`table.column(\.name)` to request the declared field explicitly.

See <doc:QueryConstruction> for joins and aggregates, and
<doc:DialectsAndExecution> for the execution boundary.
