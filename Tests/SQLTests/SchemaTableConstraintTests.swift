import SQL
import Testing

private func key(_ names: String...) -> [SchemaKeyColumn] { names.map { SchemaKeyColumn(Identifier($0)) } }

private func table(_ constraints: [SchemaTableConstraint], withoutRowID: Bool = false, strict: Bool = false) -> SchemaTable {
    SchemaTable(QualifiedName("t"), columns: [SchemaColumn(Identifier("a"), type: .integer), SchemaColumn(Identifier("b"), type: .any)],
                constraints: constraints, withoutRowID: withoutRowID, strict: strict)
}

private let prefix = "CREATE TABLE \"t\" (\"a\" INTEGER, \"b\" ANY"

@Test
func tableKeysPreserveOrderNamesAndDirections() throws {
    let statement = table([
        .primaryKey(key("b", "a")),
        .unique([SchemaKeyColumn(Identifier("a"), direction: .descending), SchemaKeyColumn(Identifier("b"), collation: Identifier("NOCASE"), direction: .ascending)], name: Identifier("pair")),
    ])
    let result = try statement.emit(profile: .f3b)
    #expect(result.sql == prefix + ", PRIMARY KEY (\"b\", \"a\"), CONSTRAINT \"pair\" UNIQUE (\"a\" DESC, \"b\" COLLATE \"NOCASE\" ASC))")
    #expect(result.bindings.isEmpty)
}

@Test
func tableForeignKeysEmitActionsAndDeferral() throws {
    let full = SchemaForeignKey([Identifier("a"), Identifier("b")], references: Identifier("p"), columns: [Identifier("x"), Identifier("y")],
                                onDelete: .cascade, onUpdate: .restrict, initiallyDeferred: true)
    let implicit = SchemaForeignKey([Identifier("a")], references: Identifier("p"))
    let result = try table([.foreignKey(full, name: Identifier("parent")), .foreignKey(implicit)]).emit(profile: .f3b)
    #expect(result.sql == prefix + ", CONSTRAINT \"parent\" FOREIGN KEY (\"a\", \"b\") REFERENCES \"p\" (\"x\", \"y\") ON DELETE CASCADE ON UPDATE RESTRICT DEFERRABLE INITIALLY DEFERRED, FOREIGN KEY (\"a\") REFERENCES \"p\")")
}

@Test
func tableChecksRejectBindings() throws {
    let condition = Expression.binary(.column(QualifiedName("a")), .lessThan, .column(QualifiedName("b")))
    let result = try table([.check(SchemaCheck(condition, name: Identifier("ordered"))), .check(SchemaCheck(condition))]).emit(profile: .f3b)
    #expect(result.sql == prefix + ", CONSTRAINT \"ordered\" CHECK ((\"a\" < \"b\")), CHECK ((\"a\" < \"b\")))")
    let bound = SchemaCheck(.binary(.column(QualifiedName("a")), .lessThan, .bind(.integer(1))))
    #expect(throws: SQLError.schemaBindingForbidden) { try table([.check(bound)]).emit(profile: .f3b) }
}

@Test
func tableOptionsFollowTheDefinition() throws {
    #expect(try table([], withoutRowID: true).emit(profile: .f3b).sql == prefix + ") WITHOUT ROWID")
    #expect(try table([], strict: true).emit(profile: .f3b).sql == prefix + ") STRICT")
    #expect(try table([.primaryKey(key("a"))], withoutRowID: true, strict: true).emit(profile: .f3b).sql == prefix + ", PRIMARY KEY (\"a\")) WITHOUT ROWID, STRICT")
}

@Test
func malformedTableConstraintsKeepTheFirstDiagnostic() {
    let a = Identifier("a")
    let cases: [(SchemaTableConstraint, SQLError)] = [
        (.primaryKey([]), .emptyClause(.keyColumns)),
        (.unique([]), .emptyClause(.keyColumns)),
        (.foreignKey(SchemaForeignKey([], references: a)), .emptyClause(.keyColumns)),
        (.foreignKey(SchemaForeignKey([a], references: a, columns: [])), .emptyClause(.keyColumns)),
        (.foreignKey(SchemaForeignKey([a], references: a, columns: [a, a])), .mismatchedForeignKeyWidth),
        (.unique(Array(repeating: SchemaKeyColumn(a), count: SyntaxLimits.maximumClauseItems + 1)), .limitExceeded(.clauseItems)),
        (.check(SchemaCheck(.caseExpression(arms: []))), .emptyCase),
    ]
    for (constraint, error) in cases {
        let statement = table([constraint, .primaryKey([])], strict: true)
        #expect(statement.diagnostic == error)
        #expect(statement.columns.isEmpty && statement.constraints.isEmpty && !statement.strict)
        #expect(throws: error) { try statement.emit(profile: .f3b) }
    }
    let tooMany = table(Array(repeating: .primaryKey(key("a")), count: SyntaxLimits.maximumClauseItems + 1))
    #expect(tooMany.diagnostic == .limitExceeded(.clauseItems))
    let wide = SchemaTableConstraint.unique(Array(repeating: SchemaKeyColumn(a), count: SyntaxLimits.maximumClauseItems))
    #expect(table(Array(repeating: wide, count: 25)).diagnostic == .limitExceeded(.nodes))
}

@Test
func tableConstraintsShareEmissionBudgets() throws {
    let foreignKey = SchemaForeignKey([Identifier("a")], references: Identifier("p"), columns: [Identifier("x")], onDelete: .cascade, onUpdate: .cascade, initiallyDeferred: true)
    let statement = table([.primaryKey(key("a", "b")), .foreignKey(foreignKey)], withoutRowID: true, strict: true)
    // Statement, name, two columns, a key with two columns, a foreign key with five parts, two options.
    #expect(try statement.emit(profile: .f3b, limits: SQLLimits(nodes: 15)).bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try statement.emit(profile: .f3b, limits: SQLLimits(nodes: 14)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try table([.primaryKey(key("a", "b", "a"))]).emit(profile: .f3b, limits: SQLLimits(clauseItems: 2)) }
    #expect(throws: SQLError.nulInIdentifier) { try table([.primaryKey(key("a\0"))]).emit(profile: .f3b) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateTable)) { try statement.emit(profile: .f3a) }
    #expect(!SQLiteProfile.f3a.admits(.schemaTableConstraints) && !SQLiteProfile.f3a.admits(.schemaTableOptions))
}
