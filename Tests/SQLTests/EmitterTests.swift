import SQL
import Testing

@Test
func sqliteVectorScanSourcesPreserveNamesBindingsAndProfile() throws {
    let id = Expression.column(QualifiedName([Identifier("v"), Identifier("id")]))
    let distance = Expression.column(QualifiedName([Identifier("v"), Identifier("distance")]))
    let scan = SQLiteVectorScan(.full, table: Identifier("doc's"), column: Identifier("emb"), query: .bind(.blob([0, 0, 128, 63])), count: .bind(.integer(2)))
    let query = Select { id; distance }.from(scan, as: Identifier("v")).orderBy([OrderingTerm(.expression(distance))])
    let result = try query.emit(profile: .sqliteVector)
    #expect(result.sql == "SELECT \"v\".\"id\", \"v\".\"distance\" FROM vector_full_scan('doc''s', 'emb', ?1, ?2) AS \"v\" ORDER BY \"v\".\"distance\"")
    #expect(result.bindings == [.blob([0, 0, 128, 63]), .integer(2)])
    #expect(throws: SQLError.unsupportedFeature(.sqliteVectorScan)) { try query.emit(profile: .f3c) }

    let docID = Expression.column(QualifiedName([Identifier("d"), Identifier("id")]))
    let stream = SQLiteVectorScan(.quantized, table: Identifier("docs"), column: Identifier("emb"), query: .bind(.text("[1,0]")))
    let joined = Select { docID }.from(TableReference(QualifiedName("docs"), alias: Identifier("d")))
        .join(.inner, stream, as: Identifier("v"), constraint: .on(docID.eq(id)))
    #expect(try joined.emit(profile: .sqliteVector).sql == "SELECT \"d\".\"id\" FROM \"docs\" AS \"d\" INNER JOIN vector_quantize_scan('docs', 'emb', ?1) AS \"v\" ON (\"d\".\"id\" = \"v\".\"id\")")
    #expect(throws: SQLError.unsupportedFeature(.sqliteVectorScan)) { try joined.emit(profile: .f3c) }

    #expect(throws: SQLError.nulInIdentifier) { try Select { id }.from(SQLiteVectorScan(.full, table: Identifier("a\0"), column: Identifier("emb"), query: .bind(.null)), as: Identifier("v")).emit(profile: .sqliteVector) }
    #expect(throws: SQLError.duplicateClause(.from)) { try Select { id }.from(scan, as: Identifier("v")).from(scan, as: Identifier("w")).emit(profile: .sqliteVector) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .sqliteVector, limits: SQLLimits(bindings: 1)) }
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try query.emit(profile: .sqliteVector, limits: SQLLimits(sqlBytes: result.sql.utf8.count - 1)) }
}

@Test
func schemaVirtualTableFTS5PreservesRolesOptionsAndBudgets() throws {
    let columns = [FTS5Column(Identifier("title")), FTS5Column(Identifier("note\"s"), unindexed: true)]
    let options = FTS5TableOptions(
        tokenizer: .porter(.unicode61(removeDiacritics: .complete, tokenCharacters: "-'")),
        prefixLengths: [2, 3],
        content: .external(Identifier("src'x"), rowid: Identifier("id")),
        columnSize: false, detail: .columns, locale: true, tokenData: false
    )
    let table = SchemaVirtualTable(QualifiedName([Identifier("main"), Identifier("docs")]), using: .fts5(columns: columns, options: options), ifNotExists: true)
    let result = try table.emit(profile: .f3c)
    #expect(result.sql == "CREATE VIRTUAL TABLE IF NOT EXISTS \"main\".\"docs\" USING fts5(\"title\", \"note\"\"s\" UNINDEXED, tokenize = 'porter unicode61 remove_diacritics 2 tokenchars ''-''''''', prefix = '2 3', content = 'src''x', content_rowid = 'id', columnsize = 0, detail = columns, locale = 1, tokendata = 0)")
    #expect(result.bindings.isEmpty)
    // One node each for the statement, the name, two columns and eight options.
    #expect(throws: Never.self) { try table.emit(profile: .f3c, limits: SQLLimits(nodes: 12)) }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3c, limits: SQLLimits(nodes: 11)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try table.emit(profile: .f3c, limits: SQLLimits(clauseItems: 9)) }
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try table.emit(profile: .f3c, limits: SQLLimits(sqlBytes: result.sql.utf8.count - 1)) }
    #expect(try table.emit(profile: .f3c, limits: SQLLimits(sqlBytes: result.sql.utf8.count)).sql == result.sql)
    #expect(throws: SQLError.unsupportedFeature(.schemaVirtualTableFTS5)) { try table.emit(profile: .f3b) }

    let contentless = SchemaVirtualTable(QualifiedName("c"), using: .fts5(columns: [FTS5Column(Identifier("a"))], options: FTS5TableOptions(
        tokenizer: .trigram(caseSensitive: false, removeDiacritics: true), content: .contentless(delete: true, unindexedStorage: false))))
    #expect(try contentless.emit(profile: .f3c).sql == "CREATE VIRTUAL TABLE \"c\" USING fts5(\"a\", tokenize = 'trigram case_sensitive 0 remove_diacritics 1', content = '', contentless_delete = 1, contentless_unindexed = 0)")
    let plain = SchemaVirtualTable(QualifiedName("p"), using: .fts5(columns: [FTS5Column(Identifier("a"))]))
    #expect(try plain.emit(profile: .f3c).sql == "CREATE VIRTUAL TABLE \"p\" USING fts5(\"a\")")
    let ascii = SchemaVirtualTable(QualifiedName("p"), using: .fts5(columns: [FTS5Column(Identifier("a"))], options: FTS5TableOptions(tokenizer: .ascii(separators: "."))))
    #expect(try ascii.emit(profile: .f3c).sql == "CREATE VIRTUAL TABLE \"p\" USING fts5(\"a\", tokenize = 'ascii separators ''.''')")

    let one = [FTS5Column(Identifier("a"))]
    #expect(throws: SQLError.invalidQualification(.schemaObject, components: 3)) { try SchemaVirtualTable(QualifiedName([Identifier("a"), Identifier("b"), Identifier("c")]), using: .fts5(columns: one)).emit(profile: .f3c) }
    #expect(throws: SQLError.emptyClause(.moduleArguments)) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: [])).emit(profile: .f3c) }
    for invalid in [
        FTS5TableOptions(prefixLengths: [0]), FTS5TableOptions(prefixLengths: [1000]), FTS5TableOptions(prefixLengths: Array(repeating: 2, count: 32)),
        FTS5TableOptions(tokenizer: .unicode61(tokenCharacters: "")), FTS5TableOptions(tokenizer: .ascii(separators: "")),
        FTS5TableOptions(tokenizer: .porter(.porter(.ascii()))), FTS5TableOptions(tokenizer: .porter(.trigram())),
    ] {
        #expect(throws: SQLError.invalidFTS5Option) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: one, options: invalid)).emit(profile: .f3c) }
    }
    #expect(throws: Never.self) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: one, options: FTS5TableOptions(prefixLengths: Array(repeating: 999, count: 31)))).emit(profile: .f3c) }
    #expect(throws: SQLError.nulInIdentifier) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: [FTS5Column(Identifier("a\0b"))])).emit(profile: .f3c) }
    #expect(throws: SQLError.nulInIdentifier) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: one, options: FTS5TableOptions(content: .external(Identifier("a\0"))))).emit(profile: .f3c) }
    #expect(throws: SQLError.nulInTextLiteral) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: one, options: FTS5TableOptions(tokenizer: .ascii(tokenCharacters: "a\0")))).emit(profile: .f3c) }
    let quotes = String(repeating: "'", count: 600)
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try SchemaVirtualTable(QualifiedName("t"), using: .fts5(columns: one, options: FTS5TableOptions(tokenizer: .unicode61(tokenCharacters: quotes)))).emit(profile: .f3c, limits: SQLLimits(sqlBytes: 1_000)) }
}

@Test
func schemaAlterPreservesRolesAndBudgets() throws {
    let table = QualifiedName([Identifier("main"), Identifier("items")])
    let rename = SchemaAlter(table, operation: .renameColumn(from: Identifier("old"), to: Identifier("new")))
    let result = try rename.emit(profile: .f3b, limits: SQLLimits(nodes: 3))
    #expect(result.sql == "ALTER TABLE \"main\".\"items\" RENAME COLUMN \"old\" TO \"new\"")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try rename.emit(profile: .f3b, limits: SQLLimits(nodes: 2)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaAlter)) { try rename.emit(profile: .f3a) }
    #expect(throws: SQLError.invalidQualification(.schemaObject, components: 0)) { try SchemaAlter(QualifiedName([]), operation: .dropColumn(Identifier("x"))).emit(profile: .f3b) }
    #expect(throws: SQLError.nulInIdentifier) { try SchemaAlter(table, operation: .renameTable(Identifier("bad\0name"))).emit(profile: .f3b) }
    #expect(try SchemaAlter(QualifiedName("t"), operation: .dropColumn(Identifier("x"))).emit(profile: .f3b).sql == "ALTER TABLE \"t\" DROP COLUMN \"x\"")
}

@Test
func schemaIndexRejectsBindingsAndPreservesBudgets() throws {
    let term = SchemaIndexTerm(.column(QualifiedName("name")), collation: Identifier("NOCASE"), direction: .descending)
    let predicate = SchemaIndexPredicate(.binary(.column(QualifiedName("n")), .greaterThan, .literal(.integer(0))))
    let index = SchemaIndex(QualifiedName([Identifier("main"), Identifier("idx")]), on: Identifier("people"), terms: [term], predicate: predicate, unique: true, ifNotExists: true)
    let result = try index.emit(profile: .f3b, limits: SQLLimits(nodes: 9, depth: 2))
    #expect(result.sql == "CREATE UNIQUE INDEX IF NOT EXISTS \"main\".\"idx\" ON \"people\" (\"name\" COLLATE \"NOCASE\" DESC) WHERE (\"n\" > 0)")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try index.emit(profile: .f3b, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try index.emit(profile: .f3b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateIndex)) { try index.emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.indexTerms)) { try SchemaIndex(QualifiedName("i"), on: Identifier("t"), terms: []).emit(profile: .f3b) }
    let badTerm = SchemaIndexTerm(.bind(.integer(1)))
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaIndex(QualifiedName("i"), on: Identifier("t"), terms: [badTerm]).emit(profile: .f3b) }
    let badPredicate = SchemaIndexPredicate(.binary(.column(QualifiedName("n")), .greaterThan, .bind(.integer(1))))
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaIndex(QualifiedName("i"), on: Identifier("t"), terms: [term], predicate: badPredicate).emit(profile: .f3b) }
}

@Test
func schemaGeneratedColumnsRejectBindingsAndPreserveBudgets() throws {
    let expression = Expression.binary(.column(QualifiedName("n")), .multiply, .literal(.integer(2)))
    let generated = SchemaGenerated(expression, storage: .stored)
    let table = SchemaTable(QualifiedName("items"), columns: [SchemaColumn(Identifier("n"), type: .integer), SchemaColumn(Identifier("doubled"), type: .integer, generated: generated)])
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 8, depth: 2))
    #expect(result.sql == "CREATE TABLE \"items\" (\"n\" INTEGER, \"doubled\" INTEGER GENERATED ALWAYS AS ((\"n\" * 2)) STORED)")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 7)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try table.emit(profile: .f3b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateTable)) { try table.emit(profile: .f3a) }
    let bad = SchemaGenerated(.binary(.column(QualifiedName("n")), .multiply, .bind(.integer(2))), storage: .virtual)
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaTable(QualifiedName("t"), columns: [SchemaColumn(Identifier("n")), SchemaColumn(Identifier("g"), generated: bad)]).emit(profile: .f3b) }
}

@Test
func schemaColumnCheckRejectsBindingsAndPreservesBudgets() throws {
    let condition = Expression.binary(.column(QualifiedName("n")), .greaterThan, .literal(.integer(0)))
    let check = SchemaCheck(condition, name: Identifier("positive"))
    let table = SchemaTable(QualifiedName("items"), columns: [SchemaColumn(Identifier("n"), type: .integer, check: check)])
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 7, depth: 2))
    #expect(result.sql == "CREATE TABLE \"items\" (\"n\" INTEGER CONSTRAINT \"positive\" CHECK ((\"n\" > 0)))")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try table.emit(profile: .f3b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateTable)) { try table.emit(profile: .f3a) }
    let bad = SchemaCheck(.binary(.column(QualifiedName("n")), .greaterThan, .bind(.integer(0))))
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaTable(QualifiedName("t"), columns: [SchemaColumn(Identifier("n"), check: bad)]).emit(profile: .f3b) }
    let nested = SchemaCheck(.scalarSubquery(.select(Select([.expression(.bind(.integer(1)), alias: nil)]))))
    #expect(throws: SQLError.schemaBindingForbidden) { try SchemaTable(QualifiedName("t"), columns: [SchemaColumn(Identifier("n"), check: nested)]).emit(profile: .f3b) }
}

@Test
func schemaColumnReferencesPreserveActionsAndBudgets() throws {
    let reference = SchemaReference(Identifier("parent"), column: Identifier("id"), onDelete: .cascade, onUpdate: .setNull)
    let table = SchemaTable(QualifiedName("child"), columns: [SchemaColumn(Identifier("parent_id"), type: .integer, reference: reference)])
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 6, clauseItems: 1))
    #expect(result.sql == "CREATE TABLE \"child\" (\"parent_id\" INTEGER REFERENCES \"parent\" (\"id\") ON DELETE CASCADE ON UPDATE SET NULL)")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 5)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateTable)) { try table.emit(profile: .f3a) }
    let invalid = SchemaReference(Identifier("bad\0name"), onDelete: .noAction)
    #expect(throws: SQLError.nulInIdentifier) { try SchemaTable(QualifiedName("t"), columns: [SchemaColumn(Identifier("x"), reference: invalid)]).emit(profile: .f3b) }
}

@Test
func schemaColumnDefaultsAndCollationAreBoundedLiterals() throws {
    let column = SchemaColumn(Identifier("label"), type: .text, defaultValue: .literal(.text("O'Brien")), collation: Identifier("NOCASE"), constraints: [.unique])
    let table = SchemaTable(QualifiedName("items"), columns: [column])
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 6, clauseItems: 3))
    #expect(result.sql == "CREATE TABLE \"items\" (\"label\" TEXT DEFAULT 'O''Brien' COLLATE \"NOCASE\" UNIQUE)")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 5)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try table.emit(profile: .f3b, limits: SQLLimits(clauseItems: 2)) }
    let invalidText = SchemaColumn(Identifier("a"), defaultValue: .literal(.text("bad\0text")))
    #expect(throws: SQLError.nulInTextLiteral) { try SchemaTable(QualifiedName("t"), columns: [invalidText]).emit(profile: .f3b) }
    let invalidReal = SchemaColumn(Identifier("a"), defaultValue: .literal(.real(.infinity)))
    #expect(throws: SQLError.nonFiniteReal) { try SchemaTable(QualifiedName("t"), columns: [invalidReal]).emit(profile: .f3b) }
    let invalidCollation = SchemaColumn(Identifier("a"), collation: Identifier("bad\0name"))
    #expect(throws: SQLError.nulInIdentifier) { try SchemaTable(QualifiedName("t"), columns: [invalidCollation]).emit(profile: .f3b) }
    let excessive = SchemaColumn(Identifier("a"), defaultValue: .literal(.null), constraints: Array(repeating: .unique, count: 4096))
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try SchemaTable(QualifiedName("t"), columns: [excessive]).emit(profile: .f3b) }
}

@Test
func schemaTablePreservesColumnRolesAndBudgets() throws {
    let table = SchemaTable(QualifiedName("items"), columns: [
        SchemaColumn(Identifier("id"), type: .integer, constraints: [.primaryKey]),
        SchemaColumn(Identifier("label"), type: .text, constraints: [.notNull, .unique]),
    ], ifNotExists: true)
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 7, clauseItems: 2))
    #expect(result.sql == "CREATE TABLE IF NOT EXISTS \"items\" (\"id\" INTEGER PRIMARY KEY, \"label\" TEXT NOT NULL UNIQUE)")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try table.emit(profile: .f3b, limits: SQLLimits(clauseItems: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaCreateTable)) { try table.emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.tableColumns)) { try SchemaTable(QualifiedName("t"), columns: []).emit(profile: .f3b) }
    let oversized = SchemaColumn(Identifier("secret"), constraints: Array(repeating: .unique, count: 4097))
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try SchemaTable(QualifiedName("t"), columns: [oversized]).emit(profile: .f3b) }
}

@Test
func schemaTableAsPreservesBindingsAndBudgets() throws {
    let query = Query.select(Select([.expression(.bind(.integer(42)), alias: Identifier("n")), .expression(.bind(.text("x")), alias: Identifier("tag"))]))
    let table = SchemaTableAs(QualifiedName("result"), temporary: true, ifNotExists: true, query: query)
    let result = try table.emit(profile: .f3b, limits: SQLLimits(nodes: 7, bindings: 2))
    #expect(result.sql == "CREATE TEMP TABLE IF NOT EXISTS \"result\" AS SELECT ?1 AS \"n\", ?2 AS \"tag\"")
    #expect(result.bindings == [.integer(42), .text("x")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .f3b, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try table.emit(profile: .f3b, limits: SQLLimits(bindings: 1)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaTableAs)) { try table.emit(profile: .f3a) }
    #expect(throws: SQLError.invalidQualification(.schemaObject, components: 0)) { try SchemaTableAs(QualifiedName([]), query: query).emit(profile: .f3b) }
}

@Test
func schemaViewRejectsBindingsAndPreservesBudgets() throws {
    let query = Query.select(Select([.expression(.literal(.integer(7)), alias: nil)]))
    let view = SchemaView(QualifiedName("v"), columns: [Identifier("n")], temporary: true, ifNotExists: true, query: query)
    let result = try view.emit(profile: .f3b, limits: SQLLimits(nodes: 5))
    #expect(result.sql == "CREATE TEMP VIEW IF NOT EXISTS \"v\" (\"n\") AS SELECT 7")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try view.emit(profile: .f3b, limits: SQLLimits(nodes: 4)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaView)) { try view.emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.viewColumns)) { try SchemaView(QualifiedName("v"), columns: [], query: query).emit(profile: .f3b) }
    let bound = SchemaView(QualifiedName("v"), query: .select(Select([.expression(.bind(.text("secret")), alias: nil)])))
    #expect(throws: SQLError.schemaBindingForbidden) { try bound.emit(profile: .f3b) }
    let nested = SchemaView(QualifiedName("v"), query: .select(Select([.expression(.scalarSubquery(.select(Select([.expression(.bind(.integer(1)), alias: nil)]))), alias: nil)])))
    #expect(throws: SQLError.schemaBindingForbidden) { try nested.emit(profile: .f3b) }
}

@Test
func schemaDropPreservesRolesAndBudgets() throws {
    let name = QualifiedName([Identifier("main"), Identifier("odd\"name")])
    let statement = SchemaDrop(.view, name: name, ifExists: true)
    let output = try statement.emit(profile: .f3b, limits: SQLLimits(nodes: 2))
    #expect(output.sql == "DROP VIEW IF EXISTS \"main\".\"odd\"\"name\"")
    #expect(output.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try statement.emit(profile: .f3b, limits: SQLLimits(nodes: 1)) }
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try statement.emit(profile: .f3b, limits: SQLLimits(sqlBytes: 4)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaDrop)) { try statement.emit(profile: .f3a) }
    #expect(throws: SQLError.invalidQualification(.schemaObject, components: 0)) { try SchemaDrop(.index, name: QualifiedName([])).emit(profile: .f3b) }
    #expect(throws: SQLError.nulInIdentifier) { try SchemaDrop(.trigger, name: QualifiedName("bad\0name")).emit(profile: .f3b) }
}

@Test
func insertUpsertTupleContributionsPreserveOrderAndBudgets() throws {
    let excludedID = Expression.column(QualifiedName([Identifier("excluded"), Identifier("id")]))
    let excludedLabel = Expression.column(QualifiedName([Identifier("excluded"), Identifier("label")]))
    let tuple = TupleAssignment([Identifier("id"), Identifier("label")], row: RowValue([excludedID, excludedLabel]))
    let insert = Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]))
        .onConflictDoUpdate(target: [Identifier("id")], contributions: [.column(Assignment(Identifier("label"), value: .bind(.text("first")))), .tuple(tuple)])
        .returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.column(QualifiedName("label")), alias: nil)])
    let result = try insert.emit(profile: .f3a, limits: SQLLimits(nodes: 17, depth: 2))
    #expect(result.sql == "INSERT INTO \"mut_items\" (\"id\", \"label\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO UPDATE SET \"label\" = ?3, (\"id\", \"label\") = (\"excluded\".\"id\", \"excluded\".\"label\") RETURNING \"id\", \"label\"")
    #expect(result.bindings == [.integer(1), .text("new"), .text("first")])
    #expect(insert.upsertDoUpdate?.assignments.count == 1 && insert.upsertDoUpdate?.assignmentContributions.count == 2)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try insert.emit(profile: .f3a, limits: SQLLimits(nodes: 16)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try insert.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    let bad = TupleAssignment([Identifier("id")], row: RowValue([.literal(.integer(1)), .literal(.integer(2))]))
    #expect(throws: SQLError.mismatchedRowArity) { try Insert(into: QualifiedName("t"), values: ValuesQuery([[.literal(.integer(1))]])).onConflictDoUpdate(contributions: [.tuple(bad)]).emit(profile: .f3a) }
    let query = QueryTupleAssignment([Identifier("id"), Identifier("label")], query: .select(Select([.expression(excludedID, alias: nil), .expression(excludedLabel, alias: nil)])))
    let queryInsert = Insert(into: QualifiedName("t"), values: ValuesQuery([[.literal(.integer(1))]])).onConflictDoUpdate(contributions: [.queryTuple(query)])
    #expect(try queryInsert.emit(profile: .f3a).sql == "INSERT INTO \"t\" VALUES (1) ON CONFLICT DO UPDATE SET (\"id\", \"label\") = (SELECT \"excluded\".\"id\", \"excluded\".\"label\")")
}

@Test
func insertUpsertDoUpdatePreservesOrderAndBudgets() throws {
    let excluded = Expression.column(QualifiedName([Identifier("excluded"), Identifier("label")]))
    let statement = Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]))
        .onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("label"), value: excluded)], predicate: .binary(excluded, .equal, .bind(.text("new"))))
        .returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.column(QualifiedName("label")), alias: nil)])
    let result = try statement.emit(profile: .f3a, limits: SQLLimits(nodes: 16, depth: 2))
    #expect(result.sql == "INSERT INTO \"mut_items\" (\"id\", \"label\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO UPDATE SET \"label\" = \"excluded\".\"label\" WHERE (\"excluded\".\"label\" = ?3) RETURNING \"id\", \"label\"")
    #expect(result.bindings == [.integer(1), .text("new"), .text("new")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try statement.emit(profile: .f3a, limits: SQLLimits(nodes: 15)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try statement.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.duplicateClause(.upsert)) { try statement.onConflictDoNothing().emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.assignments)) { try Insert(into: QualifiedName("t"), values: ValuesQuery([[.literal(.integer(1))]])).onConflictDoUpdate(assignments: []).emit(profile: .f3a) }
    #expect(throws: SQLError.invalidUpsertSource) { try Insert(defaultValuesInto: QualifiedName("t")).onConflictDoUpdate(assignments: [Assignment(Identifier("a"), value: .literal(.integer(1)))]).emit(profile: .f3a) }
    #expect(throws: SQLError.unsupportedFeature(.insertStatement)) { try statement.emit(profile: .f2d) }
}

@Test
func insertUpsertDoNothingPreservesOrderAndBudgets() throws {
    let insert = Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]))
        .returning([.expression(.column(QualifiedName("id")), alias: nil)])
        .onConflictDoNothing(target: [Identifier("id")])
    let result = try insert.emit(profile: .f3a, limits: SQLLimits(nodes: 9))
    #expect(result.sql == "INSERT INTO \"mut_items\" (\"id\", \"label\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO NOTHING RETURNING \"id\"")
    #expect(result.bindings == [.integer(1), .text("new")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try insert.emit(profile: .f3a, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.duplicateClause(.upsert)) { try insert.onConflictDoNothing().emit(profile: .f3a) }
    #expect(throws: SQLError.invalidUpsertSource) { try Insert(defaultValuesInto: QualifiedName("t")).onConflictDoNothing().emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.upsert)) { try Insert(into: QualifiedName("t"), values: ValuesQuery([[.literal(.integer(1))]])).onConflictDoNothing(target: []).emit(profile: .f3a) }
    #expect(throws: SQLError.unsupportedFeature(.insertStatement)) { try insert.emit(profile: .f2d) }
}

@Test
func queryTupleAssignmentsPreserveOrderAndBudgets() throws {
    let query = Query.select(Select([.expression(.bind(.integer(2)), alias: nil), .expression(.bind(.text("new")), alias: nil)]))
    let tuple = QueryTupleAssignment([Identifier("id"), Identifier("label")], query: query)
    let update = Update(QualifiedName("mut_items"), contributions: [.queryTuple(tuple)])
        .where(.binary(.column(QualifiedName("id")), .equal, .bind(.integer(1))))
        .returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.column(QualifiedName("label")), alias: nil)])
    let output = try update.emit(profile: .f3a, limits: SQLLimits(nodes: 15, depth: 2))
    #expect(output.sql == "UPDATE \"mut_items\" SET (\"id\", \"label\") = (SELECT ?1, ?2) WHERE (\"id\" = ?3) RETURNING \"id\", \"label\"")
    #expect(output.bindings == [.integer(2), .text("new"), .integer(1)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try update.emit(profile: .f3a, limits: SQLLimits(nodes: 14)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try update.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.emptyClause(.assignments)) { try Update(QualifiedName("t"), contributions: [.queryTuple(QueryTupleAssignment([], query: query))]).emit(profile: .f3a) }
    let single = Update(QualifiedName("t"), contributions: [.queryTuple(QueryTupleAssignment([Identifier("a")], query: .select(Select([.expression(.bind(.integer(1)), alias: nil)]))))])
    #expect(try single.emit(profile: .f3a).sql == "UPDATE \"t\" SET (\"a\") = (SELECT ?1)")
    #expect(throws: SQLError.unsupportedFeature(.updateStatement)) { try update.emit(profile: .f2d) }
}

@Test
func tupleAssignmentsPreserveMixedOrderAndBudgets() throws {
    let tuple = TupleAssignment([Identifier("id"), Identifier("label")], row: RowValue([.bind(.integer(2)), .bind(.text("new"))]))
    let update = Update(QualifiedName("mut_items"), contributions: [
        .column(Assignment(Identifier("label"), value: .bind(.text("first")))), .tuple(tuple),
    ]).where(.binary(.column(QualifiedName("id")), .equal, .bind(.integer(1))))
        .returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.column(QualifiedName("label")), alias: nil)])
    let output = try update.emit(profile: .f3a, limits: SQLLimits(nodes: 15, depth: 2))
    #expect(output.sql == "UPDATE \"mut_items\" SET \"label\" = ?1, (\"id\", \"label\") = (?2, ?3) WHERE (\"id\" = ?4) RETURNING \"id\", \"label\"")
    #expect(output.bindings == [.text("first"), .integer(2), .text("new"), .integer(1)])
    #expect(update.assignments.count == 1 && update.assignmentContributions.count == 2)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try update.emit(profile: .f3a, limits: SQLLimits(nodes: 14)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try update.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    let invalid = TupleAssignment([Identifier("id")], row: RowValue([.literal(.integer(1)), .literal(.integer(2))]))
    #expect(throws: SQLError.mismatchedRowArity) { try Update(QualifiedName("t"), contributions: [.tuple(invalid)]).emit(profile: .f3a) }
    #expect(throws: SQLError.unsupportedFeature(.updateStatement)) { try update.emit(profile: .f2d) }
}

@Test
func updateFromSharesStatementBudgetsAndBindingOrder() throws {
    let targetID = Expression.column(QualifiedName([Identifier("m"), Identifier("id")]))
    let sourceID = Expression.column(QualifiedName([Identifier("s"), Identifier("id")]))
    let sourceValue = Expression.column(QualifiedName([Identifier("s"), Identifier("newlabel")]))
    let condition = Expression.binary(.binary(targetID, .equal, sourceID), .and, .binary(targetID, .greaterThan, .bind(.integer(1))))
    let source = TableReference(QualifiedName("mut_source"), alias: Identifier("s"))
    let query = Update(QualifiedName("mut_items"), alias: Identifier("m"), assignments: [Assignment(Identifier("label"), value: sourceValue)])
        .from(source).where(condition).returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.column(QualifiedName("label")), alias: nil), .expression(.bind(.integer(99)), alias: nil)])
    let result = try query.emit(profile: .f3a, limits: SQLLimits(nodes: 18, depth: 3))
    #expect(result.sql == "UPDATE \"mut_items\" AS \"m\" SET \"label\" = \"s\".\"newlabel\" FROM \"mut_source\" AS \"s\" WHERE ((\"m\".\"id\" = \"s\".\"id\") AND (\"m\".\"id\" > ?1)) RETURNING \"id\", \"label\", ?2")
    #expect(result.bindings == [.integer(1), .integer(99)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f3a, limits: SQLLimits(nodes: 17)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f3a, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.duplicateClause(.from)) { try query.from(source).emit(profile: .f3a) }
    #expect(throws: SQLError.unsupportedFeature(.updateStatement)) { try query.emit(profile: .f2d) }
}

@Test
func updateAndDeletePreserveRolesBindingsAndBudgets() throws {
    let id = Expression.column(QualifiedName([Identifier("x"), Identifier("id")]))
    let condition = Expression.binary(id, .equal, .bind(.integer(1)))
    let update = Update(QualifiedName("t"), alias: Identifier("x"), assignments: [Assignment(Identifier("label"), value: .bind(.text("new")))], conflict: .ignore)
        .where(condition).returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.bind(.integer(3)), alias: nil)])
    #expect(throws: SQLError.unsupportedFeature(.updateStatement)) { try update.emit(profile: .f2d) }
    let updated = try update.emit(profile: .f3a, limits: SQLLimits(nodes: 11, depth: 2))
    #expect(updated.sql == "UPDATE OR IGNORE \"t\" AS \"x\" SET \"label\" = ?1 WHERE (\"x\".\"id\" = ?2) RETURNING \"id\", ?3")
    #expect(updated.bindings == [.text("new"), .integer(1), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try update.emit(profile: .f3a, limits: SQLLimits(nodes: 10)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try update.emit(profile: .f3a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.emptyClause(.assignments)) { try Update(QualifiedName("t"), assignments: []).emit(profile: .f3a) }
    #expect(throws: SQLError.duplicateClause(.where)) { try update.where(condition).emit(profile: .f3a) }
    let delete = Delete(from: QualifiedName("t"), alias: Identifier("x")).where(condition).returning([.expression(.column(QualifiedName("id")), alias: nil)])
    #expect(throws: SQLError.unsupportedFeature(.deleteStatement)) { try delete.emit(profile: .f2d) }
    let deleted = try delete.emit(profile: .f3a, limits: SQLLimits(nodes: 7, depth: 2))
    #expect(deleted.sql == "DELETE FROM \"t\" AS \"x\" WHERE (\"x\".\"id\" = ?1) RETURNING \"id\"")
    #expect(deleted.bindings == [.integer(1)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try delete.emit(profile: .f3a, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.invalidReturningWildcard) { try Delete(from: QualifiedName("t")).returning([.wildcard(table: Identifier("t"))]).emit(profile: .f3a) }
}

@Test
func insertQuerySharesBindingsAndStatementBudgets() throws {
    let source = Select { Bind(.integer(2)); Bind(.text("a")) }
    let query = Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(source))
        .returning([.expression(.bind(.integer(3)), alias: nil)])
    let output = try query.emit(profile: .f3a, limits: SQLLimits(nodes: 9, depth: 1))
    #expect(output.sql == "INSERT INTO \"mut_items\" (\"id\", \"label\") SELECT ?1, ?2 RETURNING ?3")
    #expect(output.bindings == [.integer(2), .text("a"), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f3a, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.unsupportedFeature(.insertStatement)) { try query.emit(profile: .f2d) }
    let first = Select { Bind(.integer(2)); Bind(.text("a")) }
    let second = Select { Bind(.integer(3)); Bind(.text("b")) }
    let compound = CompoundSelect(first).appending(.unionAll, second)
    let result = try Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .compound(compound)).emit(profile: .f3a)
    #expect(result.sql == "INSERT INTO \"mut_items\" (\"id\", \"label\") SELECT ?1, ?2 UNION ALL SELECT ?3, ?4")
    #expect(result.bindings == [.integer(2), .text("a"), .integer(3), .text("b")])
}

@Test
func insertValuesAndReturningRemainDistinctAndBounded() throws {
    let values = ValuesQuery([[.bind(.integer(1)), .bind(.text("a"))], [.bind(.integer(2)), .bind(.text("b"))]])
    let query = Insert(into: QualifiedName([Identifier("main"), Identifier("t")]), columns: [Identifier("id"), Identifier("name")], values: values, conflict: .ignore)
        .returning([.expression(.column(QualifiedName("id")), alias: nil), .expression(.bind(.integer(3)), alias: Identifier("marker"))])
    #expect(throws: SQLError.unsupportedFeature(.insertStatement)) { try query.emit(profile: .f2d) }
    let output: RenderedMutation = try query.emit(profile: .f3a, limits: SQLLimits(nodes: 13, depth: 1))
    #expect(output.sql == "INSERT OR IGNORE INTO \"main\".\"t\" (\"id\", \"name\") VALUES (?1, ?2), (?3, ?4) RETURNING \"id\", ?5 AS \"marker\"")
    #expect(output.bindings == [.integer(1), .text("a"), .integer(2), .text("b"), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f3a, limits: SQLLimits(nodes: 12)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f3a, limits: SQLLimits(bindings: 4)) }
    #expect(throws: SQLError.mismatchedInsertWidth) { try Insert(into: QualifiedName("t"), columns: [Identifier("id")], values: values).emit(profile: .f3a) }
    #expect(throws: SQLError.emptyClause(.insertColumns)) { try Insert(into: QualifiedName("t"), columns: [], values: values).emit(profile: .f3a) }
    #expect(throws: SQLError.invalidReturningWildcard) { try Insert(defaultValuesInto: QualifiedName("t")).returning([.wildcard(table: Identifier("t"))]).emit(profile: .f3a) }
    #expect(throws: SQLError.duplicateClause(.returning)) { try query.returning([.wildcard(table: nil)]).emit(profile: .f3a) }
    #expect(try Insert(defaultValuesInto: QualifiedName("t"), conflict: .replace).returning([.wildcard(table: nil)]).emit(profile: .f3a).sql == "INSERT OR REPLACE INTO \"t\" DEFAULT VALUES RETURNING *")
}

@Test
func fts5TableQueriesPreserveNamesBindingsAndBudgets() throws {
    let table = QualifiedName([Identifier("main"), Identifier("docs_fts")])
    let query = Select { AllColumns() }.fromFTS5(table, query: .bind(.text("red OR blue")), as: Identifier("f"))
    #expect(throws: SQLError.unsupportedFeature(.fts5TableQuery)) { try query.emit(profile: .f2c) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 4, depth: 2))
    #expect(result.sql == "SELECT * FROM \"main\".\"docs_fts\"(?1) AS \"f\"")
    #expect(result.bindings == [.text("red OR blue")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 3)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2d, limits: SQLLimits(depth: 1)) }
    let joined = Select { Bind(.integer(1)) }.from(TableReference(QualifiedName("t")))
        .joinFTS5(.cross, QualifiedName("docs_fts"), query: .bind(.text("red")), as: Identifier("f"), constraint: .none)
    let joinedResult = try joined.emit(profile: .f2d)
    #expect(joinedResult.sql == "SELECT ?1 FROM \"t\" CROSS JOIN \"docs_fts\"(?2) AS \"f\"")
    #expect(joinedResult.bindings == [.integer(1), .text("red")])
    #expect(throws: SQLError.invalidQualification(.table, components: 0)) {
        try Select { AllColumns() }.fromFTS5(QualifiedName([]), query: .bind(.text("red")), as: Identifier("f")).emit(profile: .f2d)
    }
}

@Test
func fts5AuxiliaryFunctionsPreserveTableRoleAndBudgets() throws {
    let call = Expression.fts5(.highlight, table: Identifier("d\"x"), arguments: [.bind(.integer(0)), .bind(.text("[")), .bind(.text("]"))])
    let query = Select { call }
    #expect(throws: SQLError.unsupportedFeature(.fts5Functions)) { try query.emit(profile: .f2c) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 6, depth: 2))
    #expect(result.sql == "SELECT highlight(\"d\"\"x\", ?1, ?2, ?3)")
    #expect(result.bindings == [.integer(0), .text("["), .text("]")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 5)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2d, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.invalidFTS5FunctionArity(.highlight)) { try Select { Expression.fts5(.highlight, table: Identifier("d")) }.emit(profile: .f2d) }
    #expect(throws: SQLError.invalidFTS5FunctionArity(.snippet)) { try Select { Expression.fts5(.snippet, table: Identifier("d"), arguments: [.literal(.integer(1))]) }.emit(profile: .f2d) }
    #expect(try Select { Expression.fts5(.bm25, table: Identifier("d")) }.emit(profile: .f2d).sql == "SELECT bm25(\"d\")")
    #expect(try Select { Expression.fts5(.getLocale, table: Identifier("d"), arguments: [.literal(.integer(0))]) }.emit(profile: .f2d).sql == "SELECT fts5_get_locale(\"d\", 0)")
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try Select { Expression.fts5(.bm25, table: Identifier("d"), arguments: Array(repeating: .literal(.null), count: 4097)) }.emit(profile: .f2d) }
}

@Test
func jsonTableSourcesAndJoinsPreserveRolesAndBudgets() throws {
    let query = Select { AllColumns() }.from(JSONTableFunction.each, arguments: [.bind(.text("[1,2]")), .bind(.text("$"))], as: Identifier("j"))
    #expect(throws: SQLError.unsupportedFeature(.jsonTableFunctions)) { try query.emit(profile: .f2c) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 5, depth: 2))
    #expect(result.sql == "SELECT * FROM json_each(?1, ?2) AS \"j\"")
    #expect(result.bindings == [.text("[1,2]"), .text("$")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 4)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2d, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.invalidJSONTableFunctionArity(.tree)) {
        try Select { AllColumns() }.from(JSONTableFunction.tree, arguments: [], as: Identifier("j")).emit(profile: .f2d)
    }
    let joined = Select { Bind(.integer(1)) }.from(TableReference(QualifiedName("t")))
        .join(.cross, JSONTableFunction.binaryEach, arguments: [.bind(.text("[2]"))], as: Identifier("j"), constraint: .none)
    let joinedResult = try joined.emit(profile: .f2d)
    #expect(joinedResult.sql == "SELECT ?1 FROM \"t\" CROSS JOIN jsonb_each(?2) AS \"j\"")
    #expect(joinedResult.bindings == [.integer(1), .text("[2]")])
    let invalid = Select { AllColumns() }.from(JSONTableFunction.binaryTree, arguments: Array(repeating: .literal(.null), count: 4097), as: Identifier("j"))
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try invalid.emit(profile: .f2d) }
}

@Test
func jsonAggregatesKeepTypedRolesBindingsAndBudgets() throws {
    let call = AggregateCall.jsonGroupObject(.bind(.text("a")), value: .bind(.integer(1)))
        .ordered(by: [WindowOrdering(.bind(.integer(2)))])
    let query = Select { call.filter(Bind(.integer(3))) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 10, depth: 4))
    #expect(result.sql == "SELECT (json_group_object(?1, ?2 ORDER BY ?3) FILTER (WHERE ?4))")
    #expect(result.bindings == [.text("a"), .integer(1), .integer(2), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 9)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2d, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.unsupportedFeature(.jsonAggregates)) { try Select { AggregateCall.jsonGroupArray(.literal(.integer(1))) }.emit(profile: .f2c) }
    #expect(try Select { AggregateCall.jsonbGroupObject(.literal(.text("k")), value: .literal(.integer(1))) }.emit(profile: .f2d).sql == "SELECT jsonb_group_object('k', 1)")
    let distinct = AggregateCall.jsonbGroupArray(.literal(.integer(1)), distinct: true)
    #expect(try Select { distinct }.emit(profile: .f2d).sql == "SELECT jsonb_group_array(DISTINCT 1)")
    #expect(throws: SQLError.distinctWindowAggregate) { try Select { distinct.over(WindowSpec()) }.emit(profile: .f2d) }
    #expect(try Select { AggregateCall.jsonGroupArray(.literal(.integer(1))).over(WindowSpec()) }.emit(profile: .f2d).sql == "SELECT (json_group_array(1) OVER ())")
}

@Test
func jsonMutationAndInspectionSignaturesPreserveOperands() throws {
    let query = Select { Expression.call(JSONFunction.set, [.bind(.text("{}")), .bind(.text("$.a")), .bind(.text("[1]"))]) }
    #expect(throws: SQLError.unsupportedFeature(.jsonFunctions)) { try query.emit(profile: .f2c) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 6, depth: 2))
    #expect(result.sql == "SELECT json_set(?1, ?2, ?3)")
    #expect(result.bindings == [.text("{}"), .text("$.a"), .text("[1]")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 5)) }
    #expect(throws: SQLError.invalidJSONFunctionArity(.set)) { try Select { Expression.call(JSONFunction.set, [.literal(.text("{}")), .literal(.text("$.a"))]) }.emit(profile: .f2d) }
    #expect(throws: SQLError.invalidJSONFunctionArity(.patch)) { try Select { Expression.call(JSONFunction.patch, [.literal(.text("{}"))]) }.emit(profile: .f2d) }
    #expect(throws: SQLError.invalidJSONFunctionArity(.pretty)) { try Select { Expression.call(JSONFunction.pretty, []) }.emit(profile: .f2d) }
    #expect(try Select { Expression.call(JSONFunction.binaryRemove, [.literal(.text("{}"))]) }.emit(profile: .f2d).sql == "SELECT jsonb_remove('{}')")
    let existing = Select { Expression.call(.replace, [.literal(.text("a-b")), .literal(.text("-")), .literal(.text("/"))]); Expression.call(.quote, [.literal(.text("x"))]) }
    #expect(try existing.emit(profile: .f2a).sql == "SELECT replace('a-b', '-', '/'), quote('x')")
}

@Test
func jsonFunctionAdmissionSignaturesAndBudgets() throws {
    let query = Select { Expression.call(JSONFunction.extract, [.bind(.text("{\"a\":1}")), .bind(.text("$.a"))]) }
    #expect(throws: SQLError.unsupportedFeature(.jsonFunctions)) { try query.emit(profile: .f2c) }
    let result = try query.emit(profile: .f2d, limits: SQLLimits(nodes: 5, depth: 2))
    #expect(result.sql == "SELECT json_extract(?1, ?2)")
    #expect(result.bindings == [.text("{\"a\":1}"), .text("$.a")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2d, limits: SQLLimits(nodes: 4)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2d, limits: SQLLimits(depth: 1)) }
    #expect(try Select { Expression.call(JSONFunction.array, []) }.emit(profile: .f2d).sql == "SELECT json_array()")
    #expect(try Select { Expression.call(JSONFunction.binaryObject, []) }.emit(profile: .f2d).sql == "SELECT jsonb_object()")
    #expect(throws: SQLError.invalidJSONFunctionArity(.object)) { try Select { Expression.call(JSONFunction.object, [.bind(.text("k"))]) }.emit(profile: .f2d) }
    #expect(throws: SQLError.invalidJSONFunctionArity(.valid)) { try Select { Expression.call(JSONFunction.valid, []) }.emit(profile: .f2d) }
    #expect(throws: SQLError.invalidJSONFunctionArity(.extract)) { try Select { Expression.call(JSONFunction.extract, []) }.emit(profile: .f2d) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try Select { Expression.call(JSONFunction.array, Array(repeating: .literal(.null), count: 4097)) }.emit(profile: .f2d) }
    let nested = Expression.call(JSONFunction.array, [.bind(.text("[1]")), .call(JSONFunction.json, [.bind(.text("[1]"))])])
    let nestedResult = try Select { nested }.emit(profile: .f2d)
    #expect(nestedResult.sql == "SELECT json_array(?1, json(?2))")
    #expect(nestedResult.bindings == [.text("[1]"), .text("[1]")])
}

@Test
func aggregateArgumentOrderingKeepsRolesAndBudgets() throws {
    let order = [WindowOrdering(.bind(.integer(3)), direction: .descending, nulls: .last)]
    let call = AggregateCall.groupConcat(.bind(.text("a")), separator: .bind(.text("|"))).ordered(by: order)
    let query = Select { call.filter(Bind(.integer(4))) }
    let result = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 10, depth: 4))
    #expect(result.sql == "SELECT (group_concat(?1, ?2 ORDER BY ?3 DESC NULLS LAST) FILTER (WHERE ?4))")
    #expect(result.bindings == [.text("a"), .text("|"), .integer(3), .integer(4)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 9)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.unsupportedFeature(.aggregateOrdering)) { try Select { call }.emit(profile: .f2b) }
    #expect(throws: SQLError.emptyClause(.orderBy)) { try Select { AggregateCall(.sum, .literal(.integer(1))).ordered(by: []) }.emit(profile: .f2c) }
    #expect(throws: SQLError.invalidAggregateOrdering) { try Select { AggregateCall.countAll().ordered(by: order) }.emit(profile: .f2c) }
    #expect(throws: SQLError.duplicateClause(.orderBy)) { try Select { call.ordered(by: order) }.emit(profile: .f2c) }
    #expect(throws: SQLError.orderedWindowAggregate) { try Select { call.over(WindowSpec()) }.emit(profile: .f2c) }
    #expect(throws: SQLError.orderedWindowAggregate) { try Select { call.over(Identifier("w")) }.emit(profile: .f2c) }
    let distinct = AggregateCall.groupConcat(.literal(.text("x")), distinct: true).ordered(by: [WindowOrdering(.literal(.integer(1)))])
    #expect(try Select { distinct }.emit(profile: .f2c).sql == "SELECT group_concat(DISTINCT 'x' ORDER BY 1)")
}

@Test
func stringAggregatesHaveTypedSignaturesAndSharedBudgets() throws {
    let grouped = AggregateCall.groupConcat(.bind(.text("a")), separator: .bind(.text("|")))
    let query = Select { grouped.filter(Bind(.integer(1))) }
    let result = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 7, depth: 3))
    #expect(result.sql == "SELECT (group_concat(?1, ?2) FILTER (WHERE ?3))")
    #expect(result.bindings == [.text("a"), .text("|"), .integer(1)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.unsupportedFeature(.stringAggregates)) { try Select { grouped }.emit(profile: .f2b) }
    let distinct = AggregateCall.groupConcat(.bind(.text("x")), distinct: true)
    #expect(try Select { distinct }.emit(profile: .f2c).sql == "SELECT group_concat(DISTINCT ?1)")
    #expect(try Select { AggregateCall.stringAggregate(.bind(.text("x")), separator: .bind(.text("/"))) }.emit(profile: .f2c).sql == "SELECT string_agg(?1, ?2)")
    #expect(throws: SQLError.distinctWindowAggregate) { try Select { distinct.over(WindowSpec()) }.emit(profile: .f2c) }
    #expect(throws: SQLError.distinctWindowAggregate) { try Select { distinct.over(Identifier("w")) }.emit(profile: .f2c) }
    #expect(try Select { grouped.over(WindowSpec()) }.emit(profile: .f2c).sql == "SELECT (group_concat(?1, ?2) OVER ())")
}

@Test
func namedWindowsPreserveBindingsAndStatementBudgets() throws {
    let base = Identifier("base")
    let name = Identifier("w\"x")
    let definitions = [
        NamedWindow(base, WindowSpec(partitionBy: [.bind(.integer(3))])),
        NamedWindow(name, WindowSpec(base: base, orderBy: [WindowOrdering(.bind(.integer(4)))],
                                     frame: WindowFrame(.rows, start: .preceding(.bind(.integer(5))), end: .currentRow))),
    ]
    let query = Select {
        Expression.window(.rowNumber, over: name)
        AggregateCall(.sum, .bind(.integer(1))).over(name, filter: Bind(.integer(2)))
    }.windows(definitions)
    let result = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 21, depth: 3))
    #expect(result.sql == "SELECT (row_number() OVER \"w\"\"x\"), (sum(?1) FILTER (WHERE ?2) OVER \"w\"\"x\") WINDOW \"base\" AS (PARTITION BY ?3), \"w\"\"x\" AS (\"base\" ORDER BY ?4 ROWS BETWEEN ?5 PRECEDING AND CURRENT ROW)")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(3), .integer(4), .integer(5)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 20)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.unsupportedFeature(.namedWindows)) { try query.emit(profile: .f2b) }
    #expect(throws: SQLError.emptyClause(.window)) { try Select { Literal(.integer(1)) }.windows([]).emit(profile: .f2c) }
    #expect(throws: SQLError.duplicateClause(.window)) { try query.windows(definitions).emit(profile: .f2c) }
    let other = Select { Expression.ntile(.bind(.integer(2)), over: name); Expression.window(.lag(.bind(.integer(9))), over: name) }
    #expect(try other.emit(profile: .f2c).sql == "SELECT (ntile(?1) OVER \"w\"\"x\"), (lag(?2) OVER \"w\"\"x\")")
    let inlineBase = Select { Expression.window(.rank, over: WindowSpec(base: name)) }
    #expect(try inlineBase.emit(profile: .f2c).sql == "SELECT (rank() OVER (\"w\"\"x\"))")
    #expect(throws: SQLError.distinctWindowAggregate) { try Select { AggregateCall(.count, .literal(.integer(1)), distinct: true).over(name) }.emit(profile: .f2c) }
}

@Test
func windowFramesPreserveBoundariesExclusionsAndBudgets() throws {
    let frame = WindowFrame(.rows, start: .preceding(.bind(.integer(3))),
                            end: .following(.bind(.integer(4))), exclusion: .ties)
    let spec = WindowSpec(partitionBy: [.bind(.integer(1))],
                          orderBy: [WindowOrdering(.bind(.integer(2)))], frame: frame)
    let query = Select { Expression.window(.rowNumber, over: spec) }
    let output = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 12, depth: 4))
    #expect(output.sql == "SELECT (row_number() OVER (PARTITION BY ?1 ORDER BY ?2 ROWS BETWEEN ?3 PRECEDING AND ?4 FOLLOWING EXCLUDE TIES))")
    #expect(output.bindings == [.integer(1), .integer(2), .integer(3), .integer(4)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 11)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.unsupportedFeature(.inlineWindows)) { try query.emit(profile: .f2b) }
    for (unit, spelling) in [(WindowFrameUnit.rows, "ROWS"), (.range, "RANGE"), (.groups, "GROUPS")] {
        for (exclusion, excluded) in [(WindowFrameExclusion.noOthers, "NO OTHERS"), (.currentRow, "CURRENT ROW"), (.group, "GROUP"), (.ties, "TIES")] {
            let frame = WindowFrame(unit, start: .unboundedPreceding, end: .unboundedFollowing, exclusion: exclusion)
            let result = try Select { Expression.window(.rank, over: WindowSpec(frame: frame)) }.emit(profile: .f2c)
            #expect(result.sql == "SELECT (rank() OVER (\(spelling) BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE \(excluded)))")
        }
    }
    let single = WindowFrame(.rows, start: .currentRow)
    #expect(try Select { Expression.window(.rank, over: WindowSpec(frame: single)) }.emit(profile: .f2c).sql == "SELECT (rank() OVER (ROWS CURRENT ROW))")
    for invalid in [WindowFrame(.rows, start: .unboundedFollowing), WindowFrame(.rows, start: .following(.literal(.integer(1)))),
                    WindowFrame(.rows, start: .currentRow, end: .preceding(.literal(.integer(1)))),
                    WindowFrame(.rows, start: .unboundedPreceding, end: .unboundedPreceding)] {
        #expect(throws: SQLError.invalidWindowFrame) { try Select { Expression.window(.rank, over: WindowSpec(frame: invalid)) }.emit(profile: .f2c) }
    }
    let invalidOffset = Expression.caseExpression(arms: [])
    let malformed = WindowFrame(.rows, start: .following(invalidOffset))
    #expect(throws: SQLError.emptyCase) {
        try Select { Expression.window(.rank, over: WindowSpec(frame: malformed)) }.emit(profile: .f2c)
    }
}

@Test
func windowValueCallsHaveFixedShapesAndSharedBudgets() throws {
    let value = Expression.bind(.integer(1))
    let offset = Expression.bind(.integer(2))
    let fallback = Expression.bind(.integer(3))
    let forms: [(WindowValueCall, String)] = [
        (.lag(value), "lag(?1)"), (.lagOffset(value, offset), "lag(?1, ?2)"),
        (.lagDefault(value, offset, fallback), "lag(?1, ?2, ?3)"),
        (.lead(value), "lead(?1)"), (.leadOffset(value, offset), "lead(?1, ?2)"),
        (.leadDefault(value, offset, fallback), "lead(?1, ?2, ?3)"),
        (.firstValue(value), "first_value(?1)"), (.lastValue(value), "last_value(?1)"),
        (.nthValue(value, offset), "nth_value(?1, ?2)"),
    ]
    for (form, spelling) in forms {
        let query = Select { Expression.window(form, over: WindowSpec()) }
        #expect(try query.emit(profile: .f2c).sql == "SELECT (\(spelling) OVER ())")
        #expect(throws: SQLError.unsupportedFeature(.inlineWindows)) { try query.emit(profile: .f2b) }
    }
    let spec = WindowSpec(partitionBy: [.bind(.integer(4))], orderBy: [WindowOrdering(.bind(.integer(5)))])
    let query = Select { Expression.window(.lagDefault(value, offset, fallback), over: spec) }
    let result = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 10, depth: 3))
    #expect(result.sql == "SELECT (lag(?1, ?2, ?3) OVER (PARTITION BY ?4 ORDER BY ?5))")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(3), .integer(4), .integer(5)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 9)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 2)) }
}

@Test
func inlineWindowsEnforceProfilesRolesAndBudgets() throws {
    let spec = WindowSpec(partitionBy: [.column(QualifiedName("grp"))],
                          orderBy: [WindowOrdering(.column(QualifiedName("value")))])
    let query = Select { Expression.window(.rowNumber, over: spec) }
    #expect(throws: SQLError.unsupportedFeature(.inlineWindows)) { try query.emit(profile: .f2b) }
    #expect(try query.emit(profile: .f2c, limits: SQLLimits(nodes: 7, depth: 3)).sql ==
        "SELECT (row_number() OVER (PARTITION BY \"grp\" ORDER BY \"value\"))")
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 2)) }
    for (function, name) in [(WindowFunction.rank, "rank"), (.denseRank, "dense_rank"),
                             (.percentRank, "percent_rank"), (.cumulativeDistribution, "cume_dist")] {
        #expect(try Select { Expression.window(function, over: WindowSpec()) }.emit(profile: .f2c).sql == "SELECT (\(name)() OVER ())")
    }
    let bindings = WindowSpec(partitionBy: [.bind(.integer(3))], orderBy: [WindowOrdering(.bind(.integer(4)))])
    let tiles = Select { Expression.ntile(.bind(.integer(2)), over: bindings) }
    let tilesOutput = try tiles.emit(profile: .f2c)
    #expect(tilesOutput.sql == "SELECT (ntile(?1) OVER (PARTITION BY ?2 ORDER BY ?3))")
    #expect(tilesOutput.bindings == [.integer(2), .integer(3), .integer(4)])
    #expect(throws: SQLError.unsupportedFeature(.inlineWindows)) { try tiles.emit(profile: .f2b) }
    let aggregate = AggregateCall(.sum, .bind(.integer(1))).over(bindings, filter: Bind(.integer(2)))
    let result = try Select { aggregate }.emit(profile: .f2c)
    #expect(result.sql == "SELECT (sum(?1) FILTER (WHERE ?2) OVER (PARTITION BY ?3 ORDER BY ?4))")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(3), .integer(4)])
    #expect(throws: SQLError.distinctWindowAggregate) {
        try Select { AggregateCall(.count, .literal(.integer(1)), distinct: true).over(WindowSpec()) }.emit(profile: .f2c)
    }
    let invalid = WindowSpec(partitionBy: Array(repeating: .literal(.integer(1)), count: 4097))
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try Select { Expression.window(.rank, over: invalid) }.emit(profile: .f2c) }
}

@Test
func f2cAggregateFilterIsRoleSafeAndPreservesBudgets() throws {
    let condition = Expression.binary(.column(QualifiedName("kind")), .equal, .bind(.text("work")))
    let query = Select { AggregateCall.countAll().filter(condition) }
    #expect(throws: SQLError.unsupportedFeature(.aggregateFilter)) { try query.emit(profile: .f2b) }
    let output = try query.emit(profile: .f2c, limits: SQLLimits(nodes: 7, depth: 3))
    #expect(output.sql == "SELECT (count(*) FILTER (WHERE (\"kind\" = ?1)))")
    #expect(output.bindings == [.text("work")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2c, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2c, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2c, limits: SQLLimits(bindings: 0)) }
    let distinct = AggregateCall(.count, .column(QualifiedName("id")), distinct: true).filter(condition)
    #expect(try Select { distinct }.emit(profile: .f2c).sql == "SELECT (count(DISTINCT \"id\") FILTER (WHERE (\"kind\" = ?1)))")
    let invalid = Expression.column(QualifiedName([]))
    #expect(throws: SQLError.invalidQualification(.column, components: 0)) {
        try Select { AggregateCall(.sum, invalid).filter(condition) }.emit(profile: .f2c)
    }
    let signatures: [(AggregateFunction, String)] = [(.count, "count"), (.sum, "sum"), (.total, "total"),
                                                       (.average, "avg"), (.minimum, "min"), (.maximum, "max")]
    for (function, name) in signatures {
        let result = try Select { AggregateCall(function, .literal(.integer(1))).filter(Literal(.integer(1))) }.emit(profile: .f2c)
        #expect(result.sql == "SELECT (\(name)(1) FILTER (WHERE 1))")
    }
}

@Test
func f2bWithAcceptsCompoundAndValuesMainQueries() throws {
    let cte = CommonTableExpression(Identifier("x"), columns: [Identifier("n")],
        body: .values(ValuesQuery([[.bind(.integer(1))]])))
    let n = Expression.column(QualifiedName("n"))
    let compound = CompoundSelect(Select { n }.from(TableReference(QualifiedName("x"))))
        .appending(.unionAll, Select { Bind(.integer(2)) })
    let query = WithSelect([cte], body: .compound(compound))
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 13, depth: 2))
    #expect(output.sql == "WITH \"x\" (\"n\") AS (VALUES (?1)) SELECT \"n\" FROM \"x\" UNION ALL SELECT ?2")
    #expect(output.bindings == [.integer(1), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 12)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 1)) }
    let values = WithSelect([cte], body: .values(ValuesQuery([[.bind(.integer(2))]])))
    #expect(try values.emit(profile: .f2b).sql == "WITH \"x\" (\"n\") AS (VALUES (?1)) VALUES (?2)")
    let nested = WithSelect([cte], body: .withSelect(WithSelect([cte], body: Select { Literal(.integer(1)) })))
    #expect(throws: SQLError.invalidWithMain) { try nested.emit(profile: .f2b) }
    #expect(throws: SQLError.unsupportedFeature(.withSelect)) { try query.emit(profile: .f2a) }
}

@Test
func f2bNestedWithQuerySharesMixedGraphLimits() throws {
    let cte = CommonTableExpression(Identifier("x"), columns: [Identifier("n")],
        body: .values(ValuesQuery([[.bind(.integer(7))]])))
    let n = Expression.column(QualifiedName("n"))
    let inner = WithSelect([cte], body: Select { n }.from(TableReference(QualifiedName("x"))))
    let query: Query = .withSelect(inner)
    let outer = Select { Bind(.integer(9)); Expression.scalarSubquery(query) }
    let output = try outer.emit(profile: .f2b, limits: SQLLimits(nodes: 14, depth: 4))
    #expect(output.sql == "SELECT ?1, (WITH \"x\" (\"n\") AS (VALUES (?2)) SELECT \"n\" FROM \"x\")")
    #expect(output.bindings == [.integer(9), .integer(7)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try outer.emit(profile: .f2b, limits: SQLLimits(nodes: 13)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try outer.emit(profile: .f2b, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.unsupportedFeature(.expressionSubqueries)) { try outer.emit(profile: .f2a) }
    let source = Select { AllColumns() }.from(query, as: Identifier("q"))
    #expect(try source.emit(profile: .f2b).sql == "SELECT * FROM (WITH \"x\" (\"n\") AS (VALUES (?1)) SELECT \"n\" FROM \"x\") AS \"q\"")
    var nested = inner
    for _ in 0..<10_000 {
        let next = CommonTableExpression(Identifier("x"), body: .withSelect(nested))
        nested = WithSelect([next], body: Select { Literal(.integer(1)) })
    }
    #expect(throws: SQLError.limitExceeded(.depth)) { try nested.emit(profile: .f2b) }
    var shared = inner
    for _ in 0..<20 {
        let item = CommonTableExpression(Identifier("x"), body: .withSelect(shared))
        shared = WithSelect([item, item], body: Select { Literal(.integer(1)) })
    }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try shared.emit(profile: .f2b) }
}

@Test
func f2bCommonQueryComposesCompoundAndValuesAcrossRoles() throws {
    let compound = CompoundSelect(Select { Bind(.integer(1)).as("n") })
        .appending(.unionAll, Select { Bind(.integer(2)) })
    let query: Query = .compound(compound)
    let scalar = Select { Expression.scalarSubquery(query) }
    #expect(throws: SQLError.unsupportedFeature(.expressionSubqueries)) { try scalar.emit(profile: .f2a) }
    let output = try scalar.emit(profile: .f2b)
    #expect(output.sql == "SELECT (SELECT ?1 AS \"n\" UNION ALL SELECT ?2)")
    #expect(output.bindings == [.integer(1), .integer(2)])
    #expect(try scalar.emit(profile: .f2b, limits: SQLLimits(nodes: 10, depth: 3)).bindings == [.integer(1), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try scalar.emit(profile: .f2b, limits: SQLLimits(nodes: 9)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try scalar.emit(profile: .f2b, limits: SQLLimits(depth: 2)) }
    let source = Select { AllColumns() }.from(query, as: Identifier("q"))
    #expect(try source.emit(profile: .f2b).sql == "SELECT * FROM (SELECT ?1 AS \"n\" UNION ALL SELECT ?2) AS \"q\"")
    let joined = Select { AllColumns() }.from(TableReference(QualifiedName("t")))
        .join(.cross, query, as: Identifier("q"), constraint: .none)
    #expect(try joined.emit(profile: .f2b).sql.hasSuffix(" CROSS JOIN (SELECT ?1 AS \"n\" UNION ALL SELECT ?2) AS \"q\""))
    let membership = Select { Bind(.integer(2)).inSubquery(query) }
    #expect(try membership.emit(profile: .f2b).bindings == [.integer(2), .integer(1), .integer(2)])
    let values: Query = .values(ValuesQuery([[.bind(.integer(1)), .bind(.integer(2))]]))
    let row = RowValue([.bind(.integer(1)), .bind(.integer(2))])
    #expect(try Select { row.inSubquery(values) }.emit(profile: .f2b).sql == "SELECT ((?1, ?2) IN (VALUES (?3, ?4)))")
    #expect(try Select { Expression.exists(values) }.emit(profile: .f2b).sql == "SELECT EXISTS (VALUES (?1, ?2))")
    #expect(try query.emit(profile: .f2b).bindings == [.integer(1), .integer(2)])
    var shared = Expression.literal(.integer(1))
    for _ in 0..<20 {
        let previous = shared
        let branch = Select { previous }
        shared = .scalarSubquery(.compound(CompoundSelect(branch).appending(.unionAll, branch)))
    }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try Select { shared }.emit(profile: .f2b) }
}

@Test
func f2bRecursiveWithSharesGraphBudgetsAndBindings() throws {
    let n = Expression.column(QualifiedName("n"))
    let seed = Select { Bind(.integer(1)) }
    let step = Select { n.adding(Literal(.integer(1))) }.from(TableReference(QualifiedName("cnt")))
        .where(n.lessThan(Bind(.integer(5))))
    let body = CompoundSelect(seed).appending(.unionAll, step)
    let cte = CommonTableExpression(Identifier("cnt"), columns: [Identifier("n")], body: .compound(body))
    let resultQuery = Select { n }.from(TableReference(QualifiedName("cnt"))).orderBy([OrderingTerm(.expression(n))])
    let query = WithSelect([cte], recursive: true, body: resultQuery)
    #expect(throws: SQLError.unsupportedFeature(.withSelect)) { try query.emit(profile: .f2a) }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 21, depth: 3))
    #expect(output.sql == "WITH RECURSIVE \"cnt\" (\"n\") AS (SELECT ?1 UNION ALL SELECT (\"n\" + 1) FROM \"cnt\" WHERE (\"n\" < ?2)) SELECT \"n\" FROM \"cnt\" ORDER BY \"n\"")
    #expect(output.bindings == [.integer(1), .integer(5)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 20)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 1)) }
    #expect(throws: SQLError.emptyCTEList) { try WithSelect([], body: resultQuery).emit(profile: .f2b) }
    let bad = CommonTableExpression(Identifier("x"), columns: [], body: .select(seed))
    #expect(throws: SQLError.emptyCTEColumns) { try WithSelect([bad], body: resultQuery).emit(profile: .f2b) }
    let invalidBody = seed.where(.literal(.integer(1))).where(.literal(.integer(1)))
    let invalidCTE = CommonTableExpression(Identifier("secret"), body: .select(invalidBody))
    #expect(invalidCTE.body == nil)
    #expect(throws: SQLError.duplicateClause(.where)) { try WithSelect([invalidCTE], body: resultQuery).emit(profile: .f2b) }
    let tooManyColumns = CommonTableExpression(Identifier("x"), columns: Array(repeating: Identifier("n"), count: 4_097), body: .select(seed))
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try WithSelect([tooManyColumns], body: resultQuery).emit(profile: .f2b) }
    let many = Array(repeating: cte, count: 4_097)
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try WithSelect(many, body: resultQuery).emit(profile: .f2b) }
    let heavy = Select(Array(repeating: .expression(.literal(.integer(1)), alias: nil), count: 4_096))
    let heavyCTE = CommonTableExpression(Identifier("x"), body: .select(heavy))
    #expect(throws: SQLError.limitExceeded(.nodes)) { try WithSelect(Array(repeating: heavyCTE, count: 20), body: resultQuery).emit(profile: .f2b) }
}

@Test
func f2bValuesCompoundTermsPreserveOrderAndPlacementRules() throws {
    let values = ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]])
    let select = Select { Bind(.integer(3)) }
    let query = CompoundSelect(values).appending(.unionAll, select)
        .orderBy([OrderingTerm(.ordinal(1), direction: .descending)]).limit(.bind(.integer(2)))
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 11, clauseItems: 2))
    #expect(output.sql == "VALUES (?1), (?2) UNION ALL SELECT ?3 ORDER BY 1 DESC LIMIT ?4")
    #expect(output.bindings == [.integer(1), .integer(2), .integer(3), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 10)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 3)) }
    let lastValues = CompoundSelect(select).appending(.unionAll, values)
    #expect(try lastValues.emit(profile: .f2b).sql == "SELECT ?1 UNION ALL VALUES (?2), (?3)")
    #expect(throws: SQLError.invalidCompoundSelect) { try lastValues.orderBy([OrderingTerm(.ordinal(1))]).emit(profile: .f2b) }
    #expect(throws: SQLError.invalidCompoundSelect) { try lastValues.limit(.literal(.integer(1))).emit(profile: .f2b) }
    let mixed = CompoundSelect(select).appending(.unionAll, values).appending(.except, select)
    #expect(mixed.terms.count == 1)
    #expect(mixed.contributions.count == 2)
    #expect(throws: SQLError.emptyValues) { try CompoundSelect(select).appending(.union, ValuesQuery([])).emit(profile: .f2b) }
    #expect(throws: SQLError.unsupportedFeature(.compoundSelect)) { try query.emit(profile: .f2a) }
}

@Test
func f2bValuesJoinSharesOrderAndBudgets() throws {
    let a = Expression.column(QualifiedName([Identifier("a"), Identifier("n")]))
    let v = Expression.column(QualifiedName([Identifier("v"), Identifier("column1")]))
    let values = ValuesQuery([[.bind(.integer(2))], [.bind(.integer(3))]])
    let query = Select { a; v }.from(TableReference(QualifiedName("numbers"), alias: Identifier("a")))
        .join(.left, values, as: Identifier("v"), constraint: .on(a.eq(v)))
    #expect(throws: SQLError.unsupportedFeature(.derivedSources)) { try query.emit(profile: .f2a) }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 16, depth: 2))
    #expect(output.sql == "SELECT \"a\".\"n\", \"v\".\"column1\" FROM \"numbers\" AS \"a\" LEFT JOIN (VALUES (?1), (?2)) AS \"v\" ON (\"a\".\"n\" = \"v\".\"column1\")")
    #expect(output.bindings == [.integer(2), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 15)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 1)) }
    let invalid = Select { AllColumns() }.from(TableReference(QualifiedName("a")))
        .join(.cross, ValuesQuery([]), as: Identifier("v"), constraint: .none)
    #expect(throws: SQLError.emptyValues) { try invalid.emit(profile: .f2b) }
}

@Test
func f2bValuesFromSourceSharesBudgetsAndBindings() throws {
    let values = ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))], [.bind(.integer(2)), .bind(.text("y"))]])
    let column = Expression.column(QualifiedName([Identifier("v"), Identifier("column1")]))
    let query = Select { Bind(.integer(9)); column }.from(values, as: Identifier("v"))
    #expect(throws: SQLError.unsupportedFeature(.derivedSources)) { try query.emit(profile: .f2a) }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 13, depth: 2, clauseItems: 2))
    #expect(output.sql == "SELECT ?1, \"v\".\"column1\" FROM (VALUES (?2, ?3), (?4, ?5)) AS \"v\"")
    #expect(output.bindings == [.integer(9), .integer(1), .text("x"), .integer(2), .text("y")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 12)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 4)) }
    #expect(throws: SQLError.emptyValues) { try Select { AllColumns() }.from(ValuesQuery([]), as: Identifier("v")).emit(profile: .f2b) }
    #expect(throws: SQLError.duplicateClause(.from)) { try query.from(values, as: Identifier("w")).emit(profile: .f2b) }
    var nested = Select { Literal(.integer(1)) }
    for _ in 0..<10_000 {
        let value = Expression.scalarSubquery(nested)
        nested = Select { AllColumns() }.from(ValuesQuery([[value]]), as: Identifier("v"))
    }
    #expect(throws: SQLError.limitExceeded(.depth)) { try nested.emit(profile: .f2b) }
    var shared = Select { Literal(.integer(1)) }
    for _ in 0..<20 {
        let value = Expression.scalarSubquery(shared)
        shared = Select { value; value }.from(ValuesQuery([[value, value]]), as: Identifier("v"))
    }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try shared.emit(profile: .f2b) }
}

@Test
func f2bValuesRowsPreserveOrderWidthAndBudgets() throws {
    let query = ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))], [.bind(.integer(2)), .bind(.text("y"))]])
    #expect(throws: SQLError.unsupportedFeature(.valuesQuery)) { try query.emit(profile: .f2a) }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 7, clauseItems: 2))
    #expect(output.sql == "VALUES (?1, ?2), (?3, ?4)")
    #expect(output.bindings == [.integer(1), .text("x"), .integer(2), .text("y")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try query.emit(profile: .f2b, limits: SQLLimits(clauseItems: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 3)) }
    #expect(throws: SQLError.emptyValues) { try ValuesQuery([]).emit(profile: .f2b) }
    #expect(throws: SQLError.emptyValues) { try ValuesQuery([[]]).emit(profile: .f2b) }
    #expect(throws: SQLError.mismatchedValuesWidth) {
        try ValuesQuery([[.literal(.integer(1))], [.literal(.integer(1)), .literal(.integer(2))]]).emit(profile: .f2b)
    }
    let invalid = Expression.column(QualifiedName([]))
    #expect(throws: SQLError.invalidQualification(.column, components: 0)) {
        try ValuesQuery([[invalid], [.literal(.integer(1))]]).emit(profile: .f2b)
    }
    let heavy = Expression.literal(.integer(1))
    let wide = Array(repeating: heavy, count: 4_096)
    #expect(throws: SQLError.limitExceeded(.nodes)) {
        try ValuesQuery(Array(repeating: wide, count: 25)).emit(profile: .f2b)
    }
}

@Test
func f2bCompoundOrderingAndLimitApplyToWholeStatement() throws {
    let query = CompoundSelect(Select { Bind(.integer(1)) }).appending(.unionAll, Select { Bind(.integer(2)) })
        .orderBy([OrderingTerm(.ordinal(1), direction: .descending)])
        .limit(.bind(.integer(1)), offset: .bind(.integer(0)))
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 10, clauseItems: 2))
    #expect(output.sql == "SELECT ?1 UNION ALL SELECT ?2 ORDER BY 1 DESC LIMIT ?3 OFFSET ?4")
    #expect(output.bindings == [.integer(1), .integer(2), .integer(1), .integer(0)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 9)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 3)) }
    #expect(throws: SQLError.duplicateClause(.orderBy)) {
        try query.orderBy([OrderingTerm(.ordinal(1))]).emit(profile: .f2b)
    }
    #expect(throws: SQLError.duplicateClause(.limit)) { try query.limit(.literal(.integer(1))).emit(profile: .f2b) }
    let badOrdinal = CompoundSelect(Select { Literal(.integer(1)) }).appending(.union, Select { Literal(.integer(2)) })
        .orderBy([OrderingTerm(.ordinal(2))])
    #expect(throws: SQLError.invalidOrderOrdinal) { try badOrdinal.emit(profile: .f2b) }
    let empty = CompoundSelect(Select { Literal(.integer(1)) }).appending(.union, Select { Literal(.integer(2)) }).orderBy([])
    #expect(throws: SQLError.emptyClause(.orderBy)) { try empty.emit(profile: .f2b) }
}

@Test
func f2bCompoundSelectPreservesOrderAndSharedBudgets() throws {
    let first = Select { Bind(.integer(1)) }
    let second = Select { Bind(.integer(2)) }
    let query = CompoundSelect(first).appending(.unionAll, second)
    #expect(throws: SQLError.unsupportedFeature(.compoundSelect)) { try query.emit() }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 7, clauseItems: 2))
    #expect(output.sql == "SELECT ?1 UNION ALL SELECT ?2")
    #expect(output.bindings == [.integer(1), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 6)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try query.emit(profile: .f2b, limits: SQLLimits(clauseItems: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 1)) }
    #expect(throws: SQLError.invalidCompoundSelect) { try CompoundSelect(first).emit(profile: .f2b) }
    let ordered = first.orderBy([OrderingTerm(.ordinal(1))])
    #expect(throws: SQLError.invalidCompoundSelect) { try CompoundSelect(ordered).appending(.union, second).emit(profile: .f2b) }
    #expect(throws: SQLError.invalidCompoundSelect) { try CompoundSelect(first).appending(.union, second.limit(.literal(.integer(1)))).emit(profile: .f2b) }
    let invalid = first.where(.literal(.integer(1))).where(.literal(.integer(1)))
    #expect(throws: SQLError.duplicateClause(.where)) { try CompoundSelect(first).appending(.except, invalid).emit(profile: .f2b) }
    var repeated = CompoundSelect(first)
    for _ in 0..<5_000 { repeated = repeated.appending(.unionAll, second) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try repeated.emit(profile: .f2b) }
    let heavy = Select(Array(repeating: .expression(.literal(.integer(1)), alias: nil), count: 4_096))
    var multiplied = CompoundSelect(heavy)
    for _ in 0..<20 { multiplied = multiplied.appending(.unionAll, heavy) }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try multiplied.emit(profile: .f2b) }
}

@Test
func f2bDerivedJoinsPreserveMixedOrderAndBudgets() throws {
    let a = Expression.column(QualifiedName([Identifier("a"), Identifier("n")]))
    let q = Expression.column(QualifiedName([Identifier("q"), Identifier("n")]))
    let inner = Select { Bind(.integer(2)).as("n") }
    let base = Select { Bind(.integer(9)); a; q }.from(TableReference(QualifiedName("numbers"), alias: Identifier("a")))
        .join(.left, inner, as: Identifier("q"), constraint: .on(a.eq(q)))
    #expect(throws: SQLError.unsupportedFeature(.derivedSources)) { try base.emit(profile: .f2a) }
    let result = try base.emit(profile: .f2b, limits: SQLLimits(nodes: 16, depth: 2))
    #expect(result.sql == "SELECT ?1, \"a\".\"n\", \"q\".\"n\" FROM \"numbers\" AS \"a\" LEFT JOIN (SELECT ?2 AS \"n\") AS \"q\" ON (\"a\".\"n\" = \"q\".\"n\")")
    #expect(result.bindings == [.integer(9), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try base.emit(profile: .f2b, limits: SQLLimits(nodes: 15)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try base.emit(profile: .f2b, limits: SQLLimits(depth: 1)) }
    let mixed = base.join(Join(.cross, TableReference(QualifiedName("other")), constraint: .none))
        .join(.cross, inner, as: Identifier("r"), constraint: .none)
    #expect(mixed.joins.count == 1)
    #expect(mixed.joinContributions.count == 3)
    #expect(try mixed.emit(profile: .f2b).sql.hasSuffix(" CROSS JOIN \"other\" CROSS JOIN (SELECT ?3 AS \"n\") AS \"r\""))
    let withoutFrom = Select { Literal(.integer(1)) }.join(.cross, inner, as: Identifier("q"), constraint: .none)
    #expect(throws: SQLError.joinWithoutFrom) { try withoutFrom.emit(profile: .f2b) }
    let invalid = Select { Literal(.integer(1)) }.from(TableReference(QualifiedName("a")))
        .join(.natural, inner, as: Identifier("q"), constraint: .on(a.eq(q)))
    #expect(throws: SQLError.invalidJoinConstraint) { try invalid.emit(profile: .f2b) }
}

@Test
func f2aRegisteredScalarFunctionIsQuotedAndSignatureChecked() throws {
    let function = RegisteredScalarFunction(Identifier("user\"fn"), minimumArguments: 2, maximumArguments: 2)
    let query = Select { Expression.call(function, [.bind(.integer(1)), .bind(.text("x"))]) }
    #expect(throws: SQLError.unsupportedFeature(.registeredScalarFunctions)) { try query.emit() }
    let output = try query.emit(profile: .f2a)
    #expect(output.sql == "SELECT \"user\"\"fn\"(?1, ?2)")
    #expect(output.bindings == [.integer(1), .text("x")])
    #expect(throws: SQLError.invalidRegisteredFunctionArity) {
        try Select { Expression.call(function, [.literal(.integer(1))]) }.emit(profile: .f2a)
    }
    let invalid = RegisteredScalarFunction(Identifier("secret"), minimumArguments: 2, maximumArguments: 1)
    #expect(throws: SQLError.invalidRegisteredFunctionSignature) {
        try Select { Expression.call(invalid, []) }.emit(profile: .f2a)
    }
    let negative = RegisteredScalarFunction(Identifier("secret"), minimumArguments: -1)
    #expect(throws: SQLError.invalidRegisteredFunctionSignature) {
        try Select { Expression.call(negative, []) }.emit(profile: .f2a)
    }
    let badName = RegisteredScalarFunction(Identifier("bad\0name"), minimumArguments: 0, maximumArguments: 0)
    #expect(throws: SQLError.nulInIdentifier) { try Select { Expression.call(badName, []) }.emit(profile: .f2a) }
    let variadic = RegisteredScalarFunction(Identifier("f"), minimumArguments: 0)
    #expect(try Select { Expression.call(variadic, []) }.emit(profile: .f2a).sql == "SELECT \"f\"()")
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2a, limits: SQLLimits(bindings: 1)) }
}

@Test
func f2bDerivedSourceSharesBudgetsAndClauseOrder() throws {
    let inner = Select { Bind(.integer(7)).as("n") }
    let value = Expression.column(QualifiedName([Identifier("q"), Identifier("n")]))
    let query = Select { Bind(.integer(3)); value }.from(inner, as: Identifier("q"))
    #expect(throws: SQLError.unsupportedFeature(.derivedSources)) { try query.emit(profile: .f2a) }
    let output = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 9, depth: 2))
    #expect(output.sql == "SELECT ?1, \"q\".\"n\" FROM (SELECT ?2 AS \"n\") AS \"q\"")
    #expect(output.bindings == [.integer(3), .integer(7)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 1)) }
    let joined = query.join(Join(.cross, TableReference(QualifiedName("other")), constraint: .none))
    #expect(try joined.emit(profile: .f2b).sql.hasSuffix(" AS \"q\" CROSS JOIN \"other\""))
    let repeated = query.from(TableReference(QualifiedName("other")))
    #expect(throws: SQLError.duplicateClause(.from)) { try repeated.emit(profile: .f2b) }
    let reversed = Select { Literal(.integer(1)) }.from(TableReference(QualifiedName("other"))).from(inner, as: Identifier("q"))
    #expect(throws: SQLError.duplicateClause(.from)) { try reversed.emit(profile: .f2b) }
    let invalid = Select { Literal(.integer(1)) }.where(Literal(.integer(1))).where(Literal(.integer(1)))
    #expect(throws: SQLError.duplicateClause(.where)) {
        try Select { AllColumns() }.from(invalid, as: Identifier("q")).emit(profile: .f2b)
    }
    var nested = Select { Literal(.integer(1)) }
    for _ in 0..<10_000 { nested = Select { AllColumns() }.from(nested, as: Identifier("q")) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try nested.emit(profile: .f2b) }
    var shared = Select { Literal(.integer(1)) }
    for _ in 0..<20 {
        let previous = shared
        let expression = Expression.scalarSubquery(previous)
        shared = Select { expression; expression }.from(previous, as: Identifier("q"))
    }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try shared.emit(profile: .f2b) }
    let badAlias = Select { AllColumns() }.from(inner, as: Identifier("bad\0alias"))
    #expect(throws: SQLError.nulInIdentifier) { try badAlias.emit(profile: .f2b) }
}

@Test
func f2bRowInSubqueryPreservesRoleOrderAndBudgets() throws {
    let row = RowValue([.bind(.integer(1)), .bind(.integer(2))])
    let subquery = Select { Bind(.integer(1)); Bind(.integer(2)) }
    let query = Select { row.inSubquery(subquery) }
    #expect(throws: SQLError.unsupportedFeature(.expressionSubqueries)) { try query.emit(profile: .f2a) }
    let result = try query.emit(profile: .f2b, limits: SQLLimits(nodes: 11, depth: 3))
    #expect(result.sql == "SELECT ((?1, ?2) IN (SELECT ?3, ?4))")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(2)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2b, limits: SQLLimits(nodes: 10)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 3)) }
    #expect(try Select { row.notInSubquery(subquery) }.emit(profile: .f2b).sql == "SELECT ((?1, ?2) NOT IN (SELECT ?3, ?4))")
    let badRow = RowValue([.literal(.integer(1))])
    let badQuery = Select { Literal(.integer(1)) }.where(Literal(.integer(1))).where(Literal(.integer(1)))
    #expect(throws: SQLError.invalidRowArity) { try Select { badRow.inSubquery(badQuery) }.emit(profile: .f2b) }
}

@Test
func f2bInSubquerySharesBudgetsAndFirstDiagnostics() throws {
    let inner = Select { Bind(.integer(2)) }.where(Bind(.integer(1)).eq(Bind(.integer(1))))
    let query = Select { Bind(.integer(2)).inSubquery(inner); Bind(.integer(3)).notInSubquery(inner) }
    #expect(throws: SQLError.unsupportedFeature(.expressionSubqueries)) { try query.emit(profile: .f2a) }
    let result = try query.emit(profile: .f2b)
    #expect(result.sql == "SELECT (?1 IN (SELECT ?2 WHERE (?3 = ?4))), (?5 NOT IN (SELECT ?6 WHERE (?7 = ?8)))")
    #expect(result.bindings == [.integer(2), .integer(2), .integer(1), .integer(1), .integer(3), .integer(2), .integer(1), .integer(1)])
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2b, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2b, limits: SQLLimits(bindings: 7)) }
    let simple = Select { Bind(.integer(1)).inSubquery(Select { Bind(.integer(1)) }) }
    #expect(try simple.emit(profile: .f2b, limits: SQLLimits(nodes: 7, depth: 3)).bindings.count == 2)
    #expect(throws: SQLError.limitExceeded(.nodes)) { try simple.emit(profile: .f2b, limits: SQLLimits(nodes: 6)) }
    let invalidValue = Expression.column(QualifiedName([]))
    let invalidQuery = Select { Literal(.integer(1)) }.where(Literal(.integer(1))).where(Literal(.integer(1)))
    let invalid = Expression.inSubquery(invalidValue, invalidQuery)
    #expect(throws: SQLError.invalidQualification(.column, components: 0)) { try Select { invalid }.emit(profile: .f2b) }
}

@Test
func f2bSubqueriesShareBindingsAndLimits() throws {
    let inner = Select { Bind(.integer(7)) }.where(Bind(.integer(1)).eq(Bind(.integer(1))))
    let statement = Select { Bind(.integer(3)); Expression.scalarSubquery(inner); Bind(.integer(9)) }
    #expect(throws: SQLError.unsupportedFeature(.expressionSubqueries)) { try statement.emit(profile: .f2a) }
    let output = try statement.emit(profile: .f2b)
    #expect(output.sql == "SELECT ?1, (SELECT ?2 WHERE (?3 = ?4)), ?5")
    #expect(output.bindings == [.integer(3), .integer(7), .integer(1), .integer(1), .integer(9)])
    #expect(throws: SQLError.limitExceeded(.depth)) { try statement.emit(profile: .f2b, limits: SQLLimits(depth: 3)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try statement.emit(profile: .f2b, limits: SQLLimits(bindings: 4)) }
    let exists = try Select { Expression.exists(Select { Literal(.integer(1)) }, negated: true) }.emit(profile: .f2b)
    #expect(exists.sql == "SELECT NOT EXISTS (SELECT 1)")
    let simple = Select { Expression.scalarSubquery(Select { Bind(.integer(7)) }) }
    #expect(try simple.emit(profile: .f2b, limits: SQLLimits(nodes: 6, depth: 3)).bindings == [.integer(7)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try simple.emit(profile: .f2b, limits: SQLLimits(nodes: 5)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try simple.emit(profile: .f2b, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try Select { Expression.exists(Select { AllColumns() }) }.emit(profile: .f2b, limits: SQLLimits(depth: 1))
    }
}

@Test
func f2bSubqueriesBoundConstructionAndKeepFirstDiagnostic() throws {
    let duplicate = Select { Literal(.integer(1)) }.where(Literal(.integer(1))).where(Literal(.integer(1)))
    let invalid = Expression.scalarSubquery(duplicate)
    #expect(throws: SQLError.duplicateClause(.where)) { try Select { invalid }.emit(profile: .f2b) }
    var expression = Expression.literal(.integer(1))
    for _ in 0..<10_000 { expression = .scalarSubquery(Select { expression }) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try Select { expression }.emit(profile: .f2b) }
    var shared = Expression.literal(.integer(1))
    for _ in 0..<20 {
        let previous = shared
        shared = .scalarSubquery(Select { previous; previous })
    }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try Select { shared }.emit(profile: .f2b) }
}

@Test
func f2bExtendedJoinsEnforceKindsAndConstraints() throws {
    let left = TableReference(QualifiedName("a"))
    let right = TableReference(QualifiedName("b"))
    let condition = Expression.binary(.column(QualifiedName("x")), .equal, .bind(.integer(2)))
    let constrained: [JoinKind] = [.leftOuter, .right, .rightOuter, .full, .fullOuter]
    for kind in constrained {
        let query = Select { Literal(.integer(1)) }.from(left).join(Join(kind, right, constraint: .on(condition)))
        #expect(throws: SQLError.unsupportedFeature(.extendedJoins)) { try query.emit(profile: .f2a) }
        let result = try query.emit(profile: .f2b)
        #expect(result.sql == "SELECT 1 FROM \"a\" \(kind.rawValue) \"b\" ON (\"x\" = ?1)")
        #expect(result.bindings == [.integer(2)])
        let invalid = Select { Literal(.integer(1)) }.from(left).join(Join(kind, right, constraint: .none))
        #expect(throws: SQLError.invalidJoinConstraint) { try invalid.emit(profile: .f2b) }
    }
    let natural: [JoinKind] = [.natural, .naturalLeft, .naturalRight, .naturalFull]
    for kind in natural {
        let query = Select { Literal(.integer(1)) }.from(left).join(Join(kind, right, constraint: .none))
        #expect(throws: SQLError.unsupportedFeature(.extendedJoins)) { try query.emit() }
        #expect(try query.emit(profile: .f2b).sql == "SELECT 1 FROM \"a\" \(kind.rawValue) \"b\"")
        let invalid = Select { Literal(.integer(1)) }.from(left).join(Join(kind, right, constraint: .on(condition)))
        #expect(throws: SQLError.invalidJoinConstraint) { try invalid.emit(profile: .f2b) }
    }
}

@Test
func f2bCommaSeparatesSourcesInOrder() throws {
    let a = TableReference(QualifiedName("a"))
    let b = TableReference(QualifiedName("b"), alias: Identifier("x"))
    let values = ValuesQuery([[.bind(.integer(1))]])
    let condition = Expression.binary(.column(QualifiedName("n")), .equal, .bind(.integer(2)))
    let query = Select { AllColumns() }.from(a)
        .join(Join(.comma, b, constraint: .none))
        .join(.comma, values, as: Identifier("v"), constraint: .none)
        .join(Join(.left, a, constraint: .on(condition)))
        .where(.binary(.column(QualifiedName("m")), .equal, .bind(.integer(3))))
    let result = try query.emit(profile: .f2b)
    #expect(result.sql == "SELECT * FROM \"a\", \"b\" AS \"x\", (VALUES (?1)) AS \"v\" LEFT JOIN \"a\" ON (\"n\" = ?2) WHERE (\"m\" = ?3)")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(3)])
    #expect(try query.emit(profile: .f2b, limits: SQLLimits(sqlBytes: result.sql.utf8.count)).sql == result.sql)
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) {
        try query.emit(profile: .f2b, limits: SQLLimits(sqlBytes: result.sql.utf8.count - 1))
    }
}

@Test
func f2bCommaRejectsConstraintsAndOtherProfiles() throws {
    let a = TableReference(QualifiedName("a"))
    let base = Select { AllColumns() }.from(a)
    #expect(throws: SQLError.unsupportedFeature(.extendedJoins)) {
        try base.join(Join(.comma, a, constraint: .none)).emit()
    }
    for constraint in [JoinConstraint.on(.bind(.integer(1))), .using([Identifier("n")])] {
        #expect(throws: SQLError.invalidJoinConstraint) {
            try base.join(Join(.comma, a, constraint: constraint)).emit(profile: .f2b)
        }
    }
    #expect(throws: SQLError.joinWithoutFrom) {
        try Select { AllColumns() }.join(Join(.comma, a, constraint: .none)).emit(profile: .f2b)
    }
}

@Test
func f2bJoinGroupsKeepTheirOwnJoins() throws {
    let a = TableReference(QualifiedName("a"))
    let b = TableReference(QualifiedName("b"), alias: Identifier("x"))
    let on = JoinConstraint.on(.binary(.column(QualifiedName("n")), .equal, .bind(.integer(1))))
    let values = Query.values(ValuesQuery([[.bind(.integer(2))]]))
    let inner = JoinGroup(values, as: Identifier("v")).join(Join(.comma, b, constraint: .none))
    let group = JoinGroup(b).join(Join(.inner, a, constraint: on)).join(.cross, inner, constraint: .none)
    let query = Select { AllColumns() }.from(a).join(.left, group, constraint: .using([Identifier("n")]))
        .where(.binary(.column(QualifiedName("m")), .equal, .bind(.integer(3))))
    let result = try query.emit(profile: .f2b)
    #expect(result.sql == #"SELECT * FROM "a" LEFT JOIN ("b" AS "x" INNER JOIN "a" ON ("n" = ?1) CROSS JOIN ((VALUES (?2)) AS "v", "b" AS "x")) USING ("n") WHERE ("m" = ?3)"#)
    #expect(result.bindings == [.integer(1), .integer(2), .integer(3)])
    #expect(try query.emit(profile: .duckDB2).sql.contains(#"((VALUES (?2)) AS "v"("column1") CROSS JOIN "b" AS "x")"#))
    #expect(throws: SQLError.unsupportedFeature(.extendedJoins)) { try query.emit() }
    let size = result.sql.utf8.count
    #expect(try query.emit(profile: .f2b, limits: SQLLimits(sqlBytes: size)).sql == result.sql)
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try query.emit(profile: .f2b, limits: SQLLimits(sqlBytes: size - 1)) }
}

@Test
func f2bJoinGroupsCheckConstraintsAndDepth() throws {
    let a = TableReference(QualifiedName("a"))
    let base = Select { AllColumns() }.from(a)
    #expect(throws: SQLError.invalidJoinConstraint) {
        try base.join(.left, JoinGroup(a), constraint: .none).emit(profile: .f2b)
    }
    #expect(throws: SQLError.invalidJoinConstraint) {
        try base.join(.cross, JoinGroup(a).join(Join(.inner, a, constraint: .none)), constraint: .none).emit(profile: .f2b)
    }
    #expect(throws: SQLError.invalidQualification(.table, components: 0)) {
        try base.join(.cross, JoinGroup(TableReference(QualifiedName([] as [Identifier]))), constraint: .none).emit(profile: .f2b)
    }
    #expect(throws: SQLError.joinWithoutFrom) {
        try Select { AllColumns() }.join(.cross, JoinGroup(a), constraint: .none).emit(profile: .f2b)
    }
    var group = JoinGroup(a)
    for _ in 0..<10 { group = JoinGroup(a).join(.cross, group, constraint: .none) }
    let nested = base.join(.cross, group, constraint: .none)
    #expect(try nested.emit(profile: .f2b).sql.hasSuffix(String(repeating: ")", count: 11)))
    #expect(try nested.emit(profile: .f2b, limits: SQLLimits(depth: 12)).sql.isEmpty == false)
    #expect(throws: SQLError.limitExceeded(.depth)) { try nested.emit(profile: .f2b, limits: SQLLimits(depth: 11)) }
    for _ in 0..<SyntaxLimits.maximumDepth { group = JoinGroup(a).join(.cross, group, constraint: .none) }
    #expect(group.diagnostic == .limitExceeded(.depth))
}

@Test
func f2bTableIndexPreservesQuotingAliasAndProfile() throws {
    let source = TableReference(QualifiedName([Identifier("main"), Identifier("expression_data")]),
                                alias: Identifier("e"), index: .indexedBy(Identifier("index\"name")))
    let query = Select { Bind(.integer(4)) }.from(source)
    #expect(throws: SQLError.unsupportedFeature(.tableIndex)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.tableIndex)) { try query.emit(profile: .f2a) }
    #expect(throws: SQLError.unsupportedFeature(.tableIndex)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2b)
    #expect(result.sql == "SELECT ?1 FROM \"main\".\"expression_data\" AS \"e\" INDEXED BY \"index\"\"name\"")
    #expect(result.bindings == [.integer(4)])
    let noIndex = Select { Literal(.integer(1)) }.from(TableReference(QualifiedName("t"), index: .notIndexed))
    #expect(try noIndex.emit(profile: .f2b).sql == "SELECT 1 FROM \"t\" NOT INDEXED")
    let invalid = Select { Literal(.integer(1)) }.from(TableReference(QualifiedName("t"), index: .indexedBy(Identifier("bad\0name"))))
    #expect(throws: SQLError.nulInIdentifier) { try invalid.emit(profile: .f2b) }
    let joined = Select { Literal(.integer(1)) }.from(TableReference(QualifiedName("t")))
        .join(Join(.cross, TableReference(QualifiedName("u"), index: .notIndexed), constraint: .none))
    #expect(try joined.emit(profile: .f2b).sql == "SELECT 1 FROM \"t\" CROSS JOIN \"u\" NOT INDEXED")
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) { try query.emit(profile: .f2b, limits: SQLLimits(sqlBytes: 20)) }
}

@Test
func f2aRowBetweenPreservesBoundsAndOccurrences() throws {
    let value = RowValue([.bind(.integer(1)), .bind(.integer(2))])
    let lower = RowValue([.bind(.integer(1)), .bind(.integer(1))])
    let upper = RowValue([.bind(.integer(1)), .bind(.integer(3))])
    let query = Select { value.between(lower, and: upper) }
    #expect(throws: SQLError.unsupportedFeature(.rowBetween)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.rowBetween)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a, limits: SQLLimits(nodes: 12, depth: 3))
    #expect(result.sql == "SELECT ((?1, ?2) BETWEEN (?3, ?4) AND (?5, ?6))")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(1), .integer(1), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2a, limits: SQLLimits(nodes: 11)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2a, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2a, limits: SQLLimits(bindings: 5)) }
    let distinct = try Select { value.compared(.isDistinctFrom, to: lower) }.emit(profile: .f2a)
    #expect(distinct.sql == "SELECT ((?1, ?2) IS DISTINCT FROM (?3, ?4))")
}

@Test
func f2aRowMembershipPreservesOrderAndEmptyLists() throws {
    let lhs = RowValue([.bind(.integer(1)), .bind(.integer(2))])
    let a = RowValue([.bind(.integer(1)), .bind(.integer(2))])
    let b = RowValue([.bind(.integer(3)), .bind(.integer(4))])
    let query = Select { lhs.inRows([a, b]) }
    #expect(throws: SQLError.unsupportedFeature(.rowMembership)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.rowMembership)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a, limits: SQLLimits(nodes: 12, depth: 3))
    #expect(result.sql == "SELECT ((?1, ?2) IN ((?3, ?4), (?5, ?6)))")
    #expect(result.bindings == [.integer(1), .integer(2), .integer(1), .integer(2), .integer(3), .integer(4)])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2a, limits: SQLLimits(nodes: 11)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2a, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2a, limits: SQLLimits(bindings: 5)) }
    let empty = try Select { lhs.notInRows([]) }.emit(profile: .f2a)
    #expect(empty.sql == "SELECT ((?1, ?2) NOT IN ())")
    #expect(empty.bindings == [.integer(1), .integer(2)])
}

@Test
func f2aRowComparisonRequiresProfileAndPreservesOccurrenceOrder() throws {
    let lhs = RowValue([.bind(.integer(1)), .bind(.text("left"))])
    let rhs = RowValue([.bind(.integer(2)), .bind(.text("right"))])
    let query = Select { lhs.compared(.lessThan, to: rhs) }
    #expect(throws: SQLError.unsupportedFeature(.rowComparisons)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.rowComparisons)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a, limits: SQLLimits(nodes: 9, depth: 3))
    #expect(result.sql == "SELECT ((?1, ?2) < (?3, ?4))")
    #expect(result.bindings == [.integer(1), .text("left"), .integer(2), .text("right")])
    #expect(throws: SQLError.limitExceeded(.nodes)) { try query.emit(profile: .f2a, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2a, limits: SQLLimits(depth: 2)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try query.emit(profile: .f2a, limits: SQLLimits(clauseItems: 1)) }
}

@Test
func f2aMatchRequiresProfileAndPreservesBindings() throws {
    let table = Expression.column(QualifiedName("docs_fts"))
    let query = Select {
        table.matches(Bind(.text("apple")))
        table.notMatches(Bind(.text("pear")))
    }
    #expect(throws: SQLError.unsupportedFeature(.matchOperators)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.matchOperators)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let output = try query.emit(profile: .f2a)
    #expect(output.sql == "SELECT (\"docs_fts\" MATCH ?1), (\"docs_fts\" NOT MATCH ?2)")
    #expect(output.bindings == [.text("apple"), .text("pear")])
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2a, limits: SQLLimits(bindings: 1)) }
}

@Test
func f2aRegexpRequiresProfileAndPreservesBindings() throws {
    let query = Select {
        Bind(.text("abc")).regexp(Bind(.text("^a")))
        Bind(.text("xyz")).notRegexp(Bind(.text("^a")))
    }
    #expect(throws: SQLError.unsupportedFeature(.regexpOperators)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.regexpOperators)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let output = try query.emit(profile: .f2a)
    #expect(output.sql == "SELECT (?1 REGEXP ?2), (?3 NOT REGEXP ?4)")
    #expect(output.bindings == [.text("abc"), .text("^a"), .text("xyz"), .text("^a")])
    #expect(throws: SQLError.limitExceeded(.depth)) { try query.emit(profile: .f2a, limits: SQLLimits(depth: 1)) }
    #expect(throws: SQLError.limitExceeded(.bindings)) { try query.emit(profile: .f2a, limits: SQLLimits(bindings: 3)) }
}

@Test
func likelihoodRequiresNativeCompatibleProbabilityLiteral() throws {
    let value = Expression.bind(.integer(7))
    for probability in [0.0, 0.5, 1.0] {
        let query = Select { Expression.call(.likelihood, [value, .literal(.real(probability))]) }
        #expect(try query.emit(profile: .f2a).bindings == [.integer(7)])
        #expect(throws: SQLError.unsupportedFeature(.scalarFunctions)) { try query.emit() }
    }
    let invalid: [Expression] = [
        .literal(.integer(0)), .literal(.integer(1)), .bind(.real(0.5)),
        .literal(.real(-0.0)), .literal(.real(-0.1)), .literal(.real(1.1)),
        .literal(.real(.nan)), .literal(.text("0.5")),
        .unary(.plus, .literal(.real(0.5))),
    ]
    for probability in invalid {
        let query = Select { Expression.call(.likelihood, [value, probability]) }
        #expect(throws: SQLError.invalidLikelihoodProbability) { try query.emit(profile: .f2a) }
    }
    #expect(!SQLError.invalidLikelihoodProbability.description.contains("0.5"))
}

@Test
func f2aJSONOperatorsRequireProfileAndPreserveBindings() throws {
    let document = Bind(.text("{\"a\":\"x\"}"))
    let query = Select {
        document.jsonText(at: Bind(.text("a")))
        document.jsonValue(at: Bind(.text("a")))
    }
    #expect(throws: SQLError.unsupportedFeature(.jsonOperators)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.jsonOperators)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let output = try query.emit(profile: .f2a)
    #expect(output.sql == "SELECT (?1 -> ?2), (?3 ->> ?4)")
    #expect(output.bindings == [.text("{\"a\":\"x\"}"), .text("a"), .text("{\"a\":\"x\"}"), .text("a")])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 3))
    }
}

@Test
func f2aCastUsesClosedTypesAndPreservesBindings() throws {
    let query = Select {
        Bind(.text("12.9")).cast(as: .integer)
        Expression.cast(.bind(.text("7")), as: .real)
        Literal(.integer(1)).cast(as: .text)
        Literal(.text("abc")).cast(as: .blob)
        Literal(.text("123")).cast(as: .numeric)
    }
    #expect(throws: SQLError.unsupportedFeature(.castExpression)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.castExpression)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let output = try query.emit(profile: .f2a)
    #expect(output.sql == "SELECT CAST(?1 AS INTEGER), CAST(?2 AS REAL), CAST(1 AS TEXT), CAST('abc' AS BLOB), CAST('123' AS NUMERIC)")
    #expect(output.bindings == [.text("12.9"), .text("7")])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 1))
    }
}

@Test
func f2aCasePreservesArmsAndBindingOrder() throws {
    let value = Expression.caseExpression(
        base: .bind(.integer(2)),
        arms: [CaseArm(.bind(.integer(1)), then: .bind(.text("one")))],
        otherwise: .bind(.text("other"))
    )
    let query = Select { value }
    #expect(throws: SQLError.unsupportedFeature(.caseExpression)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.caseExpression)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let output = try query.emit(profile: .f2a, limits: SQLLimits(nodes: 8))
    #expect(output.sql == "SELECT (CASE ?1 WHEN ?2 THEN ?3 ELSE ?4 END)")
    #expect(output.bindings == [.integer(2), .integer(1), .text("one"), .text("other")])
    #expect(throws: SQLError.limitExceeded(.nodes)) {
        try query.emit(profile: .f2a, limits: SQLLimits(nodes: 7))
    }
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 3))
    }
}

@Test
func f2aKeywordsRequireExplicitProfileAndPreserveSpelling() throws {
    let query = Select {
        Expression.keyword(.trueLiteral)
        Expression.keyword(.falseLiteral)
        Expression.keyword(.currentDate)
        Expression.keyword(.currentTime)
        Expression.keyword(.currentTimestamp)
    }
    #expect(throws: SQLError.unsupportedFeature(.keywordExpressions)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.keywordExpressions)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a)
    #expect(result.sql == "SELECT TRUE, FALSE, CURRENT_DATE, CURRENT_TIME, CURRENT_TIMESTAMP")
    #expect(result.bindings.isEmpty)
    #expect(throws: SQLError.limitExceeded(.sqlBytes)) {
        try query.emit(profile: .f2a, limits: SQLLimits(sqlBytes: result.sql.utf8.count - 1))
    }
    #expect(try query.emit(profile: .f2a, limits: SQLLimits(sqlBytes: result.sql.utf8.count)) == result)
}

@Test
func f2aGlobPreservesPatternAndBindingOrder() throws {
    let query = Select {
        Bind(.text("abc")).glob(Bind(.text("a*")))
        Bind(.null).notGlob(Bind(.text("A?")))
    }
    #expect(throws: SQLError.unsupportedFeature(.globExpression)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.globExpression)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a)
    #expect(result.sql == "SELECT (?1 GLOB ?2), (?3 NOT GLOB ?4)")
    #expect(result.bindings == [.text("abc"), .text("a*"), .null, .text("A?")])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 3))
    }
}

@Test
func f2aLikePreservesPatternEscapeAndBindingOrder() throws {
    let query = Select {
        Bind(.text("a_b")).like(Bind(.text("a!_b")), escape: Bind(.text("!")))
        Bind(.null).notLike(Bind(.text("x%")))
    }
    #expect(throws: SQLError.unsupportedFeature(.likeExpression)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.likeExpression)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a)
    #expect(result.sql == "SELECT (?1 LIKE ?2 ESCAPE ?3), (?4 NOT LIKE ?5)")
    #expect(result.bindings == [.text("a_b"), .text("a!_b"), .text("!"), .null, .text("x%")])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 4))
    }
}

@Test
func f2aDistinctComparisonsRequireProfileAndPreserveOccurrences() throws {
    let lhs = Bind(.null)
    let query = Select {
        lhs.isDistinctFrom(Bind(.integer(1)))
        lhs.isNotDistinctFrom(Bind(.null))
    }
    #expect(throws: SQLError.unsupportedFeature(.distinctComparison)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.distinctComparison)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a)
    #expect(result.sql == "SELECT (?1 IS DISTINCT FROM ?2), (?3 IS NOT DISTINCT FROM ?4)")
    #expect(result.bindings == [.null, .integer(1), .null, .null])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try query.emit(profile: .f2a, limits: SQLLimits(bindings: 3))
    }
}

@Test
func f2aBitwiseOperatorsRequireExplicitProfileAndPreserveBindings() throws {
    let query = Select {
        Bind(.integer(6)).bitwiseAnd(Bind(.integer(3)))
        Literal(.integer(6)).bitwiseOr(Literal(.integer(3)))
        Literal(.integer(1)).shiftedLeft(by: Literal(.integer(3)))
        Literal(.integer(-8)).shiftedRight(by: Literal(.integer(2)))
    }
    #expect(throws: SQLError.unsupportedFeature(.binaryBitwise)) { try query.emit() }
    #expect(throws: SQLError.unsupportedFeature(.binaryBitwise)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 54, 1)))
    }
    let result = try query.emit(profile: .f2a)
    #expect(result.sql == "SELECT (?1 & ?2), (6 | 3), (1 << 3), (-8 >> 2)")
    #expect(result.bindings == [.integer(6), .integer(3)])
    #expect(throws: SQLError.limitExceeded(.depth)) {
        try query.emit(profile: .f2a, limits: SQLLimits(depth: 1))
    }
    let shared = Bind(.integer(6)).bitwiseAnd(Bind(.integer(3)))
    let repeated = Select { shared; shared }
    #expect(throws: SQLError.limitExceeded(.bindings)) {
        try repeated.emit(profile: .f2a, limits: SQLLimits(bindings: 3))
    }
    let repeatedResult = try repeated.emit(profile: .f2a, limits: SQLLimits(bindings: 4))
    #expect(repeatedResult.sql == "SELECT (?1 & ?2), (?3 & ?4)")
    #expect(repeatedResult.bindings == [.integer(6), .integer(3), .integer(6), .integer(3)])
}

@Test
func clausesEmitInSQLOrderWithOccurrenceBindings() throws {
    let query = Select { Bind(.text("projection")) }
        .limit(Bind(.integer(5)), offset: Bind(.integer(2)))
        .orderBy { Bind(.integer(7)).desc() }
        .having(Bind(.integer(1)))
        .groupBy { Bind(.text("group")) }
        .where(Bind(.integer(1)))
        .join(Join(.inner, TableReference(QualifiedName("other")), constraint: .on(.bind(.integer(1)))))
        .from(TableReference(QualifiedName("items")))
        .distinct()
    let result = try query.emit()
    #expect(result.sql == "SELECT DISTINCT ?1 FROM \"items\" INNER JOIN \"other\" ON ?2 WHERE ?3 GROUP BY ?4 HAVING ?5 ORDER BY ?6 DESC LIMIT ?7 OFFSET ?8")
    #expect(result.bindings == [.text("projection"), .integer(1), .integer(1), .text("group"), .integer(1), .integer(7), .integer(5), .integer(2)])
}

@Test
func quotingPreservesNamesLiteralsAndUntrustedBoundText() throws {
    let bound = "'); DROP TABLE documents; --"
    let result = try Select {
        Expression.column(QualifiedName([Identifier("d"), Identifier("a.b\";--")]))
        Literal(.text("a'b"))
        Literal(.blob([0, 0xFE, 0xFF]))
        Bind(.text(bound))
    }.from(TableReference(QualifiedName([Identifier("main"), Identifier("data")]), alias: Identifier("d"))).emit()
    #expect(result.sql == "SELECT \"d\".\"a.b\"\";--\", 'a''b', X'00FEFF', ?1 FROM \"main\".\"data\" AS \"d\"")
    #expect(result.bindings == [.text(bound)])
    #expect(!result.sql.contains(bound))
}

@Test
func representationIdentityDoesNotApplyUnicodeNormalizationOrSQLComparison() {
    let nfc = "\u{E9}"
    let nfd = "e\u{301}"
    #expect(nfc == nfd) // The Swift behavior we deliberately do not inherit.
    #expect(Identifier(nfc) != Identifier(nfd))
    #expect(Set([Identifier(nfc), Identifier(nfd)]).count == 2)
    #expect(SQLValue.text(nfc) != SQLValue.text(nfd))
    #expect(SQLValue.real(0.0) != SQLValue.real(-0.0))
    #expect(SQLValue.integer(1) != SQLValue.real(1.0))
    #expect(SQLValue.real(Double(bitPattern: 0x7ff8_0000_0000_0001)) == SQLValue.real(Double(bitPattern: 0x7ff8_0000_0000_0001)))
}

@Test
func duplicateSingletonClausesFailWithoutCombiningOrReplacing() {
    let base = Select { Literal(.integer(1)) }
    let table = TableReference(QualifiedName("items"))
    let one = Expression.literal(.integer(1))
    let term = OrderingTerm(.ordinal(1))
    let cases: [(Select, SQLClause)] = [
        (base.from(table).from(table), .from),
        (base.where(one).where(one), .where),
        (base.groupBy([one]).groupBy([one]), .groupBy),
        (base.having(one).having(one), .having),
        (base.orderBy([term]).orderBy([term]), .orderBy),
        (base.limit(one).limit(one), .limit),
        (base.distinct().distinct(), .distinct),
    ]
    for (query, clause) in cases {
        #expect(throws: SQLError.duplicateClause(clause)) { try query.emit() }
    }
    let twiceInvalid = base.where(one).where(one).distinct().distinct()
    #expect(twiceInvalid.diagnostic == .duplicateClause(.where))
}

@Test
func explicitNULLAndEmptyMembershipAndUnaryFormsSurvive() throws {
    let result = try Select {
        Literal(.null).eq(Literal(.null))
        Literal(.null).notIn([])
        Literal(.integer(-1)).negated()
        Expression.column(QualifiedName("value")).unaryPlus()
    }.emit()
    #expect(result.sql == "SELECT (NULL = NULL), (NULL NOT IN ()), (- -1), (+ \"value\")")
    #expect(result.bindings.isEmpty)
}

@Test
func ordinalsAndBindsKeepDifferentGrammar() throws {
    let base = Select { Expression.column(QualifiedName("id")) }
    #expect(try base.orderBy([OrderingTerm(.ordinal(1))]).emit().sql == "SELECT \"id\" ORDER BY 1")
    #expect(try base.orderBy([OrderingTerm(.expression(.bind(.integer(1))))]).emit().sql == "SELECT \"id\" ORDER BY ?1")
    #expect(throws: SQLError.invalidOrderOrdinal) { try base.orderBy([OrderingTerm(.ordinal(0))]).emit() }
    #expect(throws: SQLError.invalidOrderOrdinal) { try base.orderBy([OrderingTerm(.ordinal(2))]).emit() }
    // Star width is a native-schema question; the emitter cannot impose 1 here.
    #expect(try Select { AllColumns() }.orderBy([OrderingTerm(.ordinal(2))]).emit().sql == "SELECT * ORDER BY 2")
}

@Test
func functionsHaveCheckedArityAndDistinctForms() throws {
    let value = Expression.column(QualifiedName("score"))
    #expect(try Select { Expression.call(.count, [value], distinct: true) }.emit().sql == "SELECT count(DISTINCT \"score\")")
    #expect(throws: SQLError.invalidFunctionArity(.length)) {
        try Select { Expression.call(.length, []) }.emit()
    }
    #expect(throws: SQLError.invalidDistinctFunction(.coalesce)) {
        try Select { Expression.call(.coalesce, [value, .literal(.null)], distinct: true) }.emit()
    }
    #expect(throws: SQLError.invalidDistinctFunction(.maximum)) {
        try Select { Expression.call(.maximum, [value, .literal(.integer(1))], distinct: true) }.emit()
    }
}

@Test
func grammarRoleValidationRejectsIncompleteSyntax() {
    let one = Expression.literal(.integer(1))
    let base = Select { one }
    let table = TableReference(QualifiedName("items"))
    #expect(throws: SQLError.emptyClause(.projection)) { try Select([]).emit() }
    #expect(throws: SQLError.emptyClause(.groupBy)) { try base.groupBy([]).emit() }
    #expect(throws: SQLError.emptyClause(.orderBy)) { try base.orderBy([]).emit() }
    #expect(throws: SQLError.invalidQualification(.column, components: 0)) {
        try Select { Expression.column(QualifiedName([])) }.emit()
    }
    #expect(throws: SQLError.invalidQualification(.table, components: 3)) {
        try base.from(TableReference(QualifiedName([Identifier("a"), Identifier("b"), Identifier("c")]))).emit()
    }
    #expect(throws: SQLError.joinWithoutFrom) { try base.join(Join(.cross, table, constraint: .none)).emit() }
    #expect(throws: SQLError.invalidJoinConstraint) { try base.from(table).join(Join(.left, table, constraint: .none)).emit() }
    #expect(throws: SQLError.invalidJoinConstraint) { try base.from(table).join(Join(.inner, table, constraint: .using([]))).emit() }
}

@Test
func profileAdmissionIsExplicitAndIndependentOfRuntime() throws {
    let query = Select { Literal(.null) }.orderBy { Literal(.null).asc(nulls: .last) }
    #expect(throws: SQLError.unsupportedFeature(.nullsOrdering)) {
        try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 29, 0)))
    }
    #expect(try query.emit(profile: SQLiteProfile(version: SQLiteVersion(3, 30, 0))).sql.hasSuffix("NULLS LAST"))
}

@Test
func invalidPayloadsFailWithoutIncludingDataInDiagnostics() {
    let nulIdentifier = "private\u{0}identifier"
    #expect(throws: SQLError.nulInIdentifier) { try Select { Expression.column(QualifiedName(nulIdentifier)) }.emit() }
    #expect(throws: SQLError.nulInTextLiteral) { try Select { Literal(.text("private\u{0}value")) }.emit() }
    for value in [Double.infinity, -Double.infinity, Double.nan] {
        #expect(throws: SQLError.nonFiniteReal) { try Select { Bind(.real(value)) }.emit() }
        #expect(throws: SQLError.nonFiniteReal) { try Select { Literal(.real(value)) }.emit() }
    }
    #expect(!SQLError.nulInIdentifier.description.contains("private"))
}

@Test
func reusableQueryCanEmitAcrossTasksWithoutSharedState() async throws {
    let query = Select { Bind(.text("parallel")); Bind(.blob([0, 255])) }
    let expected = try query.emit()
    try await withThrowingTaskGroup(of: RenderedSQL.self) { group in
        for _ in 0..<32 { group.addTask { try query.emit() } }
        for try await actual in group { #expect(actual == expected) }
    }
}
