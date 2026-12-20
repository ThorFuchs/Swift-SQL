/// One named FTS5 column, with an explicit optional UNINDEXED modifier.
public struct SchemaFTS5Column: Sendable {
    /// The unqualified name, quoted as one FTS5 argument.
    public let name: Identifier
    /// Whether FTS5 should store but not index the column.
    public let unindexed: Bool

    /// Constructs a column without probing or executing a native module.
    public init(_ name: Identifier, unindexed: Bool = false) {
        self.name = name
        self.unindexed = unindexed
    }
}

/// The closed FTS5 detail vocabulary; SQLite determines the resulting query capabilities.
public enum SchemaFTS5Detail: String, Sendable {
    /// Store row, column and token-position information.
    case full = "full"
    /// Store row and column information without token positions.
    case column = "column"
    /// Store row identifiers without column or token-position information.
    case rowIDsOnly = "none"
}

/// A bounded FTS5 virtual-table definition with named columns and selected options.
///
/// This syntax neither installs FTS5 nor grants authority to execute schema SQL.
/// Tokenizer, content, prefix and other unlisted FTS5 options are outside this subset.
public struct SchemaFTS5Table: Sendable {
    /// One- or two-component virtual-table name.
    public let name: QualifiedName
    /// Nonempty ordered column definitions.
    public let columns: [SchemaFTS5Column]
    /// Whether to emit IF NOT EXISTS.
    public let ifNotExists: Bool
    /// Optional explicit detail level; nil leaves SQLite's default unchanged.
    public let detail: SchemaFTS5Detail?
    /// Optional columnsize flag; nil leaves SQLite's default unchanged.
    public let columnSize: Bool?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); columns = []; ifNotExists = false; detail = nil; columnSize = nil; diagnostic = error
    }

    private init(name: QualifiedName, columns: [SchemaFTS5Column], ifNotExists: Bool, detail: SchemaFTS5Detail?, columnSize: Bool?) {
        self.name = name; self.columns = columns; self.ifNotExists = ifNotExists; self.detail = detail; self.columnSize = columnSize; diagnostic = nil
    }

    /// Constructs a bounded FTS5 definition. Native name and module rules remain separate.
    public init(_ name: QualifiedName, columns: [SchemaFTS5Column], ifNotExists: Bool = false, detail: SchemaFTS5Detail? = nil, columnSize: Bool? = nil) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard !columns.isEmpty else { self.init(error: .emptyClause(.tableColumns)); return }
        guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        let optionCount = (detail == nil ? 0 : 1) + (columnSize == nil ? 0 : 1)
        guard columns.count <= SyntaxLimits.maximumClauseItems - optionCount else { self.init(error: .limitExceeded(.clauseItems)); return }
        self.init(name: name, columns: columns, ifNotExists: ifNotExists, detail: detail, columnSize: columnSize)
    }

    /// Emits schema SQL without checking FTS5 availability or executing it.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
