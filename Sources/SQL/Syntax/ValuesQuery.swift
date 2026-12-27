/// A bounded VALUES query with explicitly ordered expression rows.
public struct ValuesQuery: Sendable {
    /// The retained rows, or an empty list after a construction failure.
    public let rows: [[Expression]]
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    /// The number of columns in each retained row, or zero after failure.
    public let columnCount: Int
    let nodeCount: Int
    let embeddedDepth: Int

    private init(error: SQLError) {
        self.rows = []; self.diagnostic = error; self.columnCount = 0
        self.nodeCount = 1; self.embeddedDepth = 1
    }

    private init(rows: [[Expression]], width: Int, nodes: Int, depth: Int) {
        self.rows = rows; self.diagnostic = nil; self.columnCount = width
        self.nodeCount = nodes; self.embeddedDepth = depth
    }

    /// Creates nonempty, equally sized rows without retaining rejected children.
    public init(_ rows: [[Expression]]) {
        guard !rows.isEmpty else {
            self.init(error: .emptyValues); return
        }
        guard rows.count <= SyntaxLimits.maximumClauseItems else {
            self.init(error: .limitExceeded(.clauseItems)); return
        }
        let width = rows[0].count
        guard width > 0 else {
            self.init(error: .emptyValues); return
        }
        guard width <= SyntaxLimits.maximumClauseItems else {
            self.init(error: .limitExceeded(.clauseItems)); return
        }
        var nodes = 1
        var depth = 1
        for row in rows {
            guard row.count == width else {
                self.init(error: .mismatchedValuesWidth); return
            }
            guard nodes < SyntaxLimits.maximumNodes else {
                self.init(error: .limitExceeded(.nodes)); return
            }
            nodes += 1
            for expression in row {
                if case .invalid(let error) = expression.syntax {
                    self.init(error: error); return
                }
                guard expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                    self.init(error: .limitExceeded(.nodes)); return
                }
                nodes += expression.nodeCount
                depth = max(depth, expression.depth + 1)
            }
        }
        self.init(rows: rows, width: width, nodes: nodes, depth: depth)
    }

    /// Emits one VALUES statement and its separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }

    /// Emits this query for DuckDB, or throws when its meaning could change there.
    public func emit(profile: DuckDBProfile, limits: SQLLimits = .default) throws(SQLError) -> RenderedDuckDBSQL {
        try Query.values(self).emit(profile: profile, limits: limits)
    }
}
