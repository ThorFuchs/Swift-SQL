import SQL

let drop = SchemaDrop(.table, name: QualifiedName("items"))
let _: RenderedSQL = try drop.emit(profile: .f3b)
