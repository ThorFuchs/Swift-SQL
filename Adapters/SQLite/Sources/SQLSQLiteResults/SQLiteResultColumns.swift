// Compiled only with the SQLiteAdapter package trait; otherwise this module is empty
// and the consumer's graph does not contain Swift-SQLite.
#if SQLiteAdapter
import SQL
import SQLSQLiteAdapter
import SQLiteSwift
import SQLiteSwiftModels

/// One result column: the SQL that produces it and the codec that reads it.
public struct SQLiteResultColumn<Value: Sendable>: Sendable {
    /// The projection item to put into the statement.
    public let selection: Selection
    /// Reads the stored value. It refuses values of another storage class.
    public let codec: SQLiteCodec<Value>
    /// Names the column in errors; the statement doesn't use it.
    public let name: String

    private init(_ expression: Expression, alias: Identifier?, codec: SQLiteCodec<Value>, name: String) {
        selection = .expression(expression, alias: alias)
        self.codec = codec
        self.name = name
    }

    /// Reads a declared column. The codec must produce the declared Swift type.
    public static func column(_ column: ColumnRef<Value>, as codec: SQLiteCodec<Value>) -> Self {
        Self(column.sqlExpression, alias: nil, codec: codec, name: column.name.parts.last?.rawValue ?? "")
    }

    /// Reads a declared column that can be NULL in this statement, such as one from the
    /// right side of a LEFT JOIN.
    public static func optional<Wrapped: Sendable>(
        _ column: ColumnRef<Wrapped>, as codec: SQLiteCodec<Wrapped>
    ) -> Self where Value == Wrapped? {
        Self(column.sqlExpression, alias: nil, codec: .optional(codec), name: column.name.parts.last?.rawValue ?? "")
    }

    /// Reads any expression under an explicit output name. SQL gives an expression no
    /// Swift type, so the codec states what is expected.
    public static func expression(
        _ expression: some SQLExpressible, named name: String, as codec: SQLiteCodec<Value>
    ) -> Self {
        Self(expression.sqlExpression, alias: Identifier(name), codec: codec, name: name)
    }
}

/// The result columns of a statement, written once for the SQL and for reading its rows.
///
/// The value is projection content, so it goes into a `Select` like any other column:
///
/// ```swift
/// let columns = SQLiteResultColumns(
///     .column(articles.id, as: .integer),
///     .optional(authors.column(\.name), as: .text)
/// )
/// let query = SQLiteQuery(try Select { columns }.from(articles).emit())
/// let rows = try columns.rows(of: query, in: transaction)  // [(Int64, String?)]
/// ```
///
/// Swift can't see whether a rendered statement really returns these columns. Reading
/// checks the number of columns and every value, and throws at the first mismatch.
public struct SQLiteResultColumns<each Value: Sendable>: Sendable, ProjectionContent {
    /// The columns in result order.
    public let columns: (repeat SQLiteResultColumn<each Value>)

    /// Declares the result columns in order.
    public init(_ columns: repeat SQLiteResultColumn<each Value>) {
        self.columns = (repeat each columns)
    }

    /// The projection items, for example for `returning(_:)`.
    public var selections: [Selection] {
        var output: [Selection] = []
        for column in repeat each columns { output.append(column.selection) }
        return output
    }

    /// Appends the columns to a SELECT, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        for column in repeat each columns { try column.selection.appendProjection(to: &output) }
    }

    /// Reads one row. Throws ``SQLiteError`` when the number of columns differs or a
    /// value doesn't fit its codec.
    public func decode(_ row: SQLiteRawRow) throws(SQLiteError) -> (repeat each Value) {
        var expected = 0
        for _ in repeat each columns { expected += 1 }
        guard row.count == expected else {
            throw .invalidArgument("the row has \(row.count) columns, but \(expected) are declared")
        }
        var index = 0
        func next<Element: Sendable>(_ column: SQLiteResultColumn<Element>) throws(SQLiteError) -> Element {
            defer { index += 1 }
            return try column.codec.decode(row.values[index], column: column.name)
        }
        return (repeat try next(each columns))
    }

    /// Runs the query in the caller's transaction and reads every row.
    public func rows(
        of query: SQLiteQuery, in transaction: SQLiteTransaction, limits: SQLiteQueryLimits? = nil
    ) throws(SQLiteError) -> [(repeat each Value)] {
        var output: [(repeat each Value)] = []
        for row in try query.query(in: transaction, limits: limits) { output.append(try decode(row)) }
        return output
    }

    /// Runs the query and builds one Swift value from each row, for example with `Article.init`.
    public func rows<Row>(
        of query: SQLiteQuery, in transaction: SQLiteTransaction, limits: SQLiteQueryLimits? = nil,
        as make: (repeat each Value) throws(SQLiteError) -> Row
    ) throws(SQLiteError) -> [Row] {
        var output: [Row] = []
        for row in try query.query(in: transaction, limits: limits) {
            let values = try decode(row)
            output.append(try make(repeat each values))
        }
        return output
    }
}
#endif
