/// Explicit SQLite compound SELECT operators.
public enum CompoundOperator: String, Sendable {
    /// UNION removes duplicates under native SQLite rules.
    case union = "UNION"
    /// UNION ALL retains duplicate rows.
    case unionAll = "UNION ALL"
    /// INTERSECT retains rows appearing in both inputs.
    case intersect = "INTERSECT"
    /// EXCEPT retains rows from the left input absent from the right.
    case except = "EXCEPT"
}

/// One operator and subsequent SELECT term in a compound statement.
public struct CompoundTerm: Sendable {
    /// The explicit compound operator.
    public let operation: CompoundOperator
    /// The subsequent structured SELECT.
    public let select: Select
}

/// A subsequent SELECT or VALUES term and its explicit compound operator.
public enum CompoundContribution: Sendable {
    /// A structured SELECT term.
    case select(CompoundTerm)
    /// Structured VALUES rows following an operator.
    case values(CompoundOperator, ValuesQuery)
}

/// A bounded, ordered compound of SELECT and VALUES terms.
/// Local ORDER BY and LIMIT diagnose; compound-wide clauses are explicit.
public struct CompoundSelect: Sendable {
    /// The first SELECT term, absent when its construction failed.
    public private(set) var first: Select? = nil
    /// The first VALUES term, exclusive with the first SELECT term.
    public private(set) var firstValues: ValuesQuery? = nil
    /// All subsequent SELECT and VALUES terms, in source order.
    public private(set) var contributions: [CompoundContribution] = []
    /// Subsequent SELECT terms in their original relative order.
    public var terms: [CompoundTerm] {
        contributions.compactMap { contribution in
            if case .select(let term) = contribution { return term }
            return nil
        }
    }
    /// The optional compound-wide ordering terms.
    public private(set) var ordering: [OrderingTerm]?
    /// The optional compound-wide LIMIT and OFFSET.
    public private(set) var rowLimit: RowLimit?
    private var constructionError: SQLError?
    private var retainedNodeCount = 1
    var nodeCount: Int { retainedNodeCount }
    var embeddedDepth: Int {
        var depth = first?.embeddedDepth ?? firstValues?.embeddedDepth ?? 1
        for contribution in contributions {
            switch contribution {
            case .select(let term): depth = max(depth, term.select.embeddedDepth)
            case .values(_, let values): depth = max(depth, values.embeddedDepth)
            }
        }
        if let ordering {
            for term in ordering {
                if case .expression(let expression) = term.target { depth = max(depth, expression.depth + 1) }
            }
        }
        if let rowLimit {
            depth = max(depth, rowLimit.count.depth + 1)
            if let offset = rowLimit.offset { depth = max(depth, offset.depth + 1) }
        }
        return depth
    }

    /// The first construction diagnostic, if any.
    public var diagnostic: SQLError? { constructionError }

    /// Starts a compound statement with one structured SELECT.
    public init(_ first: Select) {
        if let error = first.diagnostic { constructionError = error; return }
        guard first.nodeCount <= SyntaxLimits.maximumNodes - retainedNodeCount else {
            constructionError = .limitExceeded(.nodes); return
        }
        retainedNodeCount += first.nodeCount
        self.first = first
    }

    /// Starts a compound statement with structured VALUES rows.
    public init(_ first: ValuesQuery) {
        if let error = first.diagnostic { constructionError = error; return }
        guard first.nodeCount <= SyntaxLimits.maximumNodes - retainedNodeCount else {
            constructionError = .limitExceeded(.nodes); return
        }
        retainedNodeCount += first.nodeCount
        self.firstValues = first
    }

    /// Appends an explicit operator and term, with graph-wide retention limits.
    public func appending(_ operation: CompoundOperator, _ select: Select) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.contributions.count < SyntaxLimits.maximumClauseItems - 1 else {
            copy.constructionError = .limitExceeded(.clauseItems); return copy
        }
        if let error = select.diagnostic { copy.constructionError = error; return copy }
        guard select.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodeCount else {
            copy.constructionError = .limitExceeded(.nodes); return copy
        }
        copy.retainedNodeCount += select.nodeCount
        copy.contributions.append(.select(CompoundTerm(operation: operation, select: select)))
        return copy
    }

    /// Appends an explicit operator and VALUES term with graph-wide retention limits.
    public func appending(_ operation: CompoundOperator, _ values: ValuesQuery) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.contributions.count < SyntaxLimits.maximumClauseItems - 1 else {
            copy.constructionError = .limitExceeded(.clauseItems); return copy
        }
        if let error = values.diagnostic { copy.constructionError = error; return copy }
        guard values.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodeCount else {
            copy.constructionError = .limitExceeded(.nodes); return copy
        }
        copy.retainedNodeCount += values.nodeCount
        copy.contributions.append(.values(operation, values))
        return copy
    }

    /// Adds a compound-wide ORDER BY list; repeated clauses diagnose.
    public func orderBy(_ terms: [OrderingTerm]) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.ordering == nil else { copy.constructionError = .duplicateClause(.orderBy); return copy }
        guard terms.count <= SyntaxLimits.maximumClauseItems else {
            copy.constructionError = .limitExceeded(.clauseItems); return copy
        }
        for term in terms {
            guard copy.admit(1) else { return copy }
            if case .expression(let expression) = term.target, !copy.admit(expression) { return copy }
        }
        copy.ordering = terms
        return copy
    }

    /// Adds a compound-wide LIMIT and optional OFFSET; repetition diagnoses.
    public func limit(_ count: Expression, offset: Expression? = nil) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.rowLimit == nil else { copy.constructionError = .duplicateClause(.limit); return copy }
        guard copy.admit(count) else { return copy }
        if let offset, !copy.admit(offset) { return copy }
        copy.rowLimit = RowLimit(count, offset: offset)
        return copy
    }

    private mutating func admit(_ count: Int) -> Bool {
        guard count <= SyntaxLimits.maximumNodes - retainedNodeCount else {
            constructionError = .limitExceeded(.nodes); return false
        }
        retainedNodeCount += count
        return true
    }

    private mutating func admit(_ expression: Expression) -> Bool {
        if case .invalid(let error) = expression.syntax { constructionError = error; return false }
        return admit(expression.nodeCount)
    }

    /// Emits one compound SQL statement and separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }

    /// Emits this query for DuckDB, or throws when its meaning could change there.
    public func emit(profile: DuckDBProfile, limits: SQLLimits = .default) throws(SQLError) -> RenderedDuckDBSQL {
        try Query.compound(self).emit(profile: profile, limits: limits)
    }
}
