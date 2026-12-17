/// A closed subset of declared SQL type names for structured table columns.
public enum SQLDeclaredType: String, Sendable {
    /// INTEGER declared type.
    case integer = "INTEGER"
    /// REAL declared type.
    case real = "REAL"
    /// TEXT declared type.
    case text = "TEXT"
    /// BLOB declared type.
    case blob = "BLOB"
    /// NUMERIC declared type.
    case numeric = "NUMERIC"
}

/// A basic structured column constraint. SQLite determines its native effects.
public enum SchemaColumnConstraint: String, Sendable {
    /// A column primary key.
    case primaryKey = "PRIMARY KEY"
    /// A non-null constraint.
    case notNull = "NOT NULL"
    /// A uniqueness constraint.
    case unique = "UNIQUE"
}

/// An explicit literal default; bound parameters are not admitted in this role.
public enum SchemaDefault: Sendable {
    /// An explicitly authored SQL literal, subject to literal emission limits.
    case literal(SQLValue)
}

/// One bounded structured CREATE TABLE column definition.
public struct SchemaColumn: Sendable {
    /// The unqualified column name.
    public let name: Identifier
    /// Optional declared type from the admitted subset.
    public let type: SQLDeclaredType?
    /// Optional explicitly authored literal default.
    public let defaultValue: SchemaDefault?
    /// Optional named collation; native registration is independent.
    public let collation: Identifier?
    /// Basic constraints in their original order.
    public let constraints: [SchemaColumnConstraint]
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    /// Constructs a bounded column definition without executing SQL.
    public init(_ name: Identifier, type: SQLDeclaredType? = nil, defaultValue: SchemaDefault? = nil, collation: Identifier? = nil, constraints: [SchemaColumnConstraint] = []) {
        var clauseCount = constraints.count
        if defaultValue != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if collation != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if clauseCount > SyntaxLimits.maximumClauseItems {
            self.name = Identifier(""); self.type = nil; self.defaultValue = nil; self.collation = nil; self.constraints = []; self.diagnostic = .limitExceeded(.clauseItems)
        } else {
            self.name = name; self.type = type; self.defaultValue = defaultValue; self.collation = collation; self.constraints = constraints; self.diagnostic = nil
        }
    }
}

/// An immutable CREATE TABLE statement with structured column definitions.
public struct SchemaTable: Sendable {
    /// A one- or two-component table name.
    public let name: QualifiedName
    /// Nonempty bounded column definitions in source order.
    public let columns: [SchemaColumn]
    /// Whether SQLite should create a temporary table.
    public let temporary: Bool
    /// Whether SQLite should apply IF NOT EXISTS.
    public let ifNotExists: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); columns = []; temporary = false; ifNotExists = false; diagnostic = error
    }

    private init(name: QualifiedName, columns: [SchemaColumn], temporary: Bool, ifNotExists: Bool) {
        self.name = name; self.columns = columns; self.temporary = temporary; self.ifNotExists = ifNotExists; diagnostic = nil
    }

    /// Constructs CREATE TABLE with a nonempty bounded list of columns.
    public init(_ name: QualifiedName, columns: [SchemaColumn], temporary: Bool = false, ifNotExists: Bool = false) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard !columns.isEmpty else { self.init(error: .emptyClause(.tableColumns)); return }
        guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        var nodes = 2
        for column in columns {
            if let error = column.diagnostic { self.init(error: error); return }
            guard nodes < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += 1
            var additional = column.constraints.count
            if column.defaultValue != nil { additional += 1 }
            if column.collation != nil { additional += 1 }
            guard additional <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += additional
        }
        self.init(name: name, columns: columns, temporary: temporary, ifNotExists: ifNotExists)
    }

    /// Emits schema SQL without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
