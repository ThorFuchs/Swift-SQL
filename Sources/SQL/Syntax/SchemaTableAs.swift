/// An immutable CREATE TABLE AS statement with a structured query source.
public struct SchemaTableAs: Sendable {
    /// A one- or two-component table name.
    public let name: QualifiedName
    /// Whether SQLite should create a temporary table.
    public let temporary: Bool
    /// Whether SQLite should apply IF NOT EXISTS.
    public let ifNotExists: Bool
    /// The bounded structured query, or nil after a construction failure.
    public let query: Query?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); temporary = false; ifNotExists = false; query = nil; diagnostic = error
    }

    private init(name: QualifiedName, temporary: Bool, ifNotExists: Bool, query: Query) {
        self.name = name; self.temporary = temporary; self.ifNotExists = ifNotExists
        self.query = query; self.diagnostic = nil
    }

    /// Constructs a table-as-query statement without executing it.
    public init(_ name: QualifiedName, temporary: Bool = false, ifNotExists: Bool = false, query: Query) {
        if let error = query.diagnostic { self.init(error: error); return }
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard query.nodeCount <= SyntaxLimits.maximumNodes - 2 else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(name: name, temporary: temporary, ifNotExists: ifNotExists, query: query)
    }

    /// Emits schema SQL and ordered bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
