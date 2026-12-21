/// The SQLite-Vector 1.2.0 scan table-valued functions. Both return the
/// columns `id` (the scanned rowid) and `distance`.
public enum SQLiteVectorScanFunction: String, Sendable {
    /// `vector_full_scan`: exact distances over every stored vector.
    case full = "vector_full_scan"
    /// `vector_quantize_scan`: approximate distances over the quantized index.
    case quantized = "vector_quantize_scan"
}

/// One SQLite-Vector scan source. The table and column are names, emitted as
/// SQL text arguments as the provider requires; the query vector and the
/// optional result count are structured expressions, usually bindings.
///
/// Without a count the provider streams every row in storage order; with a
/// count it returns the nearest rows in ascending distance. The provider, not
/// this value, decides whether the column was prepared with `vector_init` and,
/// for the quantized scan, `vector_quantize`. Those operational calls stay with
/// the consumer that owns the connection.
public struct SQLiteVectorScan: Sendable {
    /// The scan function.
    public let function: SQLiteVectorScanFunction
    /// The unqualified table that stores the vectors.
    public let table: Identifier
    /// The vector column.
    public let column: Identifier
    /// The query vector.
    public let query: Expression
    /// The optional number of nearest rows.
    public let count: Expression?

    /// Creates a scan description without inspecting a database.
    public init(_ function: SQLiteVectorScanFunction, table: Identifier, column: Identifier, query: Expression, count: Expression? = nil) {
        self.function = function
        self.table = table
        self.column = column
        self.query = query
        self.count = count
    }

    var arguments: [Expression] {
        if let count { return [query, count] }
        return [query]
    }
}
