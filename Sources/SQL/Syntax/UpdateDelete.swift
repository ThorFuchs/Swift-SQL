/// One structured UPDATE column assignment.
public struct Assignment: Sendable {
    /// The unqualified target column name.
    public let column: Identifier
    /// The structured new value expression.
    public let value: Expression

    /// Creates one assignment without evaluating it.
    public init(_ column: Identifier, value: Expression) { self.column = column; self.value = value }
}

/// SQLite UPDATE conflict actions; SQLite determines constraint behavior.
public enum UpdateConflict: String, Sendable {
    /// UPDATE OR ROLLBACK.
    case rollback = "ROLLBACK"
    /// UPDATE OR ABORT.
    case abort = "ABORT"
    /// UPDATE OR FAIL.
    case fail = "FAIL"
    /// UPDATE OR IGNORE.
    case ignore = "IGNORE"
    /// UPDATE OR REPLACE.
    case replace = "REPLACE"
}

struct MutationState: Sendable {
    var nodes: Int = 2
    var diagnostic: SQLError?
    var predicate: Expression?
    var returningItems: [Selection]?

    mutating func admitNode() -> Bool {
        guard nodes < SyntaxLimits.maximumNodes else { diagnostic = .limitExceeded(.nodes); return false }
        nodes += 1; return true
    }

    mutating func admit(_ expression: Expression) -> Bool {
        if case .invalid(let error) = expression.syntax { diagnostic = error; return false }
        guard expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { diagnostic = .limitExceeded(.nodes); return false }
        nodes += expression.nodeCount; return true
    }

    mutating func addPredicate(_ condition: Expression) {
        guard diagnostic == nil else { return }
        guard predicate == nil else { diagnostic = .duplicateClause(.where); return }
        if admit(condition) { predicate = condition }
    }

    mutating func addReturning(_ items: [Selection]) {
        guard diagnostic == nil else { return }
        guard returningItems == nil else { diagnostic = .duplicateClause(.returning); return }
        guard !items.isEmpty else { diagnostic = .emptyClause(.returning); return }
        guard items.count <= SyntaxLimits.maximumClauseItems else { diagnostic = .limitExceeded(.clauseItems); return }
        for item in items {
            guard admitNode() else { return }
            switch item {
            case .wildcard(let table):
                if table != nil { diagnostic = .invalidReturningWildcard; return }
            case .expression(let expression, _):
                guard admit(expression) else { return }
            }
        }
        returningItems = items
    }
}

/// An immutable structured UPDATE statement. Construction never executes SQL.
public struct Update: Sendable {
    /// Target table name.
    public let table: QualifiedName
    /// Optional target alias.
    public let alias: Identifier?
    /// Ordered column assignments.
    public let assignments: [Assignment]
    /// Optional SQLite conflict action.
    public let conflict: UpdateConflict?
    /// An optional named FROM source.
    public private(set) var source: TableReference?
    private var state: MutationState
    /// The first construction diagnostic, if any.
    public var diagnostic: SQLError? { state.diagnostic }
    /// Optional WHERE predicate.
    public var predicate: Expression? { state.predicate }
    /// Optional RETURNING items.
    public var returningItems: [Selection]? { state.returningItems }

    private init(error: SQLError) {
        table = QualifiedName(""); alias = nil; assignments = []; conflict = nil; source = nil
        state = MutationState(); state.diagnostic = error
    }

    private init(table: QualifiedName, alias: Identifier?, assignments: [Assignment], conflict: UpdateConflict?, state: MutationState) {
        self.table = table; self.alias = alias; self.assignments = assignments; self.conflict = conflict; self.source = nil; self.state = state
    }

    /// Constructs UPDATE with a nonempty bounded assignment list.
    public init(_ table: QualifiedName, alias: Identifier? = nil, assignments: [Assignment], conflict: UpdateConflict? = nil) {
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        guard !assignments.isEmpty else { self.init(error: .emptyClause(.assignments)); return }
        guard assignments.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        var state = MutationState()
        for assignment in assignments {
            guard state.admitNode(), state.admit(assignment.value) else { self.init(error: state.diagnostic ?? .limitExceeded(.nodes)); return }
        }
        self.init(table: table, alias: alias, assignments: assignments, conflict: conflict, state: state)
    }

    /// Adds a WHERE predicate without changing its semantics.
    public func `where`(_ condition: Expression) -> Self { var copy = self; copy.state.addPredicate(condition); return copy }
    /// Adds one named FROM source. SQLite determines matching and duplicate-row semantics.
    public func from(_ source: TableReference) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.source == nil else { copy.state.diagnostic = .duplicateClause(.from); return copy }
        guard !source.name.parts.isEmpty, source.name.parts.count <= 2 else { copy.state.diagnostic = .invalidQualification(.table, components: source.name.parts.count); return copy }
        if copy.state.admitNode() { copy.source = source }
        return copy
    }
    /// Adds a structured RETURNING list.
    public func returning(_ items: [Selection]) -> Self { var copy = self; copy.state.addReturning(items); return copy }
    /// Emits mutation SQL and separate bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedMutation {
        var emitter = SQLiteEmitter(profile: profile, limits: limits); return try emitter.emit(self)
    }
}

/// An immutable structured DELETE statement. Construction never executes SQL.
public struct Delete: Sendable {
    /// Target table name.
    public let table: QualifiedName
    /// Optional target alias.
    public let alias: Identifier?
    private var state: MutationState
    /// The first construction diagnostic, if any.
    public var diagnostic: SQLError? { state.diagnostic }
    /// Optional WHERE predicate.
    public var predicate: Expression? { state.predicate }
    /// Optional RETURNING items.
    public var returningItems: [Selection]? { state.returningItems }

    /// Constructs DELETE from a named table.
    public init(from table: QualifiedName, alias: Identifier? = nil) {
        if table.parts.isEmpty || table.parts.count > 2 {
            self.table = QualifiedName(""); self.alias = nil; self.state = MutationState()
            self.state.diagnostic = .invalidQualification(.table, components: table.parts.count)
        } else {
            self.table = table; self.alias = alias; self.state = MutationState()
        }
    }

    /// Adds a WHERE predicate without changing its semantics.
    public func `where`(_ condition: Expression) -> Self { var copy = self; copy.state.addPredicate(condition); return copy }
    /// Adds a structured RETURNING list.
    public func returning(_ items: [Selection]) -> Self { var copy = self; copy.state.addReturning(items); return copy }
    /// Emits mutation SQL and separate bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedMutation {
        var emitter = SQLiteEmitter(profile: profile, limits: limits); return try emitter.emit(self)
    }
}
