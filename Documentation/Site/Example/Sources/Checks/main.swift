import SQL

func check(_ name: String, _ emit: () throws -> RenderedSQL) {
    do { print("\(name): \(try emit().sql)") }
    catch { print("\(name): \(error)") }
}

let price = Expression.column(QualifiedName("price"))
let cheap = Select { price }
    .from(TableReference(QualifiedName("items")))
    .where(price.lessThan(Bind(.integer(10))))

// A second WHERE doesn't quietly replace the first one.
check("two filters") {
    try cheap.where(price.greaterThan(Bind(.integer(5))))
        .emit()
}
// SQL has no literal for this number.
check("not a number") {
    try Select { Literal(.real(.nan)) }.emit()
}
// SQLite reads NULLS LAST from 3.30 on.
check("old SQLite") {
    let old = SQLiteProfile(version: SQLiteVersion(3, 29, 0))
    return try cheap.orderBy { price.asc(nulls: .last) }
        .emit(profile: old)
}
// You set how large a statement may get.
check("too many values") {
    try cheap.emit(limits: SQLLimits(bindings: 0))
}
check("fine") { try cheap.emit() }
