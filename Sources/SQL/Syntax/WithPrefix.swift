/// A bounded WITH or WITH RECURSIVE prefix of an INSERT, UPDATE or DELETE.
public struct WithPrefix: Sendable {
    /// The nonempty common table expressions in source order.
    public let ctes: [CommonTableExpression]
    /// Whether RECURSIVE is explicitly emitted.
    public let recursive: Bool

    /// Checks every CTE and adds the prefix's nodes to the statement's count.
    init(_ ctes: [CommonTableExpression], recursive: Bool, statementNodes: inout Int) throws(SQLError) {
        guard !ctes.isEmpty else { throw .emptyCTEList }
        guard ctes.count <= SyntaxLimits.maximumClauseItems else { throw .limitExceeded(.clauseItems) }
        guard statementNodes < SyntaxLimits.maximumNodes else { throw .limitExceeded(.nodes) }
        var nodes = statementNodes + 1
        for cte in ctes {
            if let error = cte.diagnostic { throw error }
            guard cte.nodeCount <= SyntaxLimits.maximumNodes - nodes else { throw .limitExceeded(.nodes) }
            nodes += cte.nodeCount
        }
        self.ctes = ctes; self.recursive = recursive
        statementNodes = nodes
    }
}
