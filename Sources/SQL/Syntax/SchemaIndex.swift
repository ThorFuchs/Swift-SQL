/// A bounded structured index expression with optional collation and direction.
public struct SchemaIndexTerm: Sendable {
    /// The bounded expression; invalid construction retains a null placeholder.
    public let expression: Expression
    /// Optional named collation; native registration is independent.
    public let collation: Identifier?
    /// Optional explicit index direction.
    public let direction: SortDirection?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        expression = .literal(.null); collation = nil; direction = nil; diagnostic = error
    }

    private init(expression: Expression, collation: Identifier?, direction: SortDirection?) {
        self.expression = expression; self.collation = collation; self.direction = direction; diagnostic = nil
    }

    /// Constructs a structured index term without inspecting a database.
    public init(_ expression: Expression, collation: Identifier? = nil, direction: SortDirection? = nil) {
        if case .invalid(let error) = expression.syntax { self.init(error: error); return }
        guard expression.nodeCount < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(expression: expression, collation: collation, direction: direction)
    }
}

/// A bounded structured partial-index predicate.
public struct SchemaIndexPredicate: Sendable {
    /// The bounded condition; invalid construction retains a null placeholder.
    public let condition: Expression
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) { condition = .literal(.null); diagnostic = error }
    private init(condition: Expression) { self.condition = condition; diagnostic = nil }

    /// Constructs a structured index predicate without inspecting a database.
    public init(_ condition: Expression) {
        if case .invalid(let error) = condition.syntax { self.init(error: error); return }
        guard condition.nodeCount < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(condition: condition)
    }
}

/// An immutable CREATE INDEX statement with structured terms and optional predicate.
public struct SchemaIndex: Sendable {
    /// A one- or two-component index name.
    public let name: QualifiedName
    /// The unqualified target table name.
    public let table: Identifier
    /// Nonempty bounded terms in source order.
    public let terms: [SchemaIndexTerm]
    /// Optional partial-index predicate.
    public let predicate: SchemaIndexPredicate?
    /// Whether SQLite should create a unique index.
    public let unique: Bool
    /// Whether SQLite should apply IF NOT EXISTS.
    public let ifNotExists: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); table = Identifier(""); terms = []; predicate = nil; unique = false; ifNotExists = false; diagnostic = error
    }

    private init(name: QualifiedName, table: Identifier, terms: [SchemaIndexTerm], predicate: SchemaIndexPredicate?, unique: Bool, ifNotExists: Bool) {
        self.name = name; self.table = table; self.terms = terms; self.predicate = predicate
        self.unique = unique; self.ifNotExists = ifNotExists; diagnostic = nil
    }

    /// Constructs a CREATE INDEX without inspecting or executing a database.
    public init(_ name: QualifiedName, on table: Identifier, terms: [SchemaIndexTerm], predicate: SchemaIndexPredicate? = nil, unique: Bool = false, ifNotExists: Bool = false) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        guard !terms.isEmpty else { self.init(error: .emptyClause(.indexTerms)); return }
        guard terms.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        var nodes = 3
        for term in terms {
            if let error = term.diagnostic { self.init(error: error); return }
            guard nodes < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += 1
            guard term.expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += term.expression.nodeCount
        }
        if let predicate {
            if let error = predicate.diagnostic { self.init(error: error); return }
            guard nodes < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += 1
            guard predicate.condition.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
        }
        self.init(name: name, table: table, terms: terms, predicate: predicate, unique: unique, ifNotExists: ifNotExists)
    }

    /// Emits schema SQL without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
