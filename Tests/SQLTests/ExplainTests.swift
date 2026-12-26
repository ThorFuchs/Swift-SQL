import SQL
import Testing

private let id = Expression.column(QualifiedName("id"))
private let seven = id.eq(Bind(.integer(7)))
private let values = ValuesQuery([[.bind(.integer(1))]])

@Test
func explainPrefixesEveryStatementWithoutChangingIt() throws {
    let table = QualifiedName("t")
    let select = Select([.expression(id, alias: nil)]).from(TableReference(table)).where(seven)
    let insert = Insert(into: table, values: values)
    let update = Update(table, assignments: [Assignment(Identifier("n"), value: .bind(.integer(1)))]).where(seven)
    let delete = Delete(from: table).where(seven).with([CommonTableExpression(Identifier("x"), body: .values(values))])
    let cases: [(ExplainedStatement, String, [SQLValue])] = [
        (.query(.select(select)), try select.emit(profile: .f3a).sql, try select.emit(profile: .f3a).bindings),
        (.query(.values(values)), try values.emit(profile: .f3a).sql, [.integer(1)]),
        (.insert(insert), try insert.emit(profile: .f3a).sql, [.integer(1)]),
        (.update(update), try update.emit(profile: .f3a).sql, [.integer(1), .integer(7)]),
        (.delete(delete), try delete.emit(profile: .f3a).sql, [.integer(1), .integer(7)]),
    ]
    for (statement, sql, bindings) in cases {
        let plan = try Explain(statement).emit(profile: .f3a)
        #expect(plan.sql == "EXPLAIN QUERY PLAN " + sql)
        #expect(plan.bindings == bindings)
        #expect(try Explain(statement, .program).emit(profile: .f3a).sql == "EXPLAIN " + sql)
    }
}

@Test
func explainSharesBudgetsAndDiagnostics() throws {
    let statement = Explain(.query(.values(values)))
    // Prefix, VALUES, row, value.
    #expect(try statement.emit(profile: .f2b, limits: SQLLimits(nodes: 4)).bindings == [.integer(1)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try statement.emit(profile: .f2b, limits: SQLLimits(nodes: 3)) }
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try statement.emit(profile: .f2b, limits: SQLLimits(sqlBytes: 18)) }
    #expect(throws: SQLError.unsupportedFeature(.explain)) { try statement.emit(profile: .f2a) }
    #expect(throws: SQLError.unsupportedFeature(.deleteStatement)) { try Explain(.delete(Delete(from: QualifiedName("t")))).emit(profile: .f2b) }
    let invalid = Explain(.insert(Insert(into: QualifiedName([]), values: values)))
    #expect(invalid.diagnostic == .invalidQualification(.table, components: 0))
    #expect(throws: SQLError.invalidQualification(.table, components: 0)) { try invalid.emit(profile: .f3a) }
}
