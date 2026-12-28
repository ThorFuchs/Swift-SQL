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
        (.binary(n, .remainder, half), .binaryOperator(.remainder)),
        (.binary(n, .shiftLeft, n), .binaryOperator(.shiftLeft)),
        (.binary(n, .shiftRight, .literal(.integer(64))), .binaryOperator(.shiftRight)),
        (.binary(n, .match, text), .binaryOperator(.match)),
        (.call(.typeOf, [text]), .function(.typeOf)),
        (.call(.absolute, [text]), .function(.absolute)),
        (.call(.round, [n, .literal(.integer(13))]), .function(.round)),
        (.call(.round, [n, n]), .function(.round)),
        (.call(.substring, [n, half]), .function(.substring)),
        (.call(.concat, [n, half]), .textConversion),
        (.call(.iif, [n, one, text]), .mixedTypes),
        (.cast(text, as: .integer), .cast(.integer)),
        (.cast(n, as: .numeric), .cast(.numeric)),
        (.cast(condition, as: .text), .textConversion),
        (.like(n, pattern: text, escape: .bind(.text("x"))), .likeEscape),
        (.like(n, pattern: text, escape: .bind(.text("%"))), .likeEscape),
        (.like(n, pattern: text, escape: n), .likeEscape),
        (.call(MathFunction.mod, [n, one]), .mathFunction(.mod)),
        (.call(MathFunction.log, [one, n]), .mathFunction(.log)),
        (AggregateCall.percentile(.percentile, n, .literal(.integer(101))).sqlExpression, .percentileFunction(.percentile)),
        (AggregateCall.percentile(.continuous, n, .bind(.real(0.5))).sqlExpression, .percentileFunction(.continuous)),
        (AggregateCall.percentile(.discrete, n, half).sqlExpression, .percentileFunction(.discrete)),
        (AggregateCall.groupConcat(n).sqlExpression, .textAggregateWithoutOrder),
        (AggregateCall.groupConcat(half).ordered(by: [WindowOrdering(n)]).sqlExpression, .textConversion),
        (.call(.date, []), .function(.date)),
        (.call(.date, [n, .bind(.text("start of month"))]), .function(.date)),
        (.call(.date, [n, .literal(.text("+1 month"))]), .function(.date)),
        (.call(.date, [n, .literal(.text("1'; day"))]), .function(.date)),
        (.call(.strftime, [.literal(.text("%f")), n]), .function(.strftime)),
        (.call(.strftime, [.literal(.text("%Y%")), n]), .function(.strftime)),
        (.call(.strftime, [text, n]), .function(.strftime)),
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
    #expect(SQLError.unsupportedInDuckDB(.binaryOperator(.match)).description
        == "The DuckDB rules do not admit the operator MATCH")
}

@Test
func duckDBWritesTheSameMeaning() throws {
    let lower = "'ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz')"
    let cases: [(Expression, String)] = [
        (.like(n, pattern: text, escape: .literal(.text("!")), negated: true),
         #"(translate("n", \#(lower) NOT LIKE translate(?1, \#(lower) ESCAPE '!')"#),
        (.binary(n, .remainder, text), #"(CAST(trunc("n") AS BIGINT) % nullif(CAST(trunc(?1) AS BIGINT), 0))"#),
        (.binary(n, .shiftRight, one), #"(CAST(trunc("n") AS BIGINT) >> 1)"#),
        (.binary(n, .is, text), #"("n" IS NOT DISTINCT FROM ?1)"#),
        (.binary(n, .isNot, text), #"("n" IS DISTINCT FROM ?1)"#),
        (.binary(.cast(n, as: .real), .divide, text), #"(CAST("n" AS DOUBLE) / nullif(?1, 0))"#),
        (.cast(n, as: .integer), #"CAST(trunc("n") AS BIGINT)"#),
        (.call(.trim, [n]), #"trim("n", ' ')"#),
        (.call(.trim, [n, text]), #"trim("n", ?1)"#),
        (.call(.round, [n, one]), #"round(CAST("n" AS DOUBLE), 1)"#),
        (.call(.iif, [n, text, n, text, text]), #"(CASE WHEN "n" THEN ?1 WHEN "n" THEN ?2 ELSE ?3 END)"#),
        (.call(.iif, [n, text]), #"(CASE WHEN "n" THEN ?1 END)"#),
        (.call(MathFunction.sqrt, [n]), #"nullif(sqrt("n"), CAST('nan' AS DOUBLE))"#),
        (AggregateCall.median(n).sqlExpression, #"quantile_cont("n", 0.5e0)"#),
        (AggregateCall.groupConcat(n).ordered(by: [WindowOrdering(n)]).sqlExpression, #"string_agg("n" ORDER BY "n" NULLS FIRST)"#),
    ]
    for (value, expected) in cases {
        #expect(try sql(value) == "SELECT " + expected)
    }
    // Wrong argument counts keep their own error.
    #expect(throws: SQLError.invalidFunctionArity(.lower)) { try sql(.call(.lower, [n, n])) }
    #expect(throws: SQLError.invalidDistinctFunction(.lower)) { try sql(.call(.lower, [n], distinct: true)) }
}

@Test
func duckDBReadsOnlyCheckedDateTexts() throws {
    let start = #"CAST(regexp_extract(CAST("n" AS VARCHAR), "#
        + #"'^[0-9]{4}-[0-9]{2}-[0-9]{2}([ T][0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?)?$') AS TIMESTAMP)"#
    #expect(try sql(.call(.date, [n])) == "SELECT strftime(\(start), '%Y-%m-%d')")
    #expect(try sql(.call(.unixEpoch, [n])) == "SELECT CAST(floor(epoch(\(start))) AS BIGINT)")
    #expect(try sql(.call(.strftime, [.literal(.text("%Y-%m")), n, .literal(.text("start of month")), .literal(.text("-1 day"))]))
        == "SELECT strftime((date_trunc('month', \(start)) + INTERVAL '-1 days'), '%Y-%m')")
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
