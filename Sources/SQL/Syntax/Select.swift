public enum Selection: Sendable {
    case expression(Expression, alias: Identifier?)
    case wildcard(table: Identifier?)
}

public struct TableReference: Sendable {
    public let name: QualifiedName
    public let alias: Identifier?

    public init(_ name: QualifiedName, alias: Identifier? = nil) {
        self.name = name
        self.alias = alias
    }
}

public enum JoinKind: String, Sendable {
    case inner = "INNER JOIN", left = "LEFT JOIN", cross = "CROSS JOIN"
}

public enum JoinConstraint: Sendable {
    case on(Expression)
    case using([Identifier])
    case none
}

public struct Join: Sendable {
    public let kind: JoinKind
    public let table: TableReference
    public let constraint: JoinConstraint

    public init(_ kind: JoinKind, _ table: TableReference, constraint: JoinConstraint) {
        self.kind = kind
        self.table = table
        self.constraint = constraint
    }
}

public enum SortDirection: String, Sendable { case ascending = "ASC", descending = "DESC" }
public enum NullOrder: String, Sendable { case first = "FIRST", last = "LAST" }

public enum OrderTarget: Sendable {
    case expression(Expression)
    case ordinal(Int)
}

public struct OrderingTerm: Sendable {
    public let target: OrderTarget
    public let direction: SortDirection?
    public let nulls: NullOrder?

    public init(_ target: OrderTarget, direction: SortDirection? = nil, nulls: NullOrder? = nil) {
        self.target = target
        self.direction = direction
        self.nulls = nulls
    }
}

public struct RowLimit: Sendable {
    public let count: Expression
    public let offset: Expression?

    public init(_ count: Expression, offset: Expression? = nil) {
        self.count = count
        self.offset = offset
    }
}

/// A normalized SELECT. Clause modifiers return values; repeated singleton
/// clauses preserve the first diagnostic instead of overwriting or merging.
/// This syntax value grants no database execution or read-only authority.
public struct Select: Sendable {
    public private(set) var projection: [Selection]
    public private(set) var source: TableReference?
    public private(set) var joins: [Join] = []
    public private(set) var predicate: Expression?
    public private(set) var grouping: [Expression]?
    public private(set) var havingPredicate: Expression?
    public private(set) var ordering: [OrderingTerm]?
    public private(set) var rowLimit: RowLimit?
    public private(set) var isDistinct = false
    var constructionError: SQLError?
    // Same units as the emitter: statement, selections, tables, joins,
    // ordering terms and expression occurrences. Cached expression counts
    // avoid traversing retained subtrees when another clause is appended.
    private var retainedNodeCount = 1

    public var diagnostic: SQLError? { constructionError }

    public init(_ projection: [Selection]) {
        self.projection = []
        guard projection.count <= SyntaxLimits.maximumClauseItems else {
            self.constructionError = .limitExceeded(.clauseItems)
            return
        }
        for item in projection {
            guard admit(1) else { return }
            if case .expression(let expression, _) = item,
               !admit(expression) { return }
        }
        self.projection = projection
    }

    public func from(_ table: TableReference) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.source != nil { copy.record(.duplicateClause(.from)) }
        else if copy.admit(table) { copy.source = table }
        return copy
    }

    public func join(_ join: Join) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joins.count < SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems))
            return copy
        }
        if case .using(let columns) = join.constraint,
           columns.count > SyntaxLimits.maximumClauseItems {
            copy.record(.limitExceeded(.clauseItems))
            return copy
        }
        guard copy.admit(1), copy.admit(join.table) else { return copy }
        if case .on(let expression) = join.constraint,
           !copy.admit(expression) { return copy }
        copy.joins.append(join)
        return copy
    }

    public func `where`(_ condition: Expression) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.predicate != nil { copy.record(.duplicateClause(.where)) }
        else if copy.admit(condition) { copy.predicate = condition }
        return copy
    }

    public func groupBy(_ expressions: [Expression]) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.grouping == nil else {
            copy.record(.duplicateClause(.groupBy))
            return copy
        }
        guard expressions.count <= SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems))
            return copy
        }
        for expression in expressions {
            guard copy.admit(expression) else { return copy }
        }
        copy.grouping = expressions
        return copy
    }

    public func having(_ condition: Expression) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.havingPredicate != nil { copy.record(.duplicateClause(.having)) }
        else if copy.admit(condition) { copy.havingPredicate = condition }
        return copy
    }

    public func orderBy(_ terms: [OrderingTerm]) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.ordering == nil else {
            copy.record(.duplicateClause(.orderBy))
            return copy
        }
        guard terms.count <= SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems))
            return copy
        }
        for term in terms {
            guard copy.admit(1) else { return copy }
            if case .expression(let expression) = term.target,
               !copy.admit(expression) { return copy }
        }
        copy.ordering = terms
        return copy
    }

    public func limit(_ count: Expression, offset: Expression? = nil) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.rowLimit == nil else {
            copy.record(.duplicateClause(.limit))
            return copy
        }
        guard copy.admit(count) else { return copy }
        if let offset, !copy.admit(offset) { return copy }
        copy.rowLimit = RowLimit(count, offset: offset)
        return copy
    }

    public func distinct() -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.isDistinct { copy.record(.duplicateClause(.distinct)) }
        else { copy.isDistinct = true }
        return copy
    }

    private mutating func record(_ error: SQLError) {
        if constructionError == nil { constructionError = error }
    }

    private mutating func admit(_ count: Int) -> Bool {
        guard count <= SyntaxLimits.maximumNodes - retainedNodeCount else {
            record(.limitExceeded(.nodes))
            return false
        }
        retainedNodeCount += count
        return true
    }

    private mutating func admit(_ expression: Expression) -> Bool {
        if case .invalid(let error) = expression.syntax {
            record(error)
            return false
        }
        return admit(expression.nodeCount)
    }

    private mutating func admit(_ table: TableReference) -> Bool {
        guard !table.name.parts.isEmpty, table.name.parts.count <= 2 else {
            record(.invalidQualification(.table, components: table.name.parts.count))
            return false
        }
        return admit(1)
    }

    public func emit(
        profile: SQLiteProfile = .baseline,
        limits: SQLLimits = .default
    ) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
