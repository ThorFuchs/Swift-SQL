/// Zero-argument window functions admitted by the current analytic profile.
public enum WindowFunction: String, Sendable {
    /// row_number().
    case rowNumber = "row_number"
    /// rank().
    case rank = "rank"
    /// dense_rank().
    case denseRank = "dense_rank"
    /// percent_rank().
    case percentRank = "percent_rank"
    /// cume_dist().
    case cumulativeDistribution = "cume_dist"
}

/// Fixed argument forms for SQLite's positional window value functions.
public enum WindowValueCall: Sendable {
    /// lag(value), using SQLite's default offset and default value.
    case lag(Expression)
    /// lag(value, offset).
    case lagOffset(Expression, Expression)
    /// lag(value, offset, default).
    case lagDefault(Expression, Expression, Expression)
    /// lead(value), using SQLite's default offset and default value.
    case lead(Expression)
    /// lead(value, offset).
    case leadOffset(Expression, Expression)
    /// lead(value, offset, default).
    case leadDefault(Expression, Expression, Expression)
    /// first_value(value).
    case firstValue(Expression)
    /// last_value(value).
    case lastValue(Expression)
    /// nth_value(value, position).
    case nthValue(Expression, Expression)

    var sqlName: String {
        switch self {
        case .lag, .lagOffset, .lagDefault: "lag"
        case .lead, .leadOffset, .leadDefault: "lead"
        case .firstValue: "first_value"
        case .lastValue: "last_value"
        case .nthValue: "nth_value"
        }
    }

    var arguments: [Expression] {
        switch self {
        case .lag(let value), .lead(let value), .firstValue(let value), .lastValue(let value): [value]
        case .lagOffset(let value, let offset), .leadOffset(let value, let offset), .nthValue(let value, let offset): [value, offset]
        case .lagDefault(let value, let offset, let fallback), .leadDefault(let value, let offset, let fallback): [value, offset, fallback]
        }
    }
}

/// SQLite frame unit for an inline window.
public enum WindowFrameUnit: String, Sendable {
    /// Count individual rows.
    case rows = "ROWS"
    /// Compare ordering values.
    case range = "RANGE"
    /// Count peer groups.
    case groups = "GROUPS"
}

/// One structured window frame boundary.
public enum WindowFrameBoundary: Sendable {
    /// The beginning of the partition.
    case unboundedPreceding
    /// A preceding offset evaluated by SQLite.
    case preceding(Expression)
    /// The current row or its peer group, depending on the frame unit.
    case currentRow
    /// A following offset evaluated by SQLite.
    case following(Expression)
    /// The end of the partition.
    case unboundedFollowing

    var rank: Int {
        switch self {
        case .unboundedPreceding: 0
        case .preceding: 1
        case .currentRow: 2
        case .following: 3
        case .unboundedFollowing: 4
        }
    }
    var offset: Expression? {
        switch self {
        case .preceding(let value), .following(let value): value
        default: nil
        }
    }
}

/// Optional exclusion from a window frame.
public enum WindowFrameExclusion: String, Sendable {
    /// Explicitly retain all frame rows.
    case noOthers = "NO OTHERS"
    /// Exclude the current row.
    case currentRow = "CURRENT ROW"
    /// Exclude the current row and its peers.
    case group = "GROUP"
    /// Exclude peers except the current row.
    case ties = "TIES"
}

/// A bounded explicit frame. SQLite validates offsets and ordering context.
public struct WindowFrame: Sendable {
    /// Frame unit.
    public let unit: WindowFrameUnit
    /// First boundary.
    public let start: WindowFrameBoundary
    /// Optional second boundary for BETWEEN.
    public let end: WindowFrameBoundary?
    /// Optional EXCLUDE form.
    public let exclusion: WindowFrameExclusion?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    let nodeCount: Int
    let depth: Int

    private init(error: SQLError) {
        unit = .rows; start = .currentRow; end = nil; exclusion = nil
        diagnostic = error; nodeCount = 1; depth = 1
    }

    private init(unit: WindowFrameUnit, start: WindowFrameBoundary, end: WindowFrameBoundary?, exclusion: WindowFrameExclusion?, nodes: Int, depth: Int) {
        self.unit = unit; self.start = start; self.end = end; self.exclusion = exclusion
        self.diagnostic = nil; self.nodeCount = nodes; self.depth = depth
    }

    /// Constructs a single-boundary or BETWEEN frame without retaining invalid syntax.
    public init(_ unit: WindowFrameUnit, start: WindowFrameBoundary, end: WindowFrameBoundary? = nil, exclusion: WindowFrameExclusion? = nil) {
        for boundary in [start] + (end.map { [$0] } ?? []) {
            if let offset = boundary.offset, case .invalid(let error) = offset.syntax {
                self.init(error: error); return
            }
        }
        guard start.rank < 4, (end?.rank ?? 2) > 0, start.rank <= (end?.rank ?? 2) else {
            self.init(error: .invalidWindowFrame); return
        }
        var nodes = 1
        var depth = 1
        for boundary in [start] + (end.map { [$0] } ?? []) {
            guard nodes < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += 1
            if let offset = boundary.offset {
                guard offset.depth < SyntaxLimits.maximumDepth else { self.init(error: .limitExceeded(.depth)); return }
                guard offset.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
                nodes += offset.nodeCount; depth = max(depth, offset.depth + 1)
            }
        }
        self.init(unit: unit, start: start, end: end, exclusion: exclusion, nodes: nodes, depth: depth)
    }
}

/// One expression ordering within an inline window specification.
public struct WindowOrdering: Sendable {
    /// The structured ordering expression.
    public let expression: Expression
    /// The optional sort direction.
    public let direction: SortDirection?
    /// The optional explicit NULL placement.
    public let nulls: NullOrder?

    /// Creates a window ordering expression with optional direction and NULL placement.
    public init(_ expression: Expression, direction: SortDirection? = nil, nulls: NullOrder? = nil) {
        self.expression = expression; self.direction = direction; self.nulls = nulls
    }
}

/// An inline window's bounded PARTITION BY and ORDER BY expression lists.
public struct WindowSpec: Sendable {
    /// Optional base-window identifier, resolved by SQLite.
    public let base: Identifier?
    /// Partition expressions in source order.
    public let partitionBy: [Expression]
    /// Window ordering expressions in source order.
    public let orderBy: [WindowOrdering]
    /// Optional explicit frame.
    public let frame: WindowFrame?
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?
    let nodeCount: Int
    let depth: Int

    private init(error: SQLError) {
        self.base = nil; self.partitionBy = []; self.orderBy = []; self.frame = nil; self.diagnostic = error
        self.nodeCount = 1; self.depth = 1
    }

    private init(base: Identifier?, partitionBy: [Expression], orderBy: [WindowOrdering], frame: WindowFrame?, nodes: Int, depth: Int) {
        self.base = base; self.partitionBy = partitionBy; self.orderBy = orderBy; self.frame = frame; self.diagnostic = nil
        self.nodeCount = nodes; self.depth = depth
    }

    /// Creates an inline window without retaining invalid or over-budget lists.
    public init(base: Identifier? = nil, partitionBy: [Expression] = [], orderBy: [WindowOrdering] = [], frame: WindowFrame? = nil) {
        guard partitionBy.count <= SyntaxLimits.maximumClauseItems, orderBy.count <= SyntaxLimits.maximumClauseItems else {
            self.init(error: .limitExceeded(.clauseItems)); return
        }
        var nodes = 1
        var depth = 1
        for expression in partitionBy {
            if case .invalid(let error) = expression.syntax { self.init(error: error); return }
            guard expression.depth < SyntaxLimits.maximumDepth else { self.init(error: .limitExceeded(.depth)); return }
            guard expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += expression.nodeCount; depth = max(depth, expression.depth + 1)
        }
        for term in orderBy {
            if case .invalid(let error) = term.expression.syntax { self.init(error: error); return }
            guard term.expression.depth < SyntaxLimits.maximumDepth else { self.init(error: .limitExceeded(.depth)); return }
            guard nodes < SyntaxLimits.maximumNodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += 1
            guard term.expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += term.expression.nodeCount; depth = max(depth, term.expression.depth + 1)
        }
        if let frame {
            if let error = frame.diagnostic { self.init(error: error); return }
            guard frame.depth < SyntaxLimits.maximumDepth else { self.init(error: .limitExceeded(.depth)); return }
            guard frame.nodeCount <= SyntaxLimits.maximumNodes - nodes else { self.init(error: .limitExceeded(.nodes)); return }
            nodes += frame.nodeCount; depth = max(depth, frame.depth + 1)
        }
        self.init(base: base, partitionBy: partitionBy, orderBy: orderBy, frame: frame, nodes: nodes, depth: depth)
    }
}

/// A named WINDOW clause definition and its bounded structured specification.
public struct NamedWindow: Sendable {
    /// The window name, emitted as a single quoted identifier.
    public let name: Identifier
    /// The parenthesized definition and optional base window.
    public let specification: WindowSpec

    /// Describes one WINDOW name AS (...) definition.
    public init(_ name: Identifier, _ specification: WindowSpec) {
        self.name = name; self.specification = specification
    }
}
