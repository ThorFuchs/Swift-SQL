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

/// A bounded, ordered top-level compound of SELECT terms.
/// Local ORDER BY and LIMIT are outside this subset and diagnose on emission.
public struct CompoundSelect: Sendable {
    /// The first SELECT term, absent when its construction failed.
    public private(set) var first: Select? = nil
    /// Subsequent SELECT terms, in source order.
    public private(set) var terms: [CompoundTerm] = []
    private var constructionError: SQLError?
    private var retainedNodeCount = 1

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

    /// Appends an explicit operator and term, with graph-wide retention limits.
    public func appending(_ operation: CompoundOperator, _ select: Select) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.terms.count < SyntaxLimits.maximumClauseItems - 1 else {
            copy.constructionError = .limitExceeded(.clauseItems); return copy
        }
        if let error = select.diagnostic { copy.constructionError = error; return copy }
        guard select.nodeCount <= SyntaxLimits.maximumNodes - copy.retainedNodeCount else {
            copy.constructionError = .limitExceeded(.nodes); return copy
        }
        copy.retainedNodeCount += select.nodeCount
        copy.terms.append(CompoundTerm(operation: operation, select: select))
        return copy
    }

    /// Emits one compound SQL statement and separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
