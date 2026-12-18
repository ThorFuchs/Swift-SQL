import SQL
import Testing

@Test
func rowBetweenValidatesWidthsAndTotalRetention() {
    let one = Expression.literal(.integer(1))
    let value = RowValue([one, one])
    let mismatch = value.between(value, and: RowValue([one, one, one]))
    if case .invalid(.mismatchedRowArity) = mismatch.syntax {} else { Issue.record("Expected row arity mismatch") }
    #expect(mismatch.nodeCount == 1)
    var shared = one
    for _ in 0..<15 { shared = .binary(shared, .add, shared) }
    let large = RowValue([shared, one])
    #expect(large.diagnostic == nil)
    let tooMany = value.between(large, and: large)
    if case .invalid(.limitExceeded(.nodes)) = tooMany.syntax {} else { Issue.record("Expected row BETWEEN occurrence limit") }
    #expect(tooMany.nodeCount == 1)
    #expect(tooMany.depth == 1)
    var deep = one
    for _ in 1..<(SyntaxLimits.maximumDepth - 1) { deep = .grouped(deep) }
    let tooDeep = value.between(RowValue([deep, one]), and: value)
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else { Issue.record("Expected row BETWEEN depth limit") }
    #expect(tooDeep.nodeCount == 1)
}

@Test
func rowMembershipValidatesWidthsAndTotalRetention() {
    let one = Expression.literal(.integer(1))
    let lhs = RowValue([one, one])
    let mismatch = lhs.inRows([RowValue([one, one, one])])
    if case .invalid(.mismatchedRowArity) = mismatch.syntax {} else { Issue.record("Expected row arity mismatch") }
    #expect(mismatch.nodeCount == 1)
    let oversized = lhs.inRows(Array(repeating: lhs, count: SyntaxLimits.maximumClauseItems + 1))
    if case .invalid(.limitExceeded(.clauseItems)) = oversized.syntax {} else { Issue.record("Expected row list limit") }
    #expect(oversized.nodeCount == 1)
    var shared = one
    for _ in 0..<15 { shared = .binary(shared, .add, shared) }
    let large = RowValue([shared, one])
    #expect(large.diagnostic == nil)
    let tooMany = lhs.inRows([large, large])
    if case .invalid(.limitExceeded(.nodes)) = tooMany.syntax {} else { Issue.record("Expected row list occurrence limit") }
    #expect(tooMany.nodeCount == 1)
    #expect(tooMany.depth == 1)
}

@Test
func rowConstructionAndComparisonBoundRetention() {
    let one = Expression.literal(.integer(1))
    let invalid = Expression.column(QualifiedName([]))
    let short = RowValue([one])
    #expect(short.diagnostic == .invalidRowArity)
    #expect(short.elements.isEmpty)
    let rejected = RowValue([one, invalid])
    #expect(rejected.diagnostic == .invalidQualification(.column, components: 0))
    #expect(rejected.elements.isEmpty)
    let lhs = RowValue([one, one])
    let rhs = RowValue([one, one, one])
    let mismatch = lhs.compared(.equal, to: rhs)
    if case .invalid(.mismatchedRowArity) = mismatch.syntax {} else { Issue.record("Expected row arity mismatch") }
    #expect(mismatch.nodeCount == 1)
    let oversized = RowValue(Array(repeating: one, count: SyntaxLimits.maximumClauseItems + 1))
    #expect(oversized.diagnostic == .limitExceeded(.clauseItems))
    #expect(oversized.elements.isEmpty)
    var shared = one
    for _ in 0..<15 { shared = .binary(shared, .add, shared) }
    let validRow = RowValue([shared, one])
    #expect(validRow.diagnostic == nil)
    let tooMany = validRow.compared(.equal, to: validRow)
    if case .invalid(.limitExceeded(.nodes)) = tooMany.syntax {} else { Issue.record("Expected row occurrence limit") }
    #expect(tooMany.nodeCount == 1)
    #expect(tooMany.depth == 1)
    var deep = one
    for _ in 1..<(SyntaxLimits.maximumDepth - 1) { deep = .grouped(deep) }
    let deepRow = RowValue([deep, one])
    #expect(deepRow.diagnostic == nil)
    let tooDeep = deepRow.compared(.equal, to: lhs)
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else { Issue.record("Expected row depth limit") }
    #expect(tooDeep.nodeCount == 1)
}

@Test
func castConstructionRejectsInvalidAndOverdeepChildren() {
    let invalid = Expression.column(QualifiedName([]))
    let rejected = Expression.cast(invalid, as: .integer)
    if case .invalid(.invalidQualification(.column, components: 0)) = rejected.syntax {} else {
        Issue.record("Expected the invalid CAST operand diagnostic")
    }
    #expect(rejected.nodeCount == 1)
    #expect(rejected.depth == 1)
    var deep = Expression.literal(.integer(1))
    for _ in 1..<SyntaxLimits.maximumDepth { deep = .grouped(deep) }
    let tooDeep = Expression.cast(deep, as: .text)
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else {
        Issue.record("Expected CAST construction depth diagnostic")
    }
    #expect(tooDeep.nodeCount == 1)
}

@Test
func caseConstructionBoundsArmsAndRejectsInvalidChildren() {
    let one = Expression.literal(.integer(1))
    let invalid = Expression.column(QualifiedName([]))
    let empty = Expression.caseExpression(arms: [])
    if case .invalid(.emptyCase) = empty.syntax {} else { Issue.record("Expected empty CASE diagnostic") }
    let rejected = Expression.caseExpression(arms: [CaseArm(one, then: invalid)])
    if case .invalid(.invalidQualification(.column, components: 0)) = rejected.syntax {} else {
        Issue.record("Expected the invalid result diagnostic")
    }
    #expect(rejected.nodeCount == 1)
    #expect(rejected.depth == 1)
    let arm = CaseArm(one, then: one)
    let maximum = Array(repeating: arm, count: SyntaxLimits.maximumClauseItems)
    let valid = Expression.caseExpression(arms: maximum)
    #expect(valid.nodeCount == 1 + 3 * SyntaxLimits.maximumClauseItems)
    let oversized = Expression.caseExpression(arms: maximum + [arm])
    if case .invalid(.limitExceeded(.clauseItems)) = oversized.syntax {} else {
        Issue.record("Expected CASE arm limit diagnostic")
    }
    #expect(oversized.nodeCount == 1)
    var deep = one
    for _ in 1..<SyntaxLimits.maximumDepth { deep = .grouped(deep) }
    let tooDeep = Expression.caseExpression(arms: [CaseArm(deep, then: one)])
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else {
        Issue.record("Expected CASE depth diagnostic")
    }
    #expect(tooDeep.nodeCount == 1)
    var shared = one
    for _ in 0..<15 { shared = .binary(shared, .add, shared) }
    let tooMany = Expression.caseExpression(arms: [CaseArm(shared, then: shared)])
    if case .invalid(.limitExceeded(.nodes)) = tooMany.syntax {} else {
        Issue.record("Expected CASE logical occurrence limit diagnostic")
    }
    #expect(tooMany.nodeCount == 1)
    #expect(tooMany.depth == 1)
}

@Test
func globConstructionBoundsAndRejectsInvalidChildren() {
    let value = Expression.literal(.text("a"))
    let invalid = Expression.column(QualifiedName([]))
    let rejected = Expression.glob(value, pattern: invalid)
    if case .invalid(.invalidQualification(.column, components: 0)) = rejected.syntax {} else {
        Issue.record("Expected the invalid pattern diagnostic")
    }
    #expect(rejected.nodeCount == 1)
    #expect(rejected.depth == 1)
    let shared = Expression.glob(value, pattern: value)
    #expect(shared.nodeCount == 3)
    #expect(shared.depth == 2)
    var deep = value
    for _ in 1..<SyntaxLimits.maximumDepth { deep = .grouped(deep) }
    let tooDeep = Expression.glob(value, pattern: deep)
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else {
        Issue.record("Expected the GLOB construction depth diagnostic")
    }
    #expect(tooDeep.nodeCount == 1)
}

@Test
func likeConstructionBoundsAndRejectsInvalidChildren() {
    let value = Expression.literal(.text("a"))
    let invalid = Expression.column(QualifiedName([]))
    let rejected = Expression.like(value, pattern: value, escape: invalid)
    if case .invalid(.invalidQualification(.column, components: 0)) = rejected.syntax {} else {
        Issue.record("Expected the invalid ESCAPE diagnostic")
    }
    #expect(rejected.nodeCount == 1)
    #expect(rejected.depth == 1)
    let shared = Expression.like(value, pattern: value, escape: value)
    #expect(shared.nodeCount == 4)
    #expect(shared.depth == 2)
    var deep = value
    for _ in 1..<SyntaxLimits.maximumDepth { deep = .grouped(deep) }
    let tooDeep = Expression.like(value, pattern: deep)
    if case .invalid(.limitExceeded(.depth)) = tooDeep.syntax {} else {
        Issue.record("Expected the LIKE construction depth diagnostic")
    }
    #expect(tooDeep.nodeCount == 1)
}

@Test
func inListConstructionCountsTheRightHandListSeparately() throws {
    let one = Expression.literal(.integer(1))
    let maximum = Array(repeating: one, count: SyntaxLimits.maximumClauseItems)
    let admitted = Expression.inList(one, maximum)
    #expect(admitted.nodeCount == SyntaxLimits.maximumClauseItems + 2)
    let query = Select([.expression(admitted, alias: nil)])
    #expect(query.diagnostic == nil)
    #expect(try query.emit().sql.hasSuffix("1, 1))"))

    let rejected = Expression.inList(one, maximum + [one])
    if case .invalid(.limitExceeded(.clauseItems)) = rejected.syntax {} else {
        Issue.record("Expected one-past-the-list-boundary rejection")
    }
    #expect(rejected.nodeCount == 1)
    #expect(rejected.depth == 1)
}

@Test
func functionArgumentsRetainTheirOwnConstructionBound() {
    let one = Expression.literal(.integer(1))
    let maximum = Array(repeating: one, count: SyntaxLimits.maximumClauseItems)
    let admitted = Expression.call(.coalesce, maximum)
    #expect(admitted.nodeCount == SyntaxLimits.maximumClauseItems + 1)
    // This checks retained syntax, not the native engine's configured argument limit.
    let rejected = Expression.call(.coalesce, maximum + [one])
    if case .invalid(.limitExceeded(.clauseItems)) = rejected.syntax {} else {
        Issue.record("Expected one-past-the-function-list-boundary rejection")
    }
    #expect(rejected.nodeCount == 1)
}

@Test(arguments: [0, 4, 5_000])
func invalidColumnQualificationDoesNotRetainTheName(componentCount: Int) {
    let name = QualifiedName(Array(repeating: Identifier("component"), count: componentCount))
    let expression = Expression.column(name)
    if case .invalid(.invalidQualification(.column, components: componentCount)) = expression.syntax {} else {
        Issue.record("Expected an invalid leaf instead of the incoming qualified-name array")
    }
    #expect(expression.nodeCount == 1)
    #expect(expression.depth == 1)
    let query = Select([.expression(expression, alias: nil)])
    #expect(query.diagnostic == .invalidQualification(.column, components: componentCount))
    #expect(query.projection.isEmpty)
}

@Test(arguments: [0, 3, 5_000])
func invalidTableQualificationIsRejectedBeforeRetention(componentCount: Int) {
    let table = TableReference(QualifiedName(Array(repeating: Identifier("component"), count: componentCount)))
    let base = Select([.expression(.literal(.integer(1)), alias: nil)])
    let from = base.from(table)
    #expect(from.diagnostic == .invalidQualification(.table, components: componentCount))
    #expect(from.source == nil)
    let joined = base.join(Join(.cross, table, constraint: .none))
    #expect(joined.diagnostic == .invalidQualification(.table, components: componentCount))
    #expect(joined.joins.isEmpty)
}

@Test
func validQualificationBoundariesPreserveEveryComponent() throws {
    let name = QualifiedName([Identifier("schema"), Identifier("table"), Identifier("column")])
    let query = Select([.expression(.column(name), alias: nil)])
        .from(TableReference(QualifiedName([Identifier("schema"), Identifier("table")])))
    #expect(try query.emit().sql == "SELECT \"schema\".\"table\".\"column\" FROM \"schema\".\"table\"")
}

@Test
func wholeStatementConstructionIncludesEveryProjectionOccurrence() throws {
    let boundary = statementWithHeadroom(0)
    #expect(boundary.diagnostic == nil)
    #expect(try boundary.emit().bindings.isEmpty)

    let oneTooMany = Select([.expression(expressionWithNodes(SyntaxLimits.maximumNodes - 1), alias: nil)])
    #expect(oneTooMany.diagnostic == .limitExceeded(.nodes))
    #expect(oneTooMany.projection.isEmpty)

    let shared = expressionWithNodes(65_535)
    let twice = Select([.expression(shared, alias: nil), .expression(shared, alias: nil)])
    #expect(twice.diagnostic == .limitExceeded(.nodes))
    #expect(twice.projection.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try twice.emit() }
}

@Test
func everyAdditionalClauseUsesTheRemainingStatementBudget() {
    let one = Expression.literal(.integer(1))
    let table = TableReference(QualifiedName("items"))
    let full = statementWithHeadroom(0)
    let from = full.from(table)
    let predicate = full.where(one)
    let grouped = full.groupBy([one])
    let having = full.having(one)
    let ordered = full.orderBy([OrderingTerm(.ordinal(1))])
    let limited = full.limit(one)
    let joined = statementWithHeadroom(1).join(Join(.cross, table, constraint: .none))
    for rejected in [from, predicate, grouped, having, ordered, limited, joined] {
        #expect(rejected.diagnostic == .limitExceeded(.nodes))
    }
    #expect(from.source == nil)
    #expect(predicate.predicate == nil)
    #expect(grouped.grouping == nil)
    #expect(having.havingPredicate == nil)
    #expect(ordered.ordering == nil)
    #expect(limited.rowLimit == nil)
    #expect(joined.joins.isEmpty)
    #expect(full.distinct().diagnostic == nil)
    #expect(statementWithHeadroom(1).from(table).diagnostic == nil)
    #expect(statementWithHeadroom(1).where(one).diagnostic == nil)
    #expect(statementWithHeadroom(1).groupBy([one]).diagnostic == nil)
    #expect(statementWithHeadroom(1).having(one).diagnostic == nil)
    #expect(statementWithHeadroom(1).orderBy([OrderingTerm(.ordinal(1))]).diagnostic == nil)
    #expect(statementWithHeadroom(1).limit(one).diagnostic == nil)
}

@Test
func nestedClauseInputsAreRejectedAsAWholeBeforeRetention() {
    let one = Expression.literal(.integer(1))
    let table = TableReference(QualifiedName("items"))
    let withOn = statementWithHeadroom(2).join(Join(.inner, table, constraint: .on(one)))
    #expect(withOn.diagnostic == .limitExceeded(.nodes))
    #expect(withOn.joins.isEmpty)
    let withOffset = statementWithHeadroom(1).limit(one, offset: one)
    #expect(withOffset.diagnostic == .limitExceeded(.nodes))
    #expect(withOffset.rowLimit == nil)
    let withOrderExpression = statementWithHeadroom(1).orderBy([OrderingTerm(.expression(one))])
    #expect(withOrderExpression.diagnostic == .limitExceeded(.nodes))
    #expect(withOrderExpression.ordering == nil)
    let withGroup = statementWithHeadroom(1).groupBy([one, one])
    #expect(withGroup.diagnostic == .limitExceeded(.nodes))
    #expect(withGroup.grouping == nil)
    #expect(statementWithHeadroom(3).join(Join(.inner, table, constraint: .on(one))).diagnostic == nil)
    #expect(statementWithHeadroom(2).limit(one, offset: one).diagnostic == nil)
    #expect(statementWithHeadroom(2).orderBy([OrderingTerm(.expression(one))]).diagnostic == nil)
    #expect(statementWithHeadroom(2).groupBy([one, one]).diagnostic == nil)
}

@Test
func constructionAndEmissionUseTheSameStatementNodeUnits() throws {
    let one = Expression.literal(.integer(1))
    let table = TableReference(QualifiedName("items"))
    let query = Select([.expression(one, alias: nil)]) // 1 statement + 1 selection + 1 expression
        .from(table) // +1 table
        .join(Join(.inner, table, constraint: .on(one))) // +1 join +1 table +1 expression
        .where(one) // +1 expression
        .groupBy([one, one]) // +2 expressions
        .having(one) // +1 expression
        .orderBy([OrderingTerm(.expression(one)), OrderingTerm(.ordinal(1))]) // +2 terms +1 expression
        .limit(one, offset: one) // +2 expressions
        .distinct() // no additional node
    #expect(query.diagnostic == nil)
    #expect(try query.emit(limits: SQLLimits(nodes: 16)).sql.hasSuffix("LIMIT 1 OFFSET 1"))
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(limits: SQLLimits(nodes: 15)) }
}

@Test
func firstConstructionErrorStopsSubsequentRetention() {
    let one = Expression.literal(.integer(1))
    let initial = Select([.expression(one, alias: nil)]).where(one).where(one)
    let oversized = Array(repeating: one, count: SyntaxLimits.maximumClauseItems + 1)
    let invalidTable = TableReference(QualifiedName(Array(repeating: Identifier("x"), count: 5_000)))
    let final = initial
        .from(invalidTable)
        .join(Join(.cross, invalidTable, constraint: .none))
        .where(one)
        .groupBy(oversized)
        .having(one)
        .orderBy(oversized.map { OrderingTerm(.expression($0)) })
        .limit(one, offset: one)
        .distinct()
    #expect(final.diagnostic == .duplicateClause(.where))
    #expect(final.projection.count == 1)
    #expect(final.source == nil)
    #expect(final.joins.isEmpty)
    #expect(final.grouping == nil)
    #expect(final.havingPredicate == nil)
    #expect(final.ordering == nil)
    #expect(final.rowLimit == nil)
    #expect(!final.isDistinct)
    #expect(throws: SQLError.duplicateClause(.where)) { try final.emit() }
}

@Test
func nestedInvalidOperandsPreserveFirstErrorWithoutRetainingChildren() {
    let first = Expression.column(QualifiedName([]))
    let second = Expression.column(QualifiedName(Array(repeating: Identifier("private"), count: 4)))
    let tree = Expression.binary(first, .add, second)
    var wrapped = tree
    for _ in 0..<10_000 { wrapped = .grouped(wrapped) }
    #expect(wrapped.depth == 1)
    #expect(wrapped.nodeCount == 1)
    if case .invalid(.invalidQualification(.column, components: 0)) = wrapped.syntax {} else {
        Issue.record("Expected the first invalid operand's diagnostic")
    }
    let query = Select([.expression(wrapped, alias: nil)])
    #expect(query.projection.isEmpty)
    #expect(throws: SQLError.invalidQualification(.column, components: 0)) { try query.emit() }
}

// Reuses balanced child values to create large logical occurrence counts with
// shallow physical storage. This exercises DAG accounting, not an allocation benchmark.
private func expressionWithNodes(_ count: Int) -> Expression {
    if count == 1 { return .literal(.integer(1)) }
    if count.isMultiple(of: 2) { return .unary(.plus, expressionWithNodes(count - 1)) }
    let child = expressionWithNodes((count - 1) / 2)
    return .binary(child, .add, child)
}

private func statementWithHeadroom(_ count: Int) -> Select {
    Select([.expression(expressionWithNodes(SyntaxLimits.maximumNodes - 2 - count), alias: nil)])
}
