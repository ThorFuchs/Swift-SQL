/// An explicit SQLite common-table-expression materialization hint.
public enum CTEMaterialization: String, Sendable {
    /// Request MATERIALIZED.
    case materialized = "MATERIALIZED"
    /// Request NOT MATERIALIZED.
    case notMaterialized = "NOT MATERIALIZED"
}

/// A structured SELECT, compound, VALUES or WITH query for admitted query roles.
public indirect enum Query: Sendable {
    /// A structured SELECT.
    case select(Select)
    /// A structured compound SELECT or VALUES query.
    case compound(CompoundSelect)
    /// Structured VALUES rows.
    case values(ValuesQuery)
    /// A structured WITH-prefixed query.
    case withSelect(WithSelect)

    var diagnostic: SQLError? {
        switch self {
        case .select(let query): query.diagnostic
        case .compound(let query): query.diagnostic
        case .values(let query): query.diagnostic
        case .withSelect(let query): query.diagnostic
        }
    }
    var nodeCount: Int {
        switch self {
        case .select(let query): query.nodeCount
        case .compound(let query): query.nodeCount
        case .values(let query): query.nodeCount
        case .withSelect(let query): query.nodeCount
        }
    }
    var embeddedDepth: Int {
        switch self {
        case .select(let query): query.embeddedDepth
        case .compound(let query): query.embeddedDepth
        case .values(let query): query.embeddedDepth
        case .withSelect(let query): query.embeddedDepth
        }
    }

    /// Emits this query for DuckDB, or throws when its meaning could change there.
    public func emit(profile: DuckDBProfile, limits: SQLLimits = .default) throws(SQLError) -> RenderedDuckDBSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emitDuckDB(self)
    }

    /// Emits this query as a standalone statement with ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        switch self {
        case .select(let query): try query.emit(profile: profile, limits: limits)
        case .compound(let query): try query.emit(profile: profile, limits: limits)
        case .values(let query): try query.emit(profile: profile, limits: limits)
        case .withSelect(let query): try query.emit(profile: profile, limits: limits)
        }
    }
}

/// A query used as a common-table-expression body.
public typealias CTEBody = Query

/// One bounded named common table expression and its structured body.
public struct CommonTableExpression: Sendable {
    /// The CTE name; an invalid value retains an empty name.
    public let name: Identifier
    /// Optional explicit column names; an explicit empty list diagnoses.
    public let columns: [Identifier]?
    /// Optional materialization hint.
    public let materialization: CTEMaterialization?
    /// The structured body, or nil after a construction failure.
    public let body: CTEBody?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    let nodeCount: Int
    let embeddedDepth: Int

    private init(error: SQLError) {
        self.name = Identifier(""); self.columns = nil; self.materialization = nil
        self.body = nil; self.diagnostic = error; self.nodeCount = 1; self.embeddedDepth = 1
    }

    private init(name: Identifier, columns: [Identifier]?, materialization: CTEMaterialization?, body: CTEBody) {
        self.name = name; self.columns = columns; self.materialization = materialization
        self.body = body; self.diagnostic = nil; self.nodeCount = body.nodeCount + 1
        self.embeddedDepth = body.embeddedDepth
    }

    /// Creates a CTE while checking column and complete body limits before retention.
    public init(_ name: Identifier, columns: [Identifier]? = nil,
                materialization: CTEMaterialization? = nil, body: CTEBody) {
        if let columns {
            guard !columns.isEmpty else { self.init(error: .emptyCTEColumns); return }
            guard columns.count <= SyntaxLimits.maximumClauseItems else {
                self.init(error: .limitExceeded(.clauseItems)); return
            }
        }
        if let error = body.diagnostic { self.init(error: error); return }
        guard body.embeddedDepth <= SyntaxLimits.maximumDepth else {
            self.init(error: .limitExceeded(.depth)); return
        }
        guard body.nodeCount < SyntaxLimits.maximumNodes else {
            self.init(error: .limitExceeded(.nodes)); return
        }
        self.init(name: name, columns: columns, materialization: materialization, body: body)
    }
}

/// A bounded WITH or WITH RECURSIVE prefix and structured query body.
public struct WithSelect: Sendable {
    /// The retained ordered CTEs, or an empty list after failure.
    public let ctes: [CommonTableExpression]
    /// Whether RECURSIVE is explicitly emitted.
    public let recursive: Bool
    /// The main SELECT supplied directly, or nil for a Query body or failure.
    public let body: Select?
    /// The main query supplied through the Query overload, or nil otherwise.
    public let queryBody: Query?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    let nodeCount: Int
    let embeddedDepth: Int

    private init(error: SQLError, recursive: Bool) {
        self.ctes = []; self.recursive = recursive; self.body = nil; self.queryBody = nil; self.diagnostic = error
        self.nodeCount = 1; self.embeddedDepth = 1
    }

    private init(ctes: [CommonTableExpression], recursive: Bool, body: Select, nodes: Int, depth: Int) {
        self.ctes = ctes; self.recursive = recursive; self.body = body; self.queryBody = nil; self.diagnostic = nil
        self.nodeCount = nodes; self.embeddedDepth = depth
    }

    private init(ctes: [CommonTableExpression], recursive: Bool, queryBody: Query, nodes: Int, depth: Int) {
        self.ctes = ctes; self.recursive = recursive; self.body = nil; self.queryBody = queryBody; self.diagnostic = nil
        self.nodeCount = nodes; self.embeddedDepth = depth
    }

    /// Creates a WITH prefix, checking all CTEs and the main SELECT before retention.
    public init(_ ctes: [CommonTableExpression], recursive: Bool = false, body: Select) {
        guard !ctes.isEmpty else { self.init(error: .emptyCTEList, recursive: recursive); return }
        guard ctes.count <= SyntaxLimits.maximumClauseItems else {
            self.init(error: .limitExceeded(.clauseItems), recursive: recursive); return
        }
        var nodes = 1
        var depth = body.embeddedDepth
        for cte in ctes {
            if let error = cte.diagnostic { self.init(error: error, recursive: recursive); return }
            guard cte.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                self.init(error: .limitExceeded(.nodes), recursive: recursive); return
            }
            nodes += cte.nodeCount
            depth = max(depth, cte.embeddedDepth + 1)
        }
        if let error = body.diagnostic { self.init(error: error, recursive: recursive); return }
        guard body.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
            self.init(error: .limitExceeded(.nodes), recursive: recursive); return
        }
        self.init(ctes: ctes, recursive: recursive, body: body, nodes: nodes + body.nodeCount, depth: depth)
    }

    /// Creates a WITH prefix whose main query is a SELECT, compound or VALUES query.
    public init(_ ctes: [CommonTableExpression], recursive: Bool = false, body: Query) {
        guard !ctes.isEmpty else { self.init(error: .emptyCTEList, recursive: recursive); return }
        guard ctes.count <= SyntaxLimits.maximumClauseItems else {
            self.init(error: .limitExceeded(.clauseItems), recursive: recursive); return
        }
        var nodes = 1
        var depth = body.embeddedDepth
        for cte in ctes {
            if let error = cte.diagnostic { self.init(error: error, recursive: recursive); return }
            guard cte.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                self.init(error: .limitExceeded(.nodes), recursive: recursive); return
            }
            nodes += cte.nodeCount
            depth = max(depth, cte.embeddedDepth + 1)
        }
        if let error = body.diagnostic { self.init(error: error, recursive: recursive); return }
        if case .withSelect = body { self.init(error: .invalidWithMain, recursive: recursive); return }
        guard body.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
            self.init(error: .limitExceeded(.nodes), recursive: recursive); return
        }
        self.init(ctes: ctes, recursive: recursive, queryBody: body, nodes: nodes + body.nodeCount, depth: depth)
    }

    /// Emits the WITH-prefixed query and separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }

    /// Emits this query for DuckDB, or throws when its meaning could change there.
    public func emit(profile: DuckDBProfile, limits: SQLLimits = .default) throws(SQLError) -> RenderedDuckDBSQL {
        try Query.withSelect(self).emit(profile: profile, limits: limits)
    }
}
