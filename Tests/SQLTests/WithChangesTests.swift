import SQL
import Testing

private func column(_ name: String, of table: String? = nil) -> Expression {
    .column(QualifiedName(([table, name].compactMap { $0 }).map { Identifier($0) }))
}

private let picked = CommonTableExpression(Identifier("picked"), columns: [Identifier("id")], body: .values(ValuesQuery([[.bind(.integer(7))]])))
private let ids = Query.select(Select([.expression(column("id"), alias: nil)]).from(TableReference(QualifiedName("picked"))))
private let prefix = "WITH \"picked\" (\"id\") AS (VALUES (?1)) "

@Test
func withPrecedesEveryChangeAndItsBindingsComeFirst() throws {
    let insert = Insert(into: QualifiedName("t"), query: ids).returning([.expression(.bind(.text("r")), alias: nil)]).with([picked])
    #expect(try insert.emit(profile: .f3a) == Insert(into: QualifiedName("t"), query: ids).with([picked]).returning([.expression(.bind(.text("r")), alias: nil)]).emit(profile: .f3a))
    #expect(try insert.emit(profile: .f3a).sql == prefix + "INSERT INTO \"t\" SELECT \"id\" FROM \"picked\" RETURNING ?2")
    #expect(try insert.emit(profile: .f3a).bindings == [.integer(7), .text("r")])

    let update = Update(QualifiedName("t"), assignments: [Assignment(Identifier("n"), value: .bind(.integer(1)))])
        .from(TableReference(QualifiedName("picked"))).where(column("id", of: "t").eq(column("id", of: "picked"))).with([picked])
    #expect(try update.emit(profile: .f3a).sql == prefix + "UPDATE \"t\" SET \"n\" = ?2 FROM \"picked\" WHERE (\"t\".\"id\" = \"picked\".\"id\")")
    #expect(try update.emit(profile: .f3a).bindings == [.integer(7), .integer(1)])

    let delete = Delete(from: QualifiedName("t")).where(.inSubquery(column("id"), ids)).with([picked])
    #expect(try delete.emit(profile: .f3a).sql == prefix + "DELETE FROM \"t\" WHERE (\"id\" IN (SELECT \"id\" FROM \"picked\"))")
}

@Test
func withBeforeChangesKeepsRecursionAndHints() throws {
    let hinted = CommonTableExpression(Identifier("picked"), materialization: .notMaterialized, body: ids)
    let sql = try Delete(from: QualifiedName("t")).with([hinted, picked], recursive: true).emit(profile: .f3a).sql
    #expect(sql == "WITH RECURSIVE \"picked\" AS NOT MATERIALIZED (SELECT \"id\" FROM \"picked\"), \"picked\" (\"id\") AS (VALUES (?1)) DELETE FROM \"t\"")
}

@Test
func withBeforeChangesDiagnosesAndSharesBudgets() throws {
    let delete = Delete(from: QualifiedName("t"))
    #expect(delete.with([]).diagnostic == .emptyCTEList)
    #expect(delete.with([picked]).with([picked]).diagnostic == .duplicateClause(.with))
    let bad = CommonTableExpression(Identifier("x"), columns: [], body: ids)
    let rejected = Insert(into: QualifiedName("t"), query: ids).with([bad])
    #expect(rejected.diagnostic == .emptyCTEColumns && rejected.withPrefix == nil)
    #expect(Update(QualifiedName("t"), assignments: []).with([]).diagnostic == .emptyClause(.assignments))
    #expect(delete.with(Array(repeating: picked, count: SyntaxLimits.maximumClauseItems + 1)).diagnostic == .limitExceeded(.clauseItems))
    let half = CommonTableExpression(Identifier("x"), body: .values(ValuesQuery(Array(repeating: Array(repeating: .literal(.null), count: 20), count: 2_400))))
    #expect(half.diagnostic == nil && delete.with([half]).diagnostic == nil)
    #expect(delete.with([half, half]).diagnostic == .limitExceeded(.nodes))

    // Statement, table, prefix, CTE, VALUES, row, value.
    let statement = delete.with([picked])
    #expect(try statement.emit(profile: .f3a, limits: SQLLimits(nodes: 7, depth: 2)).bindings == [.integer(7)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try statement.emit(profile: .f3a, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try statement.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.deleteStatement)) { try statement.emit(profile: .f2d) }
    #expect(!SQLiteProfile.f2d.admits(.withChanges) && SQLiteProfile.f3a.admits(.withChanges))
}
