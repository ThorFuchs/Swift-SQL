import SQL
import Testing

@Test
func UTF8AndEscapedQuotesHaveExactOutputBudgets() throws {
    let query = Select {
        Expression.column(QualifiedName("\u{E9}\""))
        Literal(.text("\u{E9}'"))
        Literal(.blob([0, 255]))
    }
    let actual = try query.emit()
    var limits = SQLLimits.default
    limits.sqlBytes = actual.sql.utf8.count
    #expect(try query.emit(limits: limits) == actual)
    limits.sqlBytes -= 1
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try query.emit(limits: limits) }
}

@Test
func EveryBudgetChecksBoundaryAndOneBeyond() throws {
    let query = Select { Bind(.text("\u{E9}")) }
    var limits = SQLLimits(sqlBytes: 9, nodes: 3, depth: 1, bindings: 1, bindingBytes: 2, clauseItems: 1)
    #expect(try query.emit(limits: limits).sql == "SELECT ?1")
    let original = limits
    let boundaries: [(WritableKeyPath<SQLLimits, Int>, SQLLimitKind)] = [
        (\.sqlBytes, .sqlBytes), (\.nodes, .nodes), (\.bindings, .bindings),
        (\.bindingBytes, .bindingBytes), (\.clauseItems, .clauseItems),
    ]
    for (path, kind) in boundaries {
        limits = original
        limits[keyPath: path] -= 1
        #expect(throws: SQLError.limitExceeded(kind)) { try query.emit(limits: limits) }
    }
    let nested = Select { Literal(.integer(1)).unaryPlus() }
    #expect(throws: SQLError.limitExceeded(.depth)) { try nested.emit(limits: SQLLimits(depth: 1)) }
    #expect(try nested.emit(limits: SQLLimits(depth: 2)).sql == "SELECT (+ 1)")
}

@Test
func integerArithmeticLimitsNeverWrap() throws {
    let query = Select { Literal(.blob([0, 1, 2])); Bind(.integer(Int64.min)) }
    let maximum = SQLLimits(sqlBytes: .max, nodes: .max, depth: .max, bindings: .max, bindingBytes: .max, clauseItems: .max)
    #expect(try query.emit(limits: maximum).bindings == [.integer(Int64.min)])
    #expect(throws: SQLError.invalidLimits) { try query.emit(limits: SQLLimits(sqlBytes: -1)) }
    #expect(throws: SQLError.invalidLimits) { try query.emit(limits: SQLLimits(depth: 0)) }
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try Select { Literal(.blob([1])) }.emit(limits: SQLLimits(sqlBytes: 9)) }
    #expect(throws: SQLError.limitExceeded(.bindingBytes)) { try Select { Bind(.blob([1, 2])) }.emit(limits: SQLLimits(bindingBytes: 1)) }
}

@Test
func bindingOccurrenceCountAndPayloadAreBudgetedIndependently() throws {
    let query = Select { for _ in 0..<1_000 { Bind(.null) } }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit() }
    let actual = try query.emit(limits: SQLLimits(bindings: 1_000, bindingBytes: 0))
    #expect(actual.bindings.count == 1_000)
    #expect(actual.sql.hasSuffix("?999, ?1000"))
    let shared = Bind(.text("abcd"))
    let twice = Select { shared; shared }
    #expect(throws: SQLError.limitExceeded(.bindingBytes)) { try twice.emit(limits: SQLLimits(bindingBytes: 7)) }
    #expect(try twice.emit(limits: SQLLimits(bindingBytes: 8)).bindings == [.text("abcd"), .text("abcd")])
}

@Test
func recursiveConstructionIsBoundedBeforeTeardown() throws {
    var expression = Expression.literal(.integer(1))
    for _ in 1..<SyntaxLimits.maximumDepth { expression = .grouped(expression) }
    #expect(expression.depth == SyntaxLimits.maximumDepth)
    #expect(try Select { expression }.emit().sql.utf8.count == 8 + 2 * (SyntaxLimits.maximumDepth - 1))
    expression = .grouped(expression)
    if case .invalid(.limitExceeded(.depth)) = expression.syntax {} else { Issue.record("Expected construction depth diagnostic") }
    // Repeated wrapping cannot grow a retained invalid subtree or recurse on drop.
    for _ in 0..<50_000 { expression = .grouped(expression) }
    #expect(expression.depth == 1)
    #expect(expression.nodeCount == 1)
    #expect(throws: SQLError.limitExceeded(.depth)) { try Select { expression }.emit() }
}

@Test
func sharedSubexpressionsCountLogicalOccurrencesBeforeRetaining() {
    var expression = Expression.literal(.integer(1))
    for _ in 0..<20 { expression = .binary(expression, .add, expression) }
    if case .invalid(.limitExceeded(.nodes)) = expression.syntax {} else { Issue.record("Expected construction node diagnostic") }
    #expect(expression.nodeCount == 1)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try Select { expression }.emit() }
}

@Test
func emptyQuotedIdentifierIsDelegatedToNativeSchema() throws {
    // SQLite permits quoted empty identifiers. We preserve that spelling.
    #expect(try Select { Expression.column(QualifiedName("")) }.emit().sql == "SELECT \"\"")
}
