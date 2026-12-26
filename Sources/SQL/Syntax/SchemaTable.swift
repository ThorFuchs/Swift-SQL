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
    /// ANY declared type. STRICT tables store such values unchanged; other tables apply NUMERIC affinity.
    case any = "ANY"
}

/// A basic structured column constraint. SQLite determines its native effects.
public enum SchemaColumnConstraint: String, Sendable {
    /// A column primary key.
    case primaryKey = "PRIMARY KEY"
    /// A primary key that never reuses the key of a deleted row. SQLite allows it only on an INTEGER column.
    case autoincrementPrimaryKey = "PRIMARY KEY AUTOINCREMENT"
    /// A non-null constraint.
    case notNull = "NOT NULL"
    /// A uniqueness constraint.
    case unique = "UNIQUE"
}

/// An explicit column default; bound parameters are not admitted in this role.
public enum SchemaDefault: Sendable {
    /// An explicitly authored SQL literal, subject to literal emission limits.
    case literal(SQLValue)
    /// An expression that SQLite evaluates for every inserted row, such as the current time.
    /// SQLite requires it to be independent of columns and subqueries.
    case expression(Expression)

    /// The first diagnostic of an expression that can't be emitted.
    var diagnostic: SQLError? {
        if case .expression(let expression) = self, case .invalid(let error) = expression.syntax { return error }
        return nil
    }
}

/// A structured foreign-key action; enforcement is a connection capability.
public enum SchemaReferenceAction: String, Sendable {
    /// SQLite NO ACTION.
    case noAction = "NO ACTION"
    /// SQLite RESTRICT.
    case restrict = "RESTRICT"
    /// SQLite SET NULL.
    case setNull = "SET NULL"
    /// SQLite SET DEFAULT.
    case setDefault = "SET DEFAULT"
    /// SQLite CASCADE.
    case cascade = "CASCADE"
}

/// A column REFERENCES target with optional explicitly ordered actions.
public struct SchemaReference: Sendable {
    /// The unqualified referenced table name.
    public let table: Identifier
    /// Optional single referenced column; nil uses SQLite's native target rules.
    public let column: Identifier?
    /// Optional ON DELETE action.
    public let onDelete: SchemaReferenceAction?
    /// Optional ON UPDATE action.
    public let onUpdate: SchemaReferenceAction?

    /// Constructs a structured column reference without inspecting a database.
    public init(_ table: Identifier, column: Identifier? = nil, onDelete: SchemaReferenceAction? = nil, onUpdate: SchemaReferenceAction? = nil) {
        self.table = table; self.column = column; self.onDelete = onDelete; self.onUpdate = onUpdate
    }
}

/// A bounded named or unnamed column CHECK expression.
public struct SchemaCheck: Sendable {
    /// Optional structured constraint name.
    public let name: Identifier?
    /// The bounded condition; invalid construction retains a null placeholder.
    public let condition: Expression
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = nil; condition = .literal(.null); diagnostic = error
    }

    private init(name: Identifier?, condition: Expression) {
        self.name = name; self.condition = condition; diagnostic = nil
    }

    /// Constructs a structured CHECK without inspecting or executing a database.
    public init(_ condition: Expression, name: Identifier? = nil) {
        if case .invalid(let error) = condition.syntax { self.init(error: error); return }
        guard condition.nodeCount < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(name: name, condition: condition)
    }
}

/// Explicit storage choices for a generated column.
public enum SchemaGeneratedStorage: String, Sendable {
    /// A virtual generated column.
    case virtual = "VIRTUAL"
    /// A stored generated column.
    case stored = "STORED"
}

/// A bounded generated-column expression and explicit storage choice.
public struct SchemaGenerated: Sendable {
    /// The bounded expression; invalid construction retains a null placeholder.
    public let expression: Expression
    /// The explicit generated-column storage choice.
    public let storage: SchemaGeneratedStorage
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        expression = .literal(.null); storage = .virtual; diagnostic = error
    }

    private init(expression: Expression, storage: SchemaGeneratedStorage) {
        self.expression = expression; self.storage = storage; diagnostic = nil
    }

    /// Constructs a generated expression without inspecting or executing a database.
    public init(_ expression: Expression, storage: SchemaGeneratedStorage) {
        if case .invalid(let error) = expression.syntax { self.init(error: error); return }
        guard expression.nodeCount < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(expression: expression, storage: storage)
    }
}

/// One bounded structured CREATE TABLE column definition.
public struct SchemaColumn: Sendable {
    /// The unqualified column name.
    public let name: Identifier
    /// Optional declared type from the admitted subset.
    public let type: SQLDeclaredType?
    /// Optional explicitly authored default.
    public let defaultValue: SchemaDefault?
    /// Optional named collation; native registration is independent.
    public let collation: Identifier?
    /// Optional structured foreign-key reference.
    public let reference: SchemaReference?
    /// Optional structured CHECK constraint.
    public let check: SchemaCheck?
    /// Optional structured generated-column expression.
    public let generated: SchemaGenerated?
    /// Basic constraints in their original order.
    public let constraints: [SchemaColumnConstraint]
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    /// Constructs a bounded column definition without executing SQL.
    public init(_ name: Identifier, type: SQLDeclaredType? = nil, defaultValue: SchemaDefault? = nil, collation: Identifier? = nil, reference: SchemaReference? = nil, check: SchemaCheck? = nil, generated: SchemaGenerated? = nil, constraints: [SchemaColumnConstraint] = []) {
        var clauseCount = constraints.count
        if defaultValue != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if collation != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if reference != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if check != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if generated != nil, clauseCount <= SyntaxLimits.maximumClauseItems { clauseCount += 1 }
        if clauseCount > SyntaxLimits.maximumClauseItems {
            self.name = Identifier(""); self.type = nil; self.defaultValue = nil; self.collation = nil; self.reference = nil; self.check = nil; self.generated = nil; self.constraints = []; self.diagnostic = .limitExceeded(.clauseItems)
        } else if let error = defaultValue?.diagnostic ?? check?.diagnostic {
            self.name = Identifier(""); self.type = nil; self.defaultValue = nil; self.collation = nil; self.reference = nil; self.check = nil; self.generated = nil; self.constraints = []; self.diagnostic = error
        } else if let error = generated?.diagnostic {
            self.name = Identifier(""); self.type = nil; self.defaultValue = nil; self.collation = nil; self.reference = nil; self.check = nil; self.generated = nil; self.constraints = []; self.diagnostic = error
        } else {
            self.name = name; self.type = type; self.defaultValue = defaultValue; self.collation = collation; self.reference = reference; self.check = check; self.generated = generated; self.constraints = constraints; self.diagnostic = nil
        }
    }

    /// Counts the logical nodes of a well-formed column; the clause list is already bounded.
    func nodeCount() throws(SQLError) -> Int {
        if let diagnostic { throw diagnostic }
        var nodes = 1 + constraints.count
        func add(_ count: Int) throws(SQLError) {
            guard count <= SyntaxLimits.maximumNodes - nodes else { throw .limitExceeded(.nodes) }
            nodes += count
        }
        if let defaultValue {
            try add(1)
            if case .expression(let expression) = defaultValue { try add(expression.nodeCount) }
        }
        if collation != nil { try add(1) }
        if let reference {
            try add(1 + (reference.onDelete == nil ? 0 : 1) + (reference.onUpdate == nil ? 0 : 1))
        }
        if let check { try add(1); try add(check.condition.nodeCount) }
        if let generated { try add(1); try add(generated.expression.nodeCount) }
        return nodes
    }
}

/// An immutable CREATE TABLE statement with structured columns, table constraints and options.
public struct SchemaTable: Sendable {
    /// A one- or two-component table name.
    public let name: QualifiedName
    /// Nonempty bounded column definitions in source order.
    public let columns: [SchemaColumn]
    /// Table constraints in source order.
    public let constraints: [SchemaTableConstraint]
    /// Whether SQLite should create a temporary table.
    public let temporary: Bool
    /// Whether SQLite should apply IF NOT EXISTS.
    public let ifNotExists: Bool
    /// Whether the table omits the rowid. SQLite then requires a primary key.
    public let withoutRowID: Bool
    /// Whether SQLite should enforce declared types. Every column then needs a type other than NUMERIC.
    public let strict: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); columns = []; constraints = []; temporary = false; ifNotExists = false; withoutRowID = false; strict = false; diagnostic = error
    }

    private init(name: QualifiedName, columns: [SchemaColumn], constraints: [SchemaTableConstraint], temporary: Bool, ifNotExists: Bool, withoutRowID: Bool, strict: Bool) {
        self.name = name; self.columns = columns; self.constraints = constraints; self.temporary = temporary; self.ifNotExists = ifNotExists
        self.withoutRowID = withoutRowID; self.strict = strict; diagnostic = nil
    }

    /// Constructs CREATE TABLE with a nonempty bounded list of columns and optional table constraints.
    public init(_ name: QualifiedName, columns: [SchemaColumn], constraints: [SchemaTableConstraint] = [], temporary: Bool = false, ifNotExists: Bool = false, withoutRowID: Bool = false, strict: Bool = false) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard !columns.isEmpty else { self.init(error: .emptyClause(.tableColumns)); return }
        guard columns.count <= SyntaxLimits.maximumClauseItems, constraints.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        var nodes = 2 + (withoutRowID ? 1 : 0) + (strict ? 1 : 0)
        for column in columns {
            do throws(SQLError) {
                let count = try column.nodeCount()
                guard count <= SyntaxLimits.maximumNodes - nodes else { throw .limitExceeded(.nodes) }
                nodes += count
            } catch { self.init(error: error); return }
        }
        for constraint in constraints {
            do throws(SQLError) {
                let count = try constraint.nodeCount()
                guard count <= SyntaxLimits.maximumNodes - nodes else { throw .limitExceeded(.nodes) }
                nodes += count
            } catch { self.init(error: error); return }
        }
        self.init(name: name, columns: columns, constraints: constraints, temporary: temporary, ifNotExists: ifNotExists, withoutRowID: withoutRowID, strict: strict)
    }

    /// Emits schema SQL without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
