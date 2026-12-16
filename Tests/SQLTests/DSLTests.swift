import SQL
import Testing

private struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
    let name = Field<String>("actual.name")
}

@Test
func typedSchemaUsesKeyPathsAndExplicitSQLNames() throws {
    let documents = Table("documents", schema: Documents())
    let d = documents.aliased(as: "d")
    let id: ColumnRef<Int64> = d.id
    let category: ColumnRef<String?> = d.category
    let collidingName: ColumnRef<String> = d.column(\.name)

    #expect(id.name.parts.map(\.rawValue) == ["d", "id"])
    #expect(category.name.parts.map(\.rawValue) == ["d", "category"])
    #expect(collidingName.name.parts.map(\.rawValue) == ["d", "actual.name"])
    #expect(documents.id.name.parts.map(\.rawValue) == ["documents", "id"])

    let packed = try Select { id; category; collidingName }.from(d.reference).emit()
    let concrete = try Select([
        .expression(.column(QualifiedName([Identifier("d"), Identifier("id")])), alias: nil),
        .expression(.column(QualifiedName([Identifier("d"), Identifier("category")])), alias: nil),
        .expression(.column(QualifiedName([Identifier("d"), Identifier("actual.name")])), alias: nil),
    ]).from(TableReference(QualifiedName("documents"), alias: Identifier("d"))).emit()
    #expect(packed.sql.utf8.elementsEqual(concrete.sql.utf8))
    #expect(packed.bindings.isEmpty)
}

@Test(arguments: [false, true])
func heterogeneousBranchesAndRuntimeListsMatchConcreteAST(includeTitle: Bool) throws {
    let d = Table("documents", schema: Documents()).aliased(as: "d")
    let extra: [Expression] = [.bind(.integer(10)), .bind(.text("loop"))]
    let packed = Select {
        d.id
        if includeTitle {
            d.title
        } else {
            Literal(.text("fallback")).as("title")
        }
        if includeTitle {
            Literal(.null)
        }
        for expression in extra {
            expression
        }
    }.from(d.reference)

    var projection: [Selection] = [.expression(d.id.sqlExpression, alias: nil)]
    if includeTitle {
        projection.append(.expression(d.title.sqlExpression, alias: nil))
    } else {
        projection.append(.expression(.literal(.text("fallback")), alias: Identifier("title")))
    }
    if includeTitle { projection.append(.expression(.literal(.null), alias: nil)) }
    projection += extra.map { .expression($0, alias: nil) }
    let concrete = Select(projection).from(d.reference)

    let actual = try packed.emit()
    let expected = try concrete.emit()
    #expect(actual.sql.utf8.elementsEqual(expected.sql.utf8))
    #expect(exactBindings(actual.bindings, expected.bindings))
    #expect(actual.bindings.count == 2)
}

@Test(arguments: [false, true])
func groupAndOrderBuildersRetainRolesAndOrder(includeCategory: Bool) throws {
    let d = Table("documents", schema: Documents()).aliased(as: "d")
    let count = Expression.countAll()
    let packed = Select { d.title; count.as("n") }
        .from(d.reference)
        .groupBy {
            d.title
            if includeCategory { d.category }
        }
        .orderBy {
            count.desc(nulls: .last)
            for term in [d.title.asc()] { term }
        }

    var grouping = [d.title.sqlExpression]
    if includeCategory { grouping.append(d.category.sqlExpression) }
    let concrete = Select([
        .expression(d.title.sqlExpression, alias: nil),
        .expression(count, alias: Identifier("n")),
    ]).from(d.reference)
        .groupBy(grouping)
        .orderBy([
            OrderingTerm(.expression(count), direction: .descending, nulls: .last),
            OrderingTerm(.expression(d.title.sqlExpression), direction: .ascending),
        ])

    let actual = try packed.emit()
    let expected = try concrete.emit()
    #expect(actual.sql.utf8.elementsEqual(expected.sql.utf8))
    #expect(exactBindings(actual.bindings, expected.bindings))
}

@Test
func fluentExpressionsDoNotEvaluateSQLInSwift() throws {
    let value = Bind(.null)
    let query = Select {
        value.eq(Literal(.null))
        value.isNull()
        value.notIn([])
        Literal(.integer(9)).subtracting(
            Literal(.integer(4)).subtracting(Literal(.integer(1))))
    }
    let expected = Select([
        .expression(.binary(.bind(.null), .equal, .literal(.null)), alias: nil),
        .expression(.isNull(.bind(.null)), alias: nil),
        .expression(.inList(.bind(.null), [], negated: true), alias: nil),
        .expression(.binary(.literal(.integer(9)), .subtract,
                            .binary(.literal(.integer(4)), .subtract, .literal(.integer(1)))), alias: nil),
    ])
    let actual = try query.emit()
    let reference = try expected.emit()
    #expect(actual.sql.utf8.elementsEqual(reference.sql.utf8))
    #expect(exactBindings(actual.bindings, reference.bindings))
    #expect(actual.bindings.count == 3)
}

@Test
func wildcardIsProjectionContentAndQuotedAsOneComponent() throws {
    let query = Select { AllColumns(of: "a.b") }
    let expected = Select([.wildcard(table: Identifier("a.b"))])
    let actual = try query.from(TableReference(QualifiedName("data"), alias: Identifier("a.b"))).emit()
    let reference = try expected.from(TableReference(QualifiedName("data"), alias: Identifier("a.b"))).emit()
    #expect(actual.sql.utf8.elementsEqual(reference.sql.utf8))
    #expect(actual.sql.contains("\"a.b\".*"))
}

@Test
func builderRejectsTooManyNormalizedItems() throws {
    let query = Select {
        for _ in 0..<4_097 { Literal(.integer(1)) }
    }
    do {
        _ = try query.emit()
        Issue.record("Expected the construction item limit to reject the projection")
    } catch {
        guard case .limitExceeded(.clauseItems) = error else {
            Issue.record("Unexpected construction diagnostic")
            return
        }
    }
}

@Test
func copiedQueryAndRepeatedEmissionRetainBindings() throws {
    let original = Select { Bind(.text("\u{E9}")); Bind(.text("e\u{301}")) }
    let copy = original
    let first = try original.emit()
    let second = try copy.emit()
    #expect(first.sql.utf8.elementsEqual(second.sql.utf8))
    #expect(exactBindings(first.bindings, second.bindings))
    try #require(first.bindings.count == 2)
    #expect(!exactBindings([first.bindings[0]], [first.bindings[1]]))
}

@Test
func authoringClauseOverloadsPreserveConcreteNodes() throws {
    let d = Table("documents", schema: Documents()).aliased(as: "d")
    let count = Expression.countAll()
    let authored = Select { d.title; count.as("n") }
        .from(d)
        .where(Bind(.integer(1)))
        .groupBy { d.title }
        .having(Literal(.integer(1)))
        .limit(Bind(.integer(20)), offset: Bind(.integer(5)))
    let concrete = Select([
        .expression(d.title.sqlExpression, alias: nil),
        .expression(count, alias: Identifier("n")),
    ])
        .from(d.reference)
        .where(.bind(.integer(1)))
        .groupBy([d.title.sqlExpression])
        .having(.literal(.integer(1)))
        .limit(.bind(.integer(20)), offset: .bind(.integer(5)))
    let actual = try authored.emit()
    let expected = try concrete.emit()
    #expect(actual.sql.utf8.elementsEqual(expected.sql.utf8))
    #expect(exactBindings(actual.bindings, expected.bindings))
    #expect(exactBindings(actual.bindings, [.integer(1), .integer(20), .integer(5)]))

    let withoutOffset = try Select { Literal(.integer(1)) }.limit(Bind(.integer(2))).emit()
    #expect(exactBindings(withoutOffset.bindings, [.integer(2)]))
}

private func exactBindings(_ lhs: [SQLValue], _ rhs: [SQLValue]) -> Bool {
    guard lhs.count == rhs.count else { return false }
    return zip(lhs, rhs).allSatisfy { left, right in
        switch (left, right) {
        case (.null, .null): true
        case (.integer(let a), .integer(let b)): a == b
        case (.real(let a), .real(let b)): a.bitPattern == b.bitPattern
        case (.text(let a), .text(let b)): a.utf8.elementsEqual(b.utf8)
        case (.blob(let a), .blob(let b)): a == b
        default: false
        }
    }
}
