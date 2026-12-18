import SQL
import Testing

private struct BuilderDocuments: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
}

@Test(arguments: [false, true], [0, 2])
func realASTBuildersAgree(includeTitle: Bool, runtimeCount: Int) throws {
    let d = Table("documents", schema: BuilderDocuments()).aliased(as: "d")
    let values = Array([SQLValue.integer(3), .integer(8)].prefix(runtimeCount))

    let a = try listSelect {
        d.id
        if includeTitle {
            d.title.as("name")
        } else {
            Literal(.text("fallback")).as("name")
        }
        if includeTitle { Bind(.null) }
        Bind(.text("mixed")).as("bound")
        for value in values {
            Bind(value).adding(Literal(.integer(1))).as("adjusted")
        }
        Literal(.integer(9)).subtracting(
            Literal(.integer(4)).subtracting(Literal(.integer(1)))).as("nested")
    }.from(d)

    let b = Select {
        d.id
        if includeTitle {
            d.title.as("name")
        } else {
            Literal(.text("fallback")).as("name")
        }
        if includeTitle { Bind(.null) }
        Bind(.text("mixed")).as("bound")
        for value in values {
            Bind(value).adding(Literal(.integer(1))).as("adjusted")
        }
        Literal(.integer(9)).subtracting(
            Literal(.integer(4)).subtracting(Literal(.integer(1)))).as("nested")
    }.from(d)

    let c = try partialSelect {
        d.id
        if includeTitle {
            d.title.as("name")
        } else {
            Literal(.text("fallback")).as("name")
        }
        if includeTitle { Bind(.null) }
        Bind(.text("mixed")).as("bound")
        for value in values {
            Bind(value).adding(Literal(.integer(1))).as("adjusted")
        }
        Literal(.integer(9)).subtracting(
            Literal(.integer(4)).subtracting(Literal(.integer(1)))).as("nested")
    }.from(d)

    let renderedA = try a.emit()
    let renderedB = try b.emit()
    let renderedC = try c.emit()
    #expect(renderedA.sql.utf8.elementsEqual(renderedB.sql.utf8))
    #expect(renderedA.sql.utf8.elementsEqual(renderedC.sql.utf8))
    #expect(renderedA.bindings == renderedB.bindings)
    #expect(renderedA.bindings == renderedC.bindings)
    #expect(renderedA.bindings == (includeTitle ? [.null, .text("mixed")] : [.text("mixed")]) + values)

    for query in [a, b, c] {
        #expect(query.projection.count == 4 + (includeTitle ? 1 : 0) + runtimeCount)
        assertNestedSubtractionWasPreserved(query)
        guard case .expression(let first, alias: nil) = query.projection.first,
              case .column(let name) = first.syntax else {
            Issue.record("Expected the typed column as the first concrete projection")
            continue
        }
        #expect(name.parts == [Identifier("d"), Identifier("id")])
    }
}

private func assertNestedSubtractionWasPreserved(_ query: Select) {
    guard case .expression(let last, let alias) = query.projection.last,
          case .binary(let lhs, .subtract, let rhs) = last.syntax,
          case .literal(.integer(9)) = lhs.syntax,
          case .binary(let innerLHS, .subtract, let innerRHS) = rhs.syntax,
          case .literal(.integer(4)) = innerLHS.syntax,
          case .literal(.integer(1)) = innerRHS.syntax else {
        Issue.record("Expected 9 - (4 - 1) as distinct, ordered AST nodes")
        return
    }
    #expect(alias == Identifier("nested"))
}
