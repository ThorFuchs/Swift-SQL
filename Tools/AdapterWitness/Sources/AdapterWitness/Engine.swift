import SQL
import SQLSQLiteAdapter
import SQLiteSwift

/// The SQLite engine that the adapter actually runs on.
public struct Engine: Sendable {
    public let version: String
    public let sourceID: String
    public let compileOptions: [String]

    public static func current() async throws -> Engine {
        let database = try await SQLiteDatabase.open(.inMemory(), migrations: [])
        do {
            let query = SQLiteQuery(try Select {
                Expression.column(QualifiedName("compile_options"))
            }.from(TableReference(QualifiedName("pragma_compile_options"))).emit())
            let rows = try await database.read { tx throws(SQLiteError) in try query.query(in: tx) }
            let settings = try await database.effectiveSettings()
            await database.close()
            let options = rows.compactMap { row -> String? in
                guard case .text(let bytes) = row.values[0] else { return nil }
                return String(decoding: bytes, as: UTF8.self)
            }
            return Engine(version: settings.sqliteVersion, sourceID: settings.sqliteSourceID,
                          compileOptions: options.sorted())
        } catch {
            await database.close()
            throw error
        }
    }
}
