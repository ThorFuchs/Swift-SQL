/// A declared Swift value expectation and an explicit SQL column name.
/// This descriptor does not create or validate a database schema.
public struct Field<Value: Sendable>: Sendable {
    /// The assigned SQL column identifier.
    public let name: Identifier

    /// Declares a SQL column name without reading or creating a schema.
    public init(_ name: String) { self.name = Identifier(name) }
}

/// A declared typed reference to a SQL column. The generic parameter is an expectation, not a native schema proof.
public struct ColumnRef<Value: Sendable>: SQLExpressible {
    /// The explicit qualified column name.
    public let name: QualifiedName

    /// Creates a typed column reference without native lookup.
    public init(_ name: QualifiedName) { self.name = name }
    /// The normalized SQL column expression.
    public var sqlExpression: Expression { .column(name) }
}

/// A handwritten schema descriptor with KeyPath-based column lookup.
/// There is deliberately no dynamic-member overload taking a String.
/// Use column(_:) when a SQL field name overlaps a member of this type.
@dynamicMemberLookup
public struct Table<Schema: Sendable>: Sendable {
    /// The explicit source name.
    public let name: QualifiedName
    /// The optional source alias used to qualify column references.
    public let alias: Identifier?
    private let schema: Schema

    /// Creates a handwritten table descriptor without opening a database.
    public init(_ name: String, schema: Schema) {
        self.init(QualifiedName(name), schema: schema)
    }

    /// Creates a handwritten table descriptor without opening a database.
    public init(_ name: QualifiedName, schema: Schema) {
        self.name = name
        self.alias = nil
        self.schema = schema
    }

    private init(name: QualifiedName, alias: Identifier, schema: Schema) {
        self.name = name
        self.alias = alias
        self.schema = schema
    }

    /// The corresponding concrete table reference.
    public var reference: TableReference { TableReference(name, alias: alias) }

    /// Returns a descriptor whose columns are qualified by the supplied alias.
    public func aliased(as alias: String) -> Self {
        Self(name: name, alias: Identifier(alias), schema: schema)
    }

    /// Looks up the declared field through its Swift key path.
    public func column<Value: Sendable>(
        _ keyPath: KeyPath<Schema, Field<Value>>
    ) -> ColumnRef<Value> {
        let field = schema[keyPath: keyPath]
        let qualifier = alias.map { [$0] } ?? name.parts
        return ColumnRef(QualifiedName(qualifier + [field.name]))
    }

    /// Looks up a declared field through a typed key path, without a String fallback.
    public subscript<Value: Sendable>(
        dynamicMember keyPath: KeyPath<Schema, Field<Value>>
    ) -> ColumnRef<Value> {
        column(keyPath)
    }
}

extension Select {
    /// Adds the FROM source; a repeated FROM diagnoses.
    public func from<Schema: Sendable>(_ table: Table<Schema>) -> Self {
        from(table.reference)
    }
}
