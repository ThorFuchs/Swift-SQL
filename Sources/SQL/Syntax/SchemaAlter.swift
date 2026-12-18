/// Structured ALTER TABLE operations in the admitted schema subset.
public enum SchemaAlterOperation: Sendable {
    /// Rename the table to an unqualified name.
    case renameTable(Identifier)
    /// Rename one unqualified column to another.
    case renameColumn(from: Identifier, to: Identifier)
    /// Drop one unqualified column.
    case dropColumn(Identifier)
}

/// An immutable structured ALTER TABLE statement. Construction never executes SQL.
public struct SchemaAlter: Sendable {
    /// A one- or two-component target table name.
    public let table: QualifiedName
    /// The structured alteration.
    public let operation: SchemaAlterOperation
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    /// Constructs an ALTER TABLE statement without inspecting a database.
    public init(_ table: QualifiedName, operation: SchemaAlterOperation) {
        if table.parts.isEmpty || table.parts.count > 2 {
            self.table = QualifiedName(""); self.operation = .renameTable(Identifier(""))
            self.diagnostic = .invalidQualification(.schemaObject, components: table.parts.count)
        } else {
            self.table = table; self.operation = operation; self.diagnostic = nil
        }
    }

    /// Emits schema SQL without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
