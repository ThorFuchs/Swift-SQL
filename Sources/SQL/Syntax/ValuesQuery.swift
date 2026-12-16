/// A bounded top-level VALUES statement with explicitly ordered expression rows.
public struct ValuesQuery: Sendable {
    /// The retained rows, or an empty list after a construction failure.
    public let rows: [[Expression]]
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    /// The number of columns in each retained row, or zero after failure.
    public let columnCount: Int

    /// Creates nonempty, equally sized rows without retaining rejected children.
    public init(_ rows: [[Expression]]) {
        guard !rows.isEmpty else {
            self.rows = []; self.diagnostic = .emptyValues; self.columnCount = 0; return
        }
        guard rows.count <= SyntaxLimits.maximumClauseItems else {
            self.rows = []; self.diagnostic = .limitExceeded(.clauseItems); self.columnCount = 0; return
        }
        let width = rows[0].count
        guard width > 0 else {
            self.rows = []; self.diagnostic = .emptyValues; self.columnCount = 0; return
        }
        guard width <= SyntaxLimits.maximumClauseItems else {
            self.rows = []; self.diagnostic = .limitExceeded(.clauseItems); self.columnCount = 0; return
        }
        var nodes = 1
        for row in rows {
            guard row.count == width else {
                self.rows = []; self.diagnostic = .mismatchedValuesWidth; self.columnCount = 0; return
            }
            guard nodes < SyntaxLimits.maximumNodes else {
                self.rows = []; self.diagnostic = .limitExceeded(.nodes); self.columnCount = 0; return
            }
            nodes += 1
            for expression in row {
                if case .invalid(let error) = expression.syntax {
                    self.rows = []; self.diagnostic = error; self.columnCount = 0; return
                }
                guard expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                    self.rows = []; self.diagnostic = .limitExceeded(.nodes); self.columnCount = 0; return
                }
                nodes += expression.nodeCount
            }
        }
        self.rows = rows; self.diagnostic = nil; self.columnCount = width
    }

    /// Emits one VALUES statement and its separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
