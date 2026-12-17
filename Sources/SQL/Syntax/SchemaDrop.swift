/// Schema object kinds supported by structured DROP.
public enum SchemaObjectKind: String, Sendable {
    /// A table and its associated SQLite-owned objects.
    case table = "TABLE"
    /// An index.
    case index = "INDEX"
    /// A view.
    case view = "VIEW"
    /// A trigger; this does not admit trigger creation grammar.
    case trigger = "TRIGGER"
}

/// An immutable structured DROP statement. Construction never executes SQL.
public struct SchemaDrop: Sendable {
    /// The kind of the object to drop.
    public let kind: SchemaObjectKind
    /// A one- or two-component schema object name.
    public let name: QualifiedName
    /// Whether missing objects are ignored by SQLite.
    public let ifExists: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    /// Constructs a DROP statement without changing any schema.
    public init(_ kind: SchemaObjectKind, name: QualifiedName, ifExists: Bool = false) {
        self.kind = kind
        self.ifExists = ifExists
        if name.parts.isEmpty || name.parts.count > 2 {
            self.name = QualifiedName("")
            self.diagnostic = .invalidQualification(.schemaObject, components: name.parts.count)
        } else {
            self.name = name
            self.diagnostic = nil
        }
    }

    /// Emits schema SQL and separate bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
