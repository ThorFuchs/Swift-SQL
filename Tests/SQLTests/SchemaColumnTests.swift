import SQL
import Testing

private let name = QualifiedName("t")
private let now = SchemaDefault.expression(.keyword(.currentTimestamp))

private func add(_ column: SchemaColumn) -> SchemaAlter { SchemaAlter(name, operation: .addColumn(column)) }

@Test
func expressionDefaultsAndAutoincrementAreEmitted() throws {
    let table = SchemaTable(name, columns: [
        SchemaColumn(Identifier("id"), type: .integer, constraints: [.autoincrementPrimaryKey]),
        SchemaColumn(Identifier("made"), type: .text, defaultValue: now, constraints: [.notNull]),
    ])
    let result = try table.emit(profile: .f3b)
    #expect(result.sql == "CREATE TABLE \"t\" (\"id\" INTEGER PRIMARY KEY AUTOINCREMENT, \"made\" TEXT DEFAULT (CURRENT_TIMESTAMP) NOT NULL)")
    #expect(result.bindings.isEmpty)
}

@Test
func addColumnTakesTheWholeColumnDefinition() throws {
    let column = SchemaColumn(Identifier("n"), type: .integer, defaultValue: .literal(.integer(0)),
                              reference: SchemaReference(Identifier("p"), onDelete: .cascade),
                              check: SchemaCheck(.binary(.column(QualifiedName("n")), .greaterThan, .literal(.integer(-1)))), constraints: [.notNull])
    let result = try add(column).emit(profile: .f3b)
    #expect(result.sql == "ALTER TABLE \"t\" ADD COLUMN \"n\" INTEGER DEFAULT 0 REFERENCES \"p\" ON DELETE CASCADE CHECK ((\"n\" > -1)) NOT NULL")
    #expect(result.bindings.isEmpty)
    // Statement, table, operation, column, default, reference with an action, check with three nodes, constraint.
    #expect(try add(column).emit(profile: .f3b, limits: SQLLimits(nodes: 12)).bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try add(column).emit(profile: .f3b, limits: SQLLimits(nodes: 11)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaAlter)) { try add(column).emit(profile: .f3a) }
}

@Test
func schemaColumnsRefuseBindingsAndKeepTheFirstDiagnostic() {
    let bound = SchemaColumn(Identifier("n"), defaultValue: .expression(.bind(.integer(1))))
    #expect(throws: SQLError.schemaBindingForbidden) { try add(bound).emit(profile: .f3b) }
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaTable(name, columns: [bound]).emit(profile: .f3b) }

    let invalid = SchemaColumn(Identifier("n"), defaultValue: .expression(.caseExpression(arms: [])))
    #expect(invalid.diagnostic == .emptyCase && invalid.defaultValue == nil)
    #expect(add(invalid).diagnostic == .emptyCase)
    #expect(SchemaTable(name, columns: [invalid]).diagnostic == .emptyCase)

    let wide = SchemaColumn(Identifier("n"), constraints: Array(repeating: .notNull, count: SyntaxLimits.maximumClauseItems + 1))
    #expect(add(wide).diagnostic == .limitExceeded(.clauseItems))
    #expect(throws: SQLError.nulInIdentifier) { try add(SchemaColumn(Identifier("n\0"))).emit(profile: .f3b) }
}
