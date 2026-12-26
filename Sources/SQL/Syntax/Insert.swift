/// SQLite INSERT conflict actions; SQLite determines constraint behavior.
public enum InsertConflict: String, Sendable {
    /// INSERT OR ROLLBACK.
    case rollback = "ROLLBACK"
    /// INSERT OR ABORT.
    case abort = "ABORT"
    /// INSERT OR FAIL.
    case fail = "FAIL"
    /// INSERT OR IGNORE.
    case ignore = "IGNORE"
    /// INSERT OR REPLACE.
    case replace = "REPLACE"
}

/// A bounded INSERT source in the currently admitted F3A subset.
public enum InsertSource: Sendable {
    /// One or more structured VALUES rows.
    case values(ValuesQuery)
    /// SQLite DEFAULT VALUES.
    case defaultValues
    /// A structured SELECT, compound, VALUES or WITH query.
    case query(Query)
}

/// A bounded ON CONFLICT DO NOTHING clause with an optional column target.
public struct UpsertDoNothing: Sendable {
    /// Conflict target columns, or nil for any applicable uniqueness conflict.
    public let target: [Identifier]?
    init(target: [Identifier]?) { self.target = target }
}

/// A bounded ON CONFLICT DO UPDATE clause with ordered assignments.
public struct UpsertDoUpdate: Sendable {
    /// Conflict target columns, or nil for any applicable uniqueness conflict.
    public let target: [Identifier]?
    /// All scalar and tuple assignments in source order.
    public let assignmentContributions: [AssignmentContribution]
    /// Scalar assignments in their original relative order.
    public var assignments: [Assignment] {
        assignmentContributions.compactMap { if case .column(let assignment) = $0 { return assignment }; return nil }
    }
    /// Optional update predicate.
    public let predicate: Expression?
    init(target: [Identifier]?, assignments: [Assignment], predicate: Expression?) {
        self.target = target; self.assignmentContributions = assignments.map(AssignmentContribution.column); self.predicate = predicate
    }
    init(target: [Identifier]?, contributions: [AssignmentContribution], predicate: Expression?) {
        self.target = target; self.assignmentContributions = contributions; self.predicate = predicate
    }
}

/// An immutable structured INSERT statement. Construction never executes SQL.
public struct Insert: Sendable {
    /// The one- or two-component target table name.
    public let table: QualifiedName
    /// An optional explicit column list.
    public let columns: [Identifier]?
    /// VALUES rows or DEFAULT VALUES.
    public let source: InsertSource
    /// An optional SQLite conflict action.
    public let conflict: InsertConflict?
    /// Optional RETURNING items in source order.
    public private(set) var returningItems: [Selection]?
    /// Optional ON CONFLICT DO NOTHING clause.
    public private(set) var upsertDoNothing: UpsertDoNothing?
    /// Optional ON CONFLICT DO UPDATE clause.
    public private(set) var upsertDoUpdate: UpsertDoUpdate?
    /// Optional WITH prefix.
    public private(set) var withPrefix: WithPrefix?
    /// The first construction diagnostic, if any.
    public private(set) var diagnostic: SQLError?
    private var retainedNodes: Int

    private init(error: SQLError) {
        table = QualifiedName(""); columns = nil; source = .defaultValues; conflict = nil
        returningItems = nil; upsertDoNothing = nil; upsertDoUpdate = nil; diagnostic = error; retainedNodes = 1
    }

    private init(table: QualifiedName, columns: [Identifier]?, source: InsertSource, conflict: InsertConflict?, nodes: Int) {
        self.table = table; self.columns = columns; self.source = source; self.conflict = conflict
        self.returningItems = nil; self.upsertDoNothing = nil; self.upsertDoUpdate = nil; self.diagnostic = nil; self.retainedNodes = nodes
    }

    /// Constructs an INSERT from structured VALUES rows and an optional column list.
    public init(into table: QualifiedName, columns: [Identifier]? = nil, values: ValuesQuery, conflict: InsertConflict? = nil) {
        if let error = values.diagnostic { self.init(error: error); return }
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        if let columns {
            guard !columns.isEmpty else { self.init(error: .emptyClause(.insertColumns)); return }
            guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
            guard columns.count == values.columnCount else { self.init(error: .mismatchedInsertWidth); return }
        }
        guard values.nodeCount <= SyntaxLimits.maximumNodes - 2 else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(table: table, columns: columns, source: .values(values), conflict: conflict, nodes: values.nodeCount + 2)
    }

    /// Constructs INSERT DEFAULT VALUES with an optional conflict action.
    public init(defaultValuesInto table: QualifiedName, conflict: InsertConflict? = nil) {
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        self.init(table: table, columns: nil, source: .defaultValues, conflict: conflict, nodes: 2)
    }

    /// Constructs INSERT from a structured query. SQLite validates result-column width.
    public init(into table: QualifiedName, columns: [Identifier]? = nil, query: Query, conflict: InsertConflict? = nil) {
        if let error = query.diagnostic { self.init(error: error); return }
        guard !table.parts.isEmpty, table.parts.count <= 2 else { self.init(error: .invalidQualification(.table, components: table.parts.count)); return }
        if let columns {
            guard !columns.isEmpty else { self.init(error: .emptyClause(.insertColumns)); return }
            guard columns.count <= SyntaxLimits.maximumClauseItems else { self.init(error: .limitExceeded(.clauseItems)); return }
        }
        guard query.nodeCount <= SyntaxLimits.maximumNodes - 2 else { self.init(error: .limitExceeded(.nodes)); return }
        self.init(table: table, columns: columns, source: .query(query), conflict: conflict, nodes: query.nodeCount + 2)
    }

    /// Adds one ON CONFLICT DO NOTHING clause; SQLite resolves the target and conflicts.
    public func onConflictDoNothing(target: [Identifier]? = nil) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.upsertDoNothing == nil, copy.upsertDoUpdate == nil else { copy.diagnostic = .duplicateClause(.upsert); return copy }
        if case .defaultValues = copy.source { copy.diagnostic = .invalidUpsertSource; return copy }
        if let target {
            guard !target.isEmpty else { copy.diagnostic = .emptyClause(.upsert); return copy }
            guard target.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        }
        guard copy.retainedNodes < SyntaxLimits.maximumNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
        copy.retainedNodes += 1
        copy.upsertDoNothing = UpsertDoNothing(target: target)
        return copy
    }

    /// Adds one ON CONFLICT DO UPDATE with scalar assignments and an optional predicate.
    public func onConflictDoUpdate(target: [Identifier]? = nil, assignments: [Assignment], predicate: Expression? = nil) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.upsertDoNothing == nil, copy.upsertDoUpdate == nil else { copy.diagnostic = .duplicateClause(.upsert); return copy }
        if case .defaultValues = copy.source { copy.diagnostic = .invalidUpsertSource; return copy }
        if let target {
            guard !target.isEmpty else { copy.diagnostic = .emptyClause(.upsert); return copy }
            guard target.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        }
        guard !assignments.isEmpty else { copy.diagnostic = .emptyClause(.assignments); return copy }
        guard assignments.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        guard copy.retainedNodes < SyntaxLimits.maximumNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
        copy.retainedNodes += 1
        for assignment in assignments {
            guard copy.retainedNodes < SyntaxLimits.maximumNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
            copy.retainedNodes += 1
            if case .invalid(let error) = assignment.value.syntax { copy.diagnostic = error; return copy }
            guard assignment.value.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
            copy.retainedNodes += assignment.value.nodeCount
        }
        if let predicate {
            if case .invalid(let error) = predicate.syntax { copy.diagnostic = error; return copy }
            guard predicate.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
            copy.retainedNodes += predicate.nodeCount
        }
        copy.upsertDoUpdate = UpsertDoUpdate(target: target, assignments: assignments, predicate: predicate)
        return copy
    }

    /// Adds one ON CONFLICT DO UPDATE with ordered scalar and tuple assignments.
    public func onConflictDoUpdate(target: [Identifier]? = nil, contributions: [AssignmentContribution], predicate: Expression? = nil) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.upsertDoNothing == nil, copy.upsertDoUpdate == nil else { copy.diagnostic = .duplicateClause(.upsert); return copy }
        if case .defaultValues = copy.source { copy.diagnostic = .invalidUpsertSource; return copy }
        if let target {
            guard !target.isEmpty else { copy.diagnostic = .emptyClause(.upsert); return copy }
            guard target.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        }
        guard !contributions.isEmpty else { copy.diagnostic = .emptyClause(.assignments); return copy }
        guard contributions.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        var state = MutationState(); state.nodes = copy.retainedNodes
        guard state.admitNode() else { copy.diagnostic = state.diagnostic; return copy }
        for contribution in contributions {
            guard state.admitNode() else { copy.diagnostic = state.diagnostic; return copy }
            switch contribution {
            case .column(let assignment):
                guard state.admit(assignment.value) else { copy.diagnostic = state.diagnostic; return copy }
            case .tuple(let assignment):
                if let error = assignment.diagnostic { copy.diagnostic = error; return copy }
                guard state.admit(assignment.row) else { copy.diagnostic = state.diagnostic; return copy }
            case .queryTuple(let assignment):
                if let error = assignment.diagnostic { copy.diagnostic = error; return copy }
                guard let query = assignment.query else { copy.diagnostic = .emptyClause(.assignments); return copy }
                guard query.nodeCount <= SyntaxLimits.maximumNodes - state.nodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
                state.nodes += query.nodeCount
            }
        }
        if let predicate, !state.admit(predicate) { copy.diagnostic = state.diagnostic; return copy }
        copy.retainedNodes = state.nodes
        copy.upsertDoUpdate = UpsertDoUpdate(target: target, contributions: contributions, predicate: predicate)
        return copy
    }

    /// Adds a structured RETURNING list; SQLite determines expression legality.
    public func returning(_ items: [Selection]) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.returningItems == nil else { copy.diagnostic = .duplicateClause(.returning); return copy }
        guard !items.isEmpty else { copy.diagnostic = .emptyClause(.returning); return copy }
        guard items.count <= SyntaxLimits.maximumClauseItems else { copy.diagnostic = .limitExceeded(.clauseItems); return copy }
        for item in items {
            guard copy.retainedNodes < SyntaxLimits.maximumNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
            copy.retainedNodes += 1
            switch item {
            case .wildcard(let table):
                if table != nil { copy.diagnostic = .invalidReturningWildcard; return copy }
            case .expression(let expression, _):
                if case .invalid(let error) = expression.syntax { copy.diagnostic = error; return copy }
                guard expression.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodes else { copy.diagnostic = .limitExceeded(.nodes); return copy }
                copy.retainedNodes += expression.nodeCount
            }
        }
        copy.returningItems = items
        return copy
    }

    /// Adds one WITH prefix. SQLite resolves its names in the statement's queries and sources.
    public func with(_ ctes: [CommonTableExpression], recursive: Bool = false) -> Self {
        guard diagnostic == nil else { return self }
        var copy = self
        guard copy.withPrefix == nil else { copy.diagnostic = .duplicateClause(.with); return copy }
        do throws(SQLError) { copy.withPrefix = try WithPrefix(ctes, recursive: recursive, statementNodes: &copy.retainedNodes) }
        catch { copy.diagnostic = error }
        return copy
    }

    /// Emits SQL and separate bindings without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedMutation {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
