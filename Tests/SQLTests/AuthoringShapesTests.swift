import SQL
import Testing

// How applications write statements whose parts depend on run-time values.

private struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

private let d = Table("documents", schema: Documents())

private enum Sorting: CaseIterable { case newest, title, none }

@SQLBuilder private func summary() -> some ProjectionContent {
    d.id
    d.title
}

/// A named way to contribute nothing, for example in one case of a switch.
@SQLBuilder private func nothing() -> some ExpressionContent & ProjectionContent {}

@Test(arguments: [nil, "research"] as [String?])
func optionalBindingContributesOnlyWithAValue(label: String?) throws {
    let result = try Select {
        d.id
        if let label { Bind(.text(label)).as("label") }
    }.from(d).emit()
    if label == nil {
        #expect(result.sql == #"SELECT "documents"."id" FROM "documents""#)
        #expect(result.bindings.isEmpty)
    } else {
        #expect(result.sql == #"SELECT "documents"."id", ?1 AS "label" FROM "documents""#)
        #expect(result.bindings == [.text("research")])
    }
}

@Test(arguments: zip(0..<3, ["\"documents\".\"id\"", "\"documents\".\"title\" AS \"t\"", "*"]))
func elseIfChainPicksOneColumn(level: Int, column: String) throws {
    let query = Select {
        if level == 0 { d.id } else if level == 1 { d.title.as("t") } else { AllColumns() }
    }.from(d)
    #expect(try query.emit().sql == "SELECT \(column) FROM \"documents\"")
}

@Test(arguments: zip(Sorting.allCases, [
    #" GROUP BY "documents"."id" ORDER BY "documents"."id" DESC"#,
    #" GROUP BY "documents"."id", "documents"."title" ORDER BY "documents"."title" ASC, "documents"."id" ASC"#,
    #" GROUP BY "documents"."id" ORDER BY "documents"."id" ASC"#,
]))
private func switchWorksInEveryBuilderClause(sorting: Sorting, tail: String) throws {
    let query = Select {
        switch sorting {
        case .newest, .title: d.id
        case .none:
            d.id
            nothing()
        }
    }
    .from(d)
    .groupBy {
        d.id
        switch sorting {
        case .title: d.title
        case .newest, .none: nothing()
        }
    }
    .orderBy {
        switch sorting {
        case .newest: d.id.desc()
        case .title:
            d.title.asc()
            d.id.asc()
        case .none: d.id.asc()
        }
    }
    #expect(try query.emit().sql == #"SELECT "documents"."id" FROM "documents""# + tail)
}

@Test
func loopsNestFilterAndKeepTheirOrder() throws {
    let query = Select {
        for row in 0..<2 {
            for column in 0..<3 where column != 1 {
                Bind(.integer(Int64(row * 10 + column)))
            }
            if row == 1 { Literal(.text("end")) }
        }
    }
    let result = try query.emit()
    #expect(result.sql == "SELECT ?1, ?2, ?3, ?4, 'end'")
    #expect(result.bindings == [.integer(0), .integer(2), .integer(10), .integer(12)])
}

@Test
func contentCanBeNamedAndReused() throws {
    let result = try Select {
        summary()
        let upper = Expression.call(.upper, [d.title.sqlExpression])
        upper
        upper.as("again")
        if #available(macOS 15, iOS 18, *) { d.category }
    }.from(d).emit()
    #expect(result.sql == #"SELECT "documents"."id", "documents"."title", upper("documents"."title"), "#
        + #"upper("documents"."title") AS "again", "documents"."category" FROM "documents""#)
}

@Test
func contentThatEndsUpEmptyIsRefused() {
    #expect(throws: SQLError.emptyClause(.projection)) { try Select {}.from(d).emit() }
    #expect(throws: SQLError.emptyClause(.projection)) { try Select { nothing() }.from(d).emit() }
    #expect(throws: SQLError.emptyClause(.groupBy)) {
        try Select { d.id }.from(d).groupBy { for _ in 0..<0 { d.id } }.emit()
    }
}

@Test(arguments: [0, 1, 3])
func runtimeFiltersCombineIntoOnePredicate(count: Int) throws {
    let filters = [
        d.title.eq(Bind(.text("a"))), d.category.isNotNull(), d.id.greaterThan(Bind(.integer(5))),
    ].prefix(count)
    var query = Select { d.id }.from(d)
    if let first = filters.first {
        query = query.where(filters.dropFirst().reduce(first) { $0.and($1) })
    }
    if count == 3 { query = query.limit(Bind(.integer(10))) }
    let result = try query.emit()
    let expected: [Int: (String, [SQLValue])] = [
        0: ("", []),
        1: (#" WHERE ("documents"."title" = ?1)"#, [.text("a")]),
        3: (#" WHERE ((("documents"."title" = ?1) AND ("documents"."category" IS NOT NULL)) AND ("documents"."id" > ?2)) LIMIT ?3"#,
            [.text("a"), .integer(5), .integer(10)]),
    ]
    let (tail, bindings) = try #require(expected[count])
    #expect(result.sql == #"SELECT "documents"."id" FROM "documents""# + tail)
    #expect(result.bindings == bindings)
}

@Test
func reusedExpressionBindsEachOccurrence() throws {
    let recent = d.id.greaterThan(Bind(.integer(5)))
    let result = try Select { recent.as("recent") }.from(d).where(recent).emit()
    #expect(result.sql == #"SELECT ("documents"."id" > ?1) AS "recent" FROM "documents" WHERE ("documents"."id" > ?2)"#)
    #expect(result.bindings == [.integer(5), .integer(5)])
}
