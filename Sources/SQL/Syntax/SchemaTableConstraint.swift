/// One column of a table-level PRIMARY KEY or UNIQUE constraint. SQLite admits
/// only column names here; use a unique ``SchemaIndex`` for expressions.
public struct SchemaKeyColumn: Sendable {
    /// The unqualified column name.
    public let name: Identifier
    /// Optional named collation; native registration is independent.
    public let collation: Identifier?
    /// Optional explicit direction.
    public let direction: SortDirection?

    /// Constructs a key column without checking that the table defines it.
    public init(_ name: Identifier, collation: Identifier? = nil, direction: SortDirection? = nil) {
        self.name = name; self.collation = collation; self.direction = direction
    }
}

/// A table-level foreign key over one or more columns.
public struct SchemaForeignKey: Sendable {
    /// The referencing columns in source order.
    public let columns: [Identifier]
    /// The unqualified referenced table name.
    public let table: Identifier
    /// Optional referenced columns; nil refers to the parent's primary key.
    public let referencedColumns: [Identifier]?
    /// Optional ON DELETE action.
    public let onDelete: SchemaReferenceAction?
    /// Optional ON UPDATE action.
    public let onUpdate: SchemaReferenceAction?
    /// Whether SQLite should check the key at commit instead of after each statement.
    public let initiallyDeferred: Bool

    /// Constructs a foreign key. ``SchemaTable`` checks its column lists; SQLite resolves the parent key.
    public init(_ columns: [Identifier], references table: Identifier, columns referencedColumns: [Identifier]? = nil, onDelete: SchemaReferenceAction? = nil, onUpdate: SchemaReferenceAction? = nil, initiallyDeferred: Bool = false) {
        self.columns = columns; self.table = table; self.referencedColumns = referencedColumns
        self.onDelete = onDelete; self.onUpdate = onUpdate; self.initiallyDeferred = initiallyDeferred
    }
}

/// A constraint that follows the column definitions of a ``SchemaTable``.
public enum SchemaTableConstraint: Sendable {
    /// PRIMARY KEY over one or more columns.
    case primaryKey([SchemaKeyColumn], name: Identifier? = nil)
    /// UNIQUE over one or more columns.
    case unique([SchemaKeyColumn], name: Identifier? = nil)
    /// CHECK with a condition that may use every column; the check carries its own name.
    case check(SchemaCheck)
    /// FOREIGN KEY over one or more columns.
    case foreignKey(SchemaForeignKey, name: Identifier? = nil)
}

extension SchemaTableConstraint {
    /// Counts the logical nodes of a well-formed constraint; every list is bounded first.
    func nodeCount() throws(SQLError) -> Int {
        func bounded(_ count: Int) throws(SQLError) -> Int {
            guard count > 0 else { throw .emptyClause(.keyColumns) }
            guard count <= SyntaxLimits.maximumClauseItems else { throw .limitExceeded(.clauseItems) }
            return count
        }
        switch self {
        case .primaryKey(let columns, _), .unique(let columns, _):
            return 1 + (try bounded(columns.count))
        case .check(let check):
            if let error = check.diagnostic { throw error }
            return 1 + check.condition.nodeCount
        case .foreignKey(let key, _):
            var count = 1 + (try bounded(key.columns.count))
            if let referenced = key.referencedColumns {
                count += try bounded(referenced.count)
                guard referenced.count == key.columns.count else { throw .mismatchedForeignKeyWidth }
            }
            if key.onDelete != nil { count += 1 }
            if key.onUpdate != nil { count += 1 }
            if key.initiallyDeferred { count += 1 }
            return count
        }
    }
}
