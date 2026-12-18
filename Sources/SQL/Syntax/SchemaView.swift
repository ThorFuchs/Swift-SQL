/// An immutable CREATE VIEW statement with a structured query definition.
public struct SchemaView: Sendable {
    /// A one- or two-component view name.
    public let name: QualifiedName
    /// Optional explicit view column names.
    public let columns: [Identifier]?
    /// Whether SQLite should create a temporary view.
    public let temporary: Bool
    /// Whether an existing object is handled by SQLite's IF NOT EXISTS semantics.
    public let ifNotExists: Bool
    /// The bounded structured query, or nil after a construction failure.
    public let query: Query?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); columns = nil; temporary = false; ifNotExists = false; query = nil; diagnostic = error
    }

    private init(name: QualifiedName, columns: [Identifier]?, temporary: Bool, ifNotExists: Bool, query: Query) {
        self.name = name; self.columns = columns; self.temporary = temporary; self.ifNotExists = ifNotExists
        self.query = query; self.diagnostic = nil
    }

    /// Constructs a view definition without executing it. Bind parameters are rejected during emission.
    public init(_ name: QualifiedName, columns: [Identifier]? = nil, temporary: Bool = false, ifNotExists: Bool = false, query: Query) {
        if let error = query.diagnostic { self.init(error: error); return }
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        if let columns {
            guard !columns.isEmpty else { self.init(error: .emptyClause(.viewColumns)); return }
            guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        }
        guard query.nodeCount <= SyntaxLimits.maximumNodes - 2 else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(name: name, columns: columns, temporary: temporary, ifNotExists: ifNotExists, query: query)
    }

    /// Emits schema SQL without executing it. SQLite determines query and view legality.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
