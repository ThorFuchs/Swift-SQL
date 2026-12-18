# Limits and diagnostics

Bound retained syntax and emitted output, and distinguish emitter errors from database errors.

Construction has hard ceilings of 128 expression and nested-query levels, 100,000 logical
nodes per statement and 4,096 items per normalized list. An expression rejected
during construction does not retain its rejected children.
Clause construction preserves the first diagnostic, and emission throws ``SQLError``.

| Emission limit | Default |
| --- | ---: |
| SQL UTF-8 bytes | 1,048,576 |
| Logical syntax node visits | 100,000 |
| Expression and nested-query depth | 128 |
| Parameter occurrences | 999 |
| Binding payload bytes | 16,777,216 |
| Items per bounded list | 4,096 |

NULL contributes zero binding bytes; integer and real each contribute eight;
text and blob contribute their byte lengths. Shared syntax and repeated data
are counted per occurrence. Negative limits or zero depth are invalid.
An embedded query adds one level between its enclosing expression and its
inner expressions; nested query nodes and expressions count toward the same
statement budgets. A derived FROM query also adds one nesting level and shares
the outer statement budgets.
Budget failures contain the limit kind, not identifier or value content.

```swift
import SQL

let query = Select { Bind(.integer(1)); Bind(.integer(1)) }
do {
    _ = try query.emit(limits: SQLLimits(bindings: 1))
    fatalError("Expected a binding occurrence limit")
} catch SQLError.limitExceeded(.bindings) {
    // The failed emission returns no partial SQL.
}
let duplicate = query.where(Literal(.integer(1))).where(Literal(.integer(0)))
precondition(duplicate.diagnostic == .duplicateClause(.where))
```

Other diagnostics cover qualification, NUL, empty clauses, joins, ordinals,
function arity, DISTINCT admissibility, non-finite reals and profile features.
Native resource limits may be lower. These checks are not a host-code sandbox,
execution timeout, database permission check, or result-set limit.
