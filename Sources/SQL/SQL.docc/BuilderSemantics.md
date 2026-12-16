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

`AllColumns()` in GROUP BY is a compile-time role error. A bare column in
ORDER BY must be made an ordering term with `asc()`, `desc()`, or an explicit
`OrderingTerm`. Insert one predicate into WHERE; use SQL methods for conjunction.

Custom authoring conformances can contribute concrete nodes. They execute
ordinary Swift code, and their memory usage and effects are not controlled
by syntax resource limits. Built-in contributions check collection size before
append; custom collections are checked at clause normalization.
