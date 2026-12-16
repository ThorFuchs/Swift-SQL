# Names, literals and bindings

Separate identifiers, fixed syntax literals and data supplied to execution.

``Identifier`` is one name component. A dot in that component is ordinary name
data. ``QualifiedName`` is an explicit sequence of components. F1 admits one to
three column components, one to two table components and one wildcard qualifier.
Double quotes in components are doubled. NUL is rejected during emission; empty
names and Unicode are preserved.

```swift
import SQL

let first = Expression.column(QualifiedName("a.b"))
let second = Expression.column(QualifiedName([Identifier("a"), Identifier("b")]))
let result = try Select { first; second; Bind(.text("O'Reilly")); Literal(.text("O'Reilly")) }.emit()
precondition(result.sql == "SELECT \"a.b\", \"a\".\"b\", ?1, 'O''Reilly'")
precondition(result.bindings == [.text("O'Reilly")])
```

## Value representation

``SQLValue`` distinguishes NULL, signed 64-bit INTEGER, Double REAL, TEXT and
BLOB bytes. Non-finite real values are not admitted by the F1 emitter.
Representation equality distinguishes integer and real, compares real bit
patterns, and compares text as exact UTF-8 bytes.

Use Bind for runtime data, including text containing NUL. Explicit text
literals escape single quotes but reject NUL. Blob literals use uppercase hex
digits. Numbered parameters are assigned per occurrence; equal values do not
share a slot.

```swift
import SQL

let a = SQLValue.text("\u{E9}")
let b = SQLValue.text("e\u{301}")
precondition(a != b)
let result = try Select { Bind(a); Bind(b); Bind(.text("a\u{0}b")); Literal(.blob([0, 255])) }.emit()
precondition(result.sql == "SELECT ?1, ?2, ?3, X'00FF'")
precondition(result.bindings == [a, b, .text("a\u{0}b")])
```

Identifier identity in Swift is not a claim about native SQLite name resolution.
Likewise, transport identity is not native comparison or collation.
