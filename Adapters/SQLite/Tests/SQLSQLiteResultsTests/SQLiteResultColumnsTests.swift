#if SQLiteAdapter
import SQL
import SQLSQLiteAdapter
import SQLSQLiteResults
import SQLiteSwift
import SQLiteSwiftModels
import Testing

private struct ArticleSchema: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let authorID = Field<Int64?>("author_id")
}

private struct AuthorSchema: Sendable {
    let id = Field<Int64>("id")
    let name = Field<String>("name")
}

private let articles = Table("articles", schema: ArticleSchema()).aliased(as: "a")
private let authors = Table("authors", schema: AuthorSchema()).aliased(as: "w")

private struct Article: Equatable {
    var id: Int64
    var title: String
    var author: String?
}

private func withLibrary(_ body: (SQLiteDatabase) async throws -> Void) async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { tx throws(SQLiteError) in
            _ = try tx.execute("CREATE TABLE authors (id INTEGER PRIMARY KEY, name TEXT NOT NULL)")
            _ = try tx.execute("CREATE TABLE articles (id INTEGER PRIMARY KEY, title TEXT, author_id INTEGER)")
            _ = try tx.execute("INSERT INTO authors VALUES (1, 'Ada')")
            _ = try tx.execute("INSERT INTO articles VALUES (1, 'Engines', 1), (2, 'Notes', NULL)")
        }
        try await body(db)
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func aLeftJoinReadsIntoOptionalsAndIntoAStruct() async throws {
    try await withLibrary { db in
        let columns = SQLiteResultColumns(
            .column(articles.id, as: .integer), .column(articles.title, as: .text), .optional(authors.column(\.name), as: .text))
        let select = Select { columns }.from(articles)
            .join(Join(.left, authors.reference, constraint: .on(articles.authorID.eq(authors.id))))
            .orderBy { OrderingTerm(.expression(articles.id.sqlExpression)) }
        let query = SQLiteQuery(try select.emit())
        let read = try await db.read { tx throws(SQLiteError) in
            try columns.rows(of: query, in: tx, as: Article.init)
        }
        #expect(read == [Article(id: 1, title: "Engines", author: "Ada"), Article(id: 2, title: "Notes", author: nil)])

        let tuples = try await db.read { tx throws(SQLiteError) in try columns.rows(of: query, in: tx) }
        let second: (Int64, String, String?) = tuples[1]
        #expect(second == (2, "Notes", nil))
    }
}

@Test
func expressionsKeepTheirNameAndTheirStorageClass() async throws {
    try await withLibrary { db in
        let count = AggregateCall.countAll()
        let columns = SQLiteResultColumns(.expression(count, named: "n", as: .int), .expression(Expression.call(.sum, [articles.id.sqlExpression]), named: "total", as: .optional(.integer)))
        let rendered = try Select { columns }.from(articles).emit(profile: .f2c)
        #expect(rendered.sql.contains("AS \"n\""))
        let query = SQLiteQuery(rendered)
        let rows = try await db.read { tx throws(SQLiteError) in try columns.rows(of: query, in: tx) }
        #expect(rows.count == 1 && rows[0] == (2, 3))
    }
}

@Test
func readingRefusesWhatTheDeclarationDoesNotCover() async throws {
    try await withLibrary { db in
        try await db.write { tx throws(SQLiteError) in
            _ = try tx.execute("INSERT INTO articles VALUES (3, NULL, NULL)")
        }
        let title = SQLiteResultColumns(.column(articles.title, as: .text))
        let query = SQLiteQuery(try Select { title }.from(articles).emit())
        // The declaration says String, the row holds NULL.
        let null = await #expect(throws: SQLiteError.self) {
            _ = try await db.read { tx throws(SQLiteError) in try title.rows(of: query, in: tx) }
        }
        #expect(null?.code == .invalidStoredValue)
        #expect(null?.column == "title")
        // TEXT is never turned into a number.
        let number = SQLiteResultColumns(.expression(articles.title, named: "title", as: .integer))
        #expect(throws: SQLiteError.self) { try number.decode(SQLiteRawRow(columnNames: ["title"], values: [.text([0x31])])) }
        // The statement returns fewer columns than declared.
        let two = SQLiteResultColumns(.column(articles.id, as: .integer), .column(articles.title, as: .text))
        let count = await #expect(throws: SQLiteError.self) {
            _ = try await db.read { tx throws(SQLiteError) in try two.rows(of: query, in: tx) }
        }
        #expect(count?.code == .invalidArgument)
    }
}

@Test
func returnedRowsAreReadWithTheSameColumns() async throws {
    try await withLibrary { db in
        let id = Expression.column(QualifiedName("id"))
        let columns = SQLiteResultColumns(.expression(id, named: "id", as: .integer))
        let delete = try Delete(from: QualifiedName("articles")).where(id.eq(Bind(.integer(2))))
            .returning(columns.selections).emit(profile: .f3a)
        #expect(delete.bindings.count == 1)
        let rows = try await db.write { tx throws(SQLiteError) in try tx.queryRaw(delete.sql, [.integer(2)]) }
        #expect(try rows.map { try columns.decode($0) } == [2])
    }
}
#endif
