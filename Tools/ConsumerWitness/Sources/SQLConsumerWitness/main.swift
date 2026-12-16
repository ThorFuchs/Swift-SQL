import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

// A real external SwiftPM consumer. No Foundation, native SQLite or C imports.
let d = Table("documents", schema: Documents()).aliased(as: "d")
let categories = ["research", "personal"]
let statement = Select {
    d.id
    d.title
    if categories.count > 1 { d.category.as("kind") }
    for value in categories { Bind(.text(value)) }
}
.from(d)
.where(d.category.eq(Bind(.text("research"))))
.orderBy { d.title.asc(nulls: .last); d.id.asc() }
.limit(Bind(.integer(20)))
let output = try statement.emit()
precondition(output.sql == "SELECT \"d\".\"id\", \"d\".\"title\", \"d\".\"category\" AS \"kind\", ?1, ?2 FROM \"documents\" AS \"d\" WHERE (\"d\".\"category\" = ?3) ORDER BY \"d\".\"title\" ASC NULLS LAST, \"d\".\"id\" ASC LIMIT ?4")
precondition(output.bindings == [.text("research"), .text("personal"), .text("research"), .integer(20)])
let values = try Select {
    Bind(.text("\u{E9}"))
    Bind(.text("e\u{301}"))
    Bind(.text("a\u{0}b"))
    Bind(.blob([0, 255]))
    Literal(.null).notIn([])
}.emit()
precondition(values.sql == "SELECT ?1, ?2, ?3, ?4, (NULL NOT IN ())")
precondition(values.bindings == [.text("\u{E9}"), .text("e\u{301}"), .text("a\u{0}b"), .blob([0, 255])])
precondition(values.bindings[0] != values.bindings[1])
let bitwise = try Select { Bind(.integer(6)).bitwiseAnd(Bind(.integer(3))) }.emit(profile: .f2a)
precondition(bitwise.sql == "SELECT (?1 & ?2)")
precondition(bitwise.bindings == [.integer(6), .integer(3)])
do {
    _ = try Select { Literal(.integer(1)).shiftedLeft(by: Literal(.integer(2))) }.emit()
    fatalError("Expected F1 profile rejection")
} catch SQLError.unsupportedFeature(.binaryBitwise) {}
let distinct = try Select { Bind(.null).isNotDistinctFrom(Bind(.null)) }.emit(profile: .f2a)
precondition(distinct.sql == "SELECT (?1 IS NOT DISTINCT FROM ?2)")
precondition(distinct.bindings == [.null, .null])
do {
    _ = try Select { Bind(.null).isDistinctFrom(Bind(.null)) }.emit()
    fatalError("Expected F1 distinct-comparison rejection")
} catch SQLError.unsupportedFeature(.distinctComparison) {}
var deep = Expression.literal(.integer(1))
for _ in 0..<50_000 { deep = .grouped(deep) }
do {
    _ = try Select { deep }.emit()
    fatalError("Expected depth rejection")
} catch SQLError.limitExceeded(.depth) {}
do {
    _ = try statement.emit(limits: SQLLimits(sqlBytes: 1))
    fatalError("Expected byte-budget rejection")
} catch SQLError.limitExceeded(.sqlBytes) {}
print("PASS SQLConsumerWitness: role builder, exact SQL/binds, depth and byte budgets")
