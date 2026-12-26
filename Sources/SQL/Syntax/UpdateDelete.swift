/// One structured UPDATE column assignment.
public struct Assignment: Sendable {
    /// The unqualified target column name.
    public let column: Identifier
    /// The structured new value expression.
    public let value: Expression

    /// Creates one assignment without evaluating it.
    public init(_ column: Identifier, value: Expression) { self.column = column; self.value = value }
}

/// A bounded multi-column assignment from one structured row value.
public struct TupleAssignment: Sendable {
    /// Ordered unqualified target column names.
    public let columns: [Identifier]
    /// The structured row value.
    public let row: RowValue
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        columns = []; row = RowValue([]); diagnostic = error
    }

    private init(columns: [Identifier], row: RowValue) {
        self.columns = columns; self.row = row; self.diagnostic = nil
    }

    /// Constructs a tuple assignment with matching nonempty column and row widths.
    public init(_ columns: [Identifier], row: RowValue) {
        if let error = row.diagnostic { self.init(error: error); return }
        guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        guard columns.count == row.elements.count else { self.init(error: .mismatchedRowArity); return }
        self.init(columns: columns, row: row)
    }
}

/// A bounded multi-column assignment from a structured query.
public struct QueryTupleAssignment: Sendable {
    /// Ordered unqualified target column names.
    public let columns: [Identifier]
    /// The query, or nil when construction failed.
    public let query: Query?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    /// Constructs a query-valued assignment. SQLite checks the result width.
    public init(_ columns: [Identifier], query: Query) {
        let error: SQLError?
        if let problem = query.diagnostic { error = problem }
        else if columns.isEmpty { error = .emptyClause(.assignments) }
        else if columns.count > SyntaxLimits.maximumClauseItems { error = .limitExceeded(.clauseItems) }
        else if query.embeddedDepth > SyntaxLimits.maximumDepth { error = .limitExceeded(.depth) }
        else { error = nil }
        self.columns = error == nil ? columns : []
        self.query = error == nil ? query : nil
        self.diagnostic = error
    }
}

/// An ordered single-column or tuple UPDATE assignment.
public enum AssignmentContribution: Sendable {
    /// One scalar assignment.
    case column(Assignment)
    /// A row-value assignment to multiple columns.
    case tuple(TupleAssignment)
    /// A query-valued assignment to one or more columns.
    case queryTuple(QueryTupleAssignment)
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
    var withPrefix: WithPrefix?

    mutating func addWith(_ ctes: [CommonTableExpression], recursive: Bool) {
        guard diagnostic == nil else { return }
        guard withPrefix == nil else { diagnostic = .duplicateClause(.with); return }
        do throws(SQLError) { withPrefix = try WithPrefix(ctes, recursive: recursive, statementNodes: &nodes) }
        catch { diagnostic = error }
    }

    mutating func admitNode() -> Bool {
        guard nodes < SyntaxLimits.maximumNodes else { diagnostic = .limitExceeded(.nodes); return false }
        nodes += 1; return true
    }

    mutating func admit(_ expression: Expression) -> Bool {
        if case .invalid(let error) = expression.syntax { diagnostic = error; return false }
        guard expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { diagnostic = .limitExceeded(.nodes); return false }
        nodes += expression.nodeCount; return true
    }

    mutating func admit(_ row: RowValue) -> Bool {
        if let error = row.diagnostic { diagnostic = error; return false }
        guard row.depth <= SyntaxLimits.maximumDepth else { diagnostic = .limitExceeded(.depth); return false }
        guard row.nodeCount <= SyntaxLimits.maximumNodes - nodes else { diagnostic = .limitExceeded(.nodes); return false }
        nodes += row.nodeCount; return true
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
    /// All single-column and tuple assignment contributions in source order.
    public let assignmentContributions: [AssignmentContribution]
    /// Single-column assignments in their original relative order.
    public var assignments: [Assignment] {
        assignmentContributions.compactMap { if case .column(let assignment) = $0 { return assignment }; return nil }
    }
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
    /// Optional WITH prefix.
    public var withPrefix: WithPrefix? { state.withPrefix }

    private init(error: SQLError) {
        table = QualifiedName(""); alias = nil; assignmentContributions = []; conflict = nil; source = nil
        state = MutationState(); state.diagnostic = error
    }

    private init(table: QualifiedName, alias: Identifier?, contributions: [AssignmentContribution], conflict: UpdateConflict?, state: MutationState) {
        self.table = table; self.alias = alias; self.assignmentContributions = contributions; self.conflict = conflict; self.source = nil; self.state = state
    }

    /// Constructs UPDATE with a nonempty bounded assignment list.
    public init(_ table: QualifiedName, alias: Identifier? = nil, assignments: [Assignment], conflict: UpdateConflict? = nil) {
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        guard !assignments.isEmpty else { self.init(error: .emptyClause(.assignments)); return }
        guard assignments.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        self.init(table, alias: alias, contributions: assignments.map(AssignmentContribution.column), conflict: conflict)
    }

    /// Constructs UPDATE with ordered scalar and tuple assignment contributions.
    public init(_ table: QualifiedName, alias: Identifier? = nil, contributions: [AssignmentContribution], conflict: UpdateConflict? = nil) {
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        guard !contributions.isEmpty else { self.init(error: .emptyClause(.assignments)); return }
        guard contributions.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        var state = MutationState()
        for contribution in contributions {
            guard state.admitNode() else { self.init(error: state.diagnostic ?? .limitExceeded(.nodes)); return }
            switch contribution {
            case .column(let assignment):
                guard state.admit(assignment.value) else { self.init(error: state.diagnostic ?? .limitExceeded(.nodes)); return }
            case .tuple(let assignment):
                if let error = assignment.diagnostic { self.init(error: error); return }
                guard state.admit(assignment.row) else { self.init(error: state.diagnostic ?? .limitExceeded(.nodes)); return }
            case .queryTuple(let assignment):
                if let error = assignment.diagnostic { self.init(error: error); return }
                guard let query = assignment.query else { self.init(error: .emptyClause(.assignments)); return }
                guard query.nodeCount <= SyntaxLimits.maximumNodes - state.nodes else { self.init(error: .limitExceeded(.nodes)); return }
                state.nodes += query.nodeCount
            }
        }
        self.init(table: table, alias: alias, contributions: contributions, conflict: conflict, state: state)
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
    /// Adds one WITH prefix. SQLite resolves its names in the statement's queries and sources.
    public func with(_ ctes: [CommonTableExpression], recursive: Bool = false) -> Self { var copy = self; copy.state.addWith(ctes, recursive: recursive); return copy }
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
    /// Optional WITH prefix.
    public var withPrefix: WithPrefix? { state.withPrefix }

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
    /// Adds one WITH prefix. SQLite resolves its names in the statement's queries and sources.
    public func with(_ ctes: [CommonTableExpression], recursive: Bool = false) -> Self { var copy = self; copy.state.addWith(ctes, recursive: recursive); return copy }
    /// Emits mutation SQL and separate bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedMutation {
        var emitter = SQLiteEmitter(profile: profile, limits: limits); return try emitter.emit(self)
    }
}
