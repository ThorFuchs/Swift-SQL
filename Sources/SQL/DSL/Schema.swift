/// A declared Swift value expectation and an explicit SQL column name.
/// This descriptor does not create or validate a database schema.
public struct Field<Value: Sendable>: Sendable {
    public let name: Identifier

    public init(_ name: String) { self.name = Identifier(name) }
}

public struct ColumnRef<Value: Sendable>: SQLExpressible {
    public let name: QualifiedName

    public init(_ name: QualifiedName) { self.name = name }
    public var sqlExpression: Expression { .column(name) }
}

/// A handwritten schema descriptor with KeyPath-based column lookup.
/// There is deliberately no dynamic-member overload taking a String.
/// Use column(_:) when a SQL field name overlaps a member of this type.
@dynamicMemberLookup
public struct Table<Schema: Sendable>: Sendable {
    public let name: QualifiedName
    public let alias: Identifier?
    private let schema: Schema

    public init(_ name: String, schema: Schema) {
        self.init(QualifiedName(name), schema: schema)
    }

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

    public var reference: TableReference { TableReference(name, alias: alias) }

    public func aliased(as alias: String) -> Self {
        Self(name: name, alias: Identifier(alias), schema: schema)
    }

    public func column<Value: Sendable>(
        _ keyPath: KeyPath<Schema, Field<Value>>
    ) -> ColumnRef<Value> {
        let field = schema[keyPath: keyPath]
        let qualifier = alias.map { [$0] } ?? name.parts
        return ColumnRef(QualifiedName(qualifier + [field.name]))
    }

    public subscript<Value: Sendable>(
        dynamicMember keyPath: KeyPath<Schema, Field<Value>>
    ) -> ColumnRef<Value> {
        column(keyPath)
    }
}

extension Select {
    public func from<Schema: Sendable>(_ table: Table<Schema>) -> Self {
        from(table.reference)
    }
}
