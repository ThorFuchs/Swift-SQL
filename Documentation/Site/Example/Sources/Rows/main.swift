import SQL
import SQLSQLiteAdapter
import SQLSQLiteResults
import SQLiteSwift

struct Articles: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let authorID = Field<Int64?>("author_id")
}
struct Authors: Sendable {
    let id = Field<Int64>("id")
    let name = Field<String>("name")
}
struct Article {
    var id: Int64, title: String, author: String?
}

let a = Table("articles", schema: Articles()).aliased(as: "a")
let w = Table("authors", schema: Authors()).aliased(as: "w")

// Written once, for the statement and for reading its rows.
let columns = SQLiteResultColumns(
    .column(a.id, as: .integer),
    .column(a.title, as: .text),
    .optional(w.column(\.name), as: .text))  // no author: nil

let select = Select { columns }
    .from(a)
    .join(Join(.left, w.reference,
               constraint: .on(a.authorID.eq(w.id))))
    .orderBy { a.id.asc() }
let query = SQLiteQuery(try select.emit())

let library = SQLiteMigration(version: 1, name: "library", sql: """
    CREATE TABLE authors (
        id INTEGER PRIMARY KEY, name TEXT NOT NULL);
    CREATE TABLE articles (
        id INTEGER PRIMARY KEY, title TEXT NOT NULL,
        author_id INTEGER);
    INSERT INTO authors VALUES (1, 'Ada');
    INSERT INTO articles VALUES
        (1, 'Engines', 1), (2, 'Notes', NULL);
    """)
let database = try await SQLiteDatabase.open(
    .inMemory(), migrations: [library])

let articles = try await database.read { tx throws(SQLiteError) in
    try columns.rows(of: query, in: tx, as: Article.init)
}
for article in articles {
    let author = article.author ?? "no author"
    print("\(article.id)  \(article.title), \(author)")
}
await database.close()
