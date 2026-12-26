# Result builder semantics

Use ordinary Swift control flow to compose SQL syntax and keep grammar roles distinct.

``SQLBuilder`` collects heterogeneous Swift values in a parameter pack.
Conditional conformances admit content to the receiving clause. The concrete
syntax retains normalized lists, not the generic authoring structure.

| Role | Admitted content |
| --- | --- |
| ProjectionContent | Expressions, aliases, wildcards, compatible builder content |
| ExpressionContent | Expressions and compatible builder content |
| OrderingContent | Explicit ordering terms and compatible builder content |

The builder's if/else, optional if and for are host-language operations; they
do not emit SQL CASE or loops. Both branches of a conditional must satisfy the
receiving role even if only one is selected at runtime.

```swift
import SQL

let includeLabel = true
let numbers: [Int64] = [3, 5]
let result = try Select {
    Literal(.integer(1))
    if includeLabel { Literal(.text("label")).as("tag") }
    for number in numbers { Bind(.integer(number)) }
}.emit()
precondition(result.sql == "SELECT 1, 'label' AS \"tag\", ?1, ?2")
precondition(result.bindings == [.integer(3), .integer(5)])
```

`if let`, `else if`, `switch`, `for ... where`, `if #available` and local constants work in every
builder clause. Content can be named and reused with a function that carries `@SQLBuilder`. A
`switch` case can't be empty and can't `break`, so name the empty content once:

```swift
import SQL

enum Detail { case short, full }

@SQLBuilder func nothing() -> some ProjectionContent {}

@SQLBuilder func names() -> some ProjectionContent {
    Expression.column(QualifiedName("title"))
    Expression.column(QualifiedName("author"))
}

func books(_ detail: Detail) -> Select {
    Select {
        names()
        switch detail {
        case .short: nothing()
        case .full: Expression.column(QualifiedName("summary"))
        }
    }.from(TableReference(QualifiedName("books")))
}
let short = try books(.short).emit().sql
precondition(short == "SELECT \"title\", \"author\" FROM \"books\"")
let full = try books(.full).emit().sql
precondition(full == "SELECT \"title\", \"author\", \"summary\" FROM \"books\"")
```

A builder closure can't throw, `return` or take an array as an item. Compute throwing values
before it, and iterate over an array with `for`. For filters that are known only at run time,
combine the predicates with `and` and call `where` once.

`AllColumns()` in GROUP BY is a compile-time role error. A bare column in
ORDER BY must be made an ordering term with `asc()`, `desc()`, or an explicit
`OrderingTerm`. Insert one predicate into WHERE; use SQL methods for conjunction.

Custom authoring conformances can contribute concrete nodes. They execute
ordinary Swift code, and their memory usage and effects are not controlled
by syntax resource limits. Built-in contributions check collection size before
append; custom collections are checked at clause normalization.
