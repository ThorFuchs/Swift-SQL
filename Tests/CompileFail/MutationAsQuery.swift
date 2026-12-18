import SQL

let mutation = Insert(defaultValuesInto: QualifiedName("items"))
let _: RenderedSQL = try mutation.emit(profile: .f3a)
