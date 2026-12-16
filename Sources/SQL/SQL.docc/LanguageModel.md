# Language model

Distinguish the host language, normalized SQL syntax and database engine.

The authoring DSL is Swift syntax. Expressions are not evaluated against
records in Swift. The compiler builds concrete values of type ``Select`` and
``Expression``; the emitter traverses those values to produce ``RenderedSQL``.
There is no separate runtime compiler or SQL parser in F1.

| Layer | Responsibility |
| --- | --- |
| Swift authoring | Generics, property names, host control flow and grammar roles |
| Concrete syntax | Explicit SQL structure and bounded recursive values |
| Profile and emission | Token spelling, SQL clause order, parameters and budgets |
| Consumer | Prepare, bind, authorize, execute, transaction and result handling |

SQL remains authoritative for NULL, collation, affinity, precedence,
aggregate semantics and ordering. The DSL performs no relational rewrites.
Multiple Swift programs can construct the same syntax tree; exact reconstruction
of Swift source from SQL is not a requirement.

## Concrete syntax without the DSL

```swift
import SQL

let tree = Select([
    .expression(.column(QualifiedName("a")), alias: nil)
]).from(TableReference(QualifiedName("t")))
    .where(.binary(.column(QualifiedName("a")), .equal, .bind(.integer(7))))
let authoring = Select { Expression.column(QualifiedName("a")) }
    .from(TableReference(QualifiedName("t")))
    .where(Expression.column(QualifiedName("a")).eq(Bind(.integer(7))))
let a = try tree.emit()
let b = try authoring.emit()
precondition(a.sql == b.sql && a.bindings == b.bindings)
```

Successful emission admits the profile's syntactic subset; it does not promise
native preparation or matching results across engines. If Foundation is
imported too, use `SQL.Expression` to avoid its unrelated Expression type.
