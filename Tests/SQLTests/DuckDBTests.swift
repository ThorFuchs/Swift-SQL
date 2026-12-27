import SQL
import Testing

private let duck = DuckDBProfile.duckDB2
private let n = Expression.column(QualifiedName("n"))
private let one = Expression.literal(.integer(1))
private let text = Expression.bind(.text("a"))
private let half = Expression.literal(.real(0.5))
private let table = TableReference(QualifiedName("t"))

private func select(_ value: Expression) -> Select {
    Select([.expression(value, alias: nil)])
}

private func sql(_ value: Expression) throws -> String {
    try select(value).emit(profile: duck).sql
}

@Test
func duckDBSortsNullLikeSQLite() throws {
    let query = Select([.expression(n, alias: nil)]).from(table).orderBy([
        OrderingTerm(.expression(n)), OrderingTerm(.expression(n), direction: .ascending),
        OrderingTerm(.expression(n), direction: .descending),
        OrderingTerm(.expression(n), direction: .ascending, nulls: .last),
        OrderingTerm(.expression(n), direction: .descending, nulls: .first),
    ])
    #expect(try query.emit().sql
        == #"SELECT "n" FROM "t" ORDER BY "n", "n" ASC, "n" DESC, "n" ASC NULLS LAST, "n" DESC NULLS FIRST"#)
    #expect(try query.emit(profile: duck).sql
        == #"SELECT "n" FROM "t" ORDER BY "n" NULLS FIRST, "n" ASC NULLS FIRST, "n" DESC NULLS LAST, "n" ASC NULLS LAST, "n" DESC NULLS FIRST"#)
}

@Test
func duckDBDividesOnlyVisiblyRealNumbers() throws {
    #expect(try sql(.binary(half, .divide, n)) == #"SELECT (0.5e0 / nullif("n", 0))"#)
    #expect(try sql(.binary(.grouped(.binary(n, .multiply, .bind(.real(1)))), .divide, n)).hasSuffix(#"/ nullif("n", 0))"#))
    #expect(try sql(.binary(.call(.average, [n]), .divide, one)).hasSuffix("/ nullif(1, 0))"))
    #expect(throws: SQLError.unsupportedInDuckDB(.divisionWithoutReal)) { try sql(.binary(n, .divide, one)) }
    #expect(try select(.binary(half, .divide, n)).emit().sql == #"SELECT (0.5 / "n")"#)
}

@Test
func duckDBWritesCommaAsCrossJoinAndNamesValuesColumns() throws {
    let values = ValuesQuery([[one, text], [.literal(.null), text]])
    let query = Select([.wildcard(table: nil)]).from(table)
        .join(Join(.comma, table, constraint: .none))
        .join(.comma, values, as: Identifier("v"), constraint: .none)
    let output = try query.emit(profile: duck)
    #expect(output.sql
        == #"SELECT * FROM "t" CROSS JOIN "t" CROSS JOIN (VALUES (1, ?1), (NULL, ?2)) AS "v"("column1", "column2")"#)
    #expect(output.bindings == [.text("a"), .text("a")])

    let unnamed = WithSelect([CommonTableExpression(Identifier("v"), body: .values(values))], body: query)
    #expect(try unnamed.emit(profile: duck).sql.hasPrefix(#"WITH "v"("column1", "column2") AS (VALUES"#))
}

@Test
func duckDBRefusesIntersectAfterAnotherOperator() throws {
    let term = select(one)
    let first = CompoundSelect(term).appending(.intersect, term).appending(.intersect, term).appending(.union, term)
    #expect(try first.emit(profile: duck).sql == "SELECT 1 INTERSECT SELECT 1 INTERSECT SELECT 1 UNION SELECT 1")
    for operation in [CompoundOperator.union, .unionAll, .except] {
        #expect(throws: SQLError.unsupportedInDuckDB(.intersectAfterOtherOperator)) {
            try CompoundSelect(term).appending(operation, term).appending(.intersect, term).emit(profile: duck)
        }
    }
}

@Test
func duckDBRefusesMixedTypes() throws {
    let mixed: [Expression] = [
        .binary(one, .equal, text), .binary(.grouped(text), .isDistinctFrom, one), .binary(.bind(.blob([1])), .lessThan, text),
        .inList(n, [one, text], negated: false), .between(one, lower: text, upper: n, negated: false),
        .caseExpression(base: text, arms: [CaseArm(one, then: n)], otherwise: nil),
        .caseExpression(base: nil, arms: [CaseArm(n, then: one)], otherwise: text),
        .call(.coalesce, [n, one, text]), .call(.ifNull, [text, one]), .call(.nullIf, [.binary(n, .add, one), text]),
        .binary(.binary(text, .concatenate, n), .equal, one),
    ]
    for value in mixed {
        #expect(throws: SQLError.unsupportedInDuckDB(.mixedTypes)) { try sql(value) }
        _ = try select(value).emit(profile: .f2a)
    }
    #expect(throws: SQLError.unsupportedInDuckDB(.mixedTypes)) { try ValuesQuery([[one], [text]]).emit(profile: duck) }
    // NULL has no type, and a column's type is unknown here.
    #expect(try sql(.binary(n, .equal, text)) == #"SELECT ("n" = ?1)"#)
    #expect(try sql(.call(.coalesce, [.literal(.null), one, half])) == "SELECT coalesce(NULL, 1, 0.5e0)")
}

@Test
func duckDBRefusesOtherMeanings() throws {
    let condition = Expression.binary(n, .greaterThan, one)
    let cases: [(Expression, DuckDBRestriction)] = [
        (.inList(n, [], negated: false), .emptyList),
        (.binary(.grouped(condition), .concatenate, text), .textConversion),
        (.binary(text, .concatenate, half), .textConversion),
        (.binary(n, .remainder, one), .binaryOperator(.remainder)),
        (.binary(n, .shiftLeft, one), .binaryOperator(.shiftLeft)),
        (.binary(n, .is, one), .binaryOperator(.is)),
        (.call(.lower, [text]), .function(.lower)),
        (.call(.minimum, [n, one]), .function(.minimum)),
        (.call(.total, [n]), .function(.total)),
    ]
    for (value, restriction) in cases {
        #expect(throws: SQLError.unsupportedInDuckDB(restriction)) { try sql(value) }
        // A refused form is found at any depth.
        #expect(throws: SQLError.unsupportedInDuckDB(restriction)) {
            try Select([.expression(one, alias: nil)]).from(table).where(.unary(.not, .grouped(value))).emit(profile: duck)
        }
    }
    #expect(SQLError.unsupportedInDuckDB(.binaryOperator(.remainder)).description
        == "The DuckDB rules do not admit the operator %")
}

@Test
func duckDBKeepsBindingsAndLimits() throws {
    let query = Select([.expression(.literal(.real(1e20)), alias: nil), .expression(.literal(.real(2)), alias: nil)])
        .from(table).where(.binary(n, .equal, .bind(.real(1.5))))
    let output = try query.emit(profile: duck)
    #expect(output.sql == #"SELECT 1e+20, 2.0e0 FROM "t" WHERE ("n" = ?1)"#)
    #expect(output.bindings == [.real(1.5)])
    #expect(try Query.select(query).emit(profile: duck) == output)
    let size = output.sql.utf8.count
    #expect(try query.emit(profile: duck, limits: SQLLimits(sqlBytes: size)) == output)
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try query.emit(profile: duck, limits: SQLLimits(sqlBytes: size - 1)) }
}
