import SQL

let _ = SchemaFTS5Table(QualifiedName("x"), columns: [SchemaFTS5Column(Identifier("c"))], module: "untrusted")
