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

/// A bounded FTS5 virtual-table definition with named columns only.
///
/// This syntax neither installs FTS5 nor grants authority to execute schema SQL.
/// Tokenizer, content, prefix and other FTS5 options are outside this subset.
public struct SchemaFTS5Table: Sendable {
    /// One- or two-component virtual-table name.
    public let name: QualifiedName
    /// Nonempty ordered column definitions.
    public let columns: [SchemaFTS5Column]
    /// Whether to emit IF NOT EXISTS.
    public let ifNotExists: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); columns = []; ifNotExists = false; diagnostic = error
    }

    private init(name: QualifiedName, columns: [SchemaFTS5Column], ifNotExists: Bool) {
        self.name = name; self.columns = columns; self.ifNotExists = ifNotExists; diagnostic = nil
    }

    /// Constructs a bounded FTS5 definition. Native name and module rules remain separate.
    public init(_ name: QualifiedName, columns: [SchemaFTS5Column], ifNotExists: Bool = false) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard !columns.isEmpty else { self.init(error: .emptyClause(.tableColumns)); return }
        guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        self.init(name: name, columns: columns, ifNotExists: ifNotExists)
    }

    /// Emits schema SQL without checking FTS5 availability or executing it.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
