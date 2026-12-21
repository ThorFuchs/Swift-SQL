// Compiled only with the SQLiteAdapter package trait; otherwise this module is empty
// and the consumer's graph does not contain Swift-SQLite.
#if SQLiteAdapter
import SQL
import SQLiteSwift

/// A rendered query prepared for the public SQLiteSwift transaction API.
/// Preparation here means value transport only; native SQL preparation occurs
/// in the caller's transaction. The value carries no execution authority.
public struct SQLiteQuery: Sendable {
    /// SQL emitted by the SQL module, unchanged.
    public let sql: String
    /// Each occurrence converted without coercion or text normalization.
    public let bindings: [SQLiteRawValue]

    /// Maps the rendered statement without opening a connection or running SQL.
    /// TEXT becomes exact UTF-8 bytes; BLOB stays BLOB; numeric types stay distinct.
    public init(_ rendered: RenderedSQL) {
        sql = rendered.sql
        bindings = rendered.bindings.map { value in
            switch value {
            case .null: .null
            case .integer(let number): .integer(number)
            case .real(let number): .real(number)
            case .text(let string): .text(Array(string.utf8))
            case .blob(let bytes): .blob(bytes)
            }
        }
    }

    /// Queries using the caller's live transaction and its native policies.
    /// The caller sets transaction/operation limits and decides when to commit.
    /// Results retain raw storage-class values (including exact TEXT bytes).
    /// SQLite errors are propagated unchanged, including result-limit failures.
    public func query(
        in transaction: SQLiteTransaction,
        limits: SQLiteQueryLimits? = nil
    ) throws(SQLiteError) -> [SQLiteRawRow] {
        try transaction.queryRaw(sql, bindings, limits: limits)
    }
}
#endif
