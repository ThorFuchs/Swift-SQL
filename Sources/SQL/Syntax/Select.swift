/// A projected expression with an optional alias, or a wildcard.
public enum Selection: Sendable {
    /// A result expression with an optional output alias.
    case expression(Expression, alias: Identifier?)
    /// All result columns, optionally qualified by one table or alias identifier.
    case wildcard(table: Identifier?)
}

/// An explicit SQLite index requirement for a named table source.
public enum TableIndex: Sendable {
    /// Require the named index. SQLite reports an error if it cannot use it.
    case indexedBy(Identifier)
    /// Disallow ordinary indexes for this source; SQLite may still use the rowid.
    case notIndexed
}

/// A named SQL source with an optional explicitly quoted alias and index requirement.
public struct TableReference: Sendable {
    /// The explicit one- or two-component table name.
    public let name: QualifiedName
    /// The optional explicit source alias.
    public let alias: Identifier?
    /// The optional explicit index requirement.
    public let index: TableIndex?

    /// Creates a table reference. Qualification is checked when admitted to a statement.
    public init(_ name: QualifiedName, alias: Identifier? = nil, index: TableIndex? = nil) {
        self.name = name
        self.alias = alias
        self.index = index
    }
}

/// An explicitly aliased derived query source.
public indirect enum DerivedSource: Sendable {
    /// A structured SELECT and its required source alias.
    case subquery(Select, alias: Identifier)
    /// Structured VALUES rows and their required source alias.
    case values(ValuesQuery, alias: Identifier)
    /// An admitted structured query and its required source alias.
    case query(Query, alias: Identifier)
    /// A JSON table-valued function and its explicit alias.
    case jsonTable(JSONTableFunction, [Expression], alias: Identifier)
    /// An FTS5 table queried with one structured search expression.
    case fts5Table(QualifiedName, Expression, alias: Identifier)
    /// A SQLite-Vector scan and its explicit alias.
    case vectorScan(SQLiteVectorScan, alias: Identifier)
}

/// Join keywords; extended forms require the F2B profile.
public enum JoinKind: String, Sendable {
    /// INNER JOIN; requires an ON or USING constraint.
    case inner = "INNER JOIN"
    /// LEFT JOIN; requires an ON or USING constraint.
    case left = "LEFT JOIN"
    /// CROSS JOIN; no constraint is admitted.
    case cross = "CROSS JOIN"
    /// LEFT OUTER JOIN; requires ON or USING in this profile.
    case leftOuter = "LEFT OUTER JOIN"
    /// RIGHT JOIN; requires ON or USING in this profile.
    case right = "RIGHT JOIN"
    /// RIGHT OUTER JOIN; requires ON or USING in this profile.
    case rightOuter = "RIGHT OUTER JOIN"
    /// FULL JOIN; requires ON or USING in this profile.
    case full = "FULL JOIN"
    /// FULL OUTER JOIN; requires ON or USING in this profile.
    case fullOuter = "FULL OUTER JOIN"
    /// NATURAL JOIN; an explicit ON or USING is not admitted.
    case natural = "NATURAL JOIN"
    /// NATURAL LEFT JOIN; an explicit ON or USING is not admitted.
    case naturalLeft = "NATURAL LEFT JOIN"
    /// NATURAL RIGHT JOIN; an explicit ON or USING is not admitted.
    case naturalRight = "NATURAL RIGHT JOIN"
    /// NATURAL FULL JOIN; an explicit ON or USING is not admitted.
    case naturalFull = "NATURAL FULL JOIN"
    /// A comma between two sources; no constraint is admitted.
    ///
    /// SQLite gives the comma the same precedence as a join keyword and reads both
    /// from left to right. It can swap the two sources when it plans the query;
    /// ``cross`` keeps their order.
    case comma = ","
}

/// The constraint associated with a join. Emission checks its compatibility with the kind.
public enum JoinConstraint: Sendable {
    /// An explicit ON expression.
    case on(Expression)
    /// An ordered, nonempty list of unqualified column names.
    case using([Identifier])
    /// No constraint; admitted for CROSS JOIN and the F2B NATURAL JOIN and comma forms.
    case none
}

/// A join contribution connecting a named source to the preceding FROM tree.
public struct Join: Sendable {
    /// The join keyword.
    public let kind: JoinKind
    /// The source contributed by the join.
    public let table: TableReference
    /// The explicit join constraint.
    public let constraint: JoinConstraint

    /// Creates a join whose grammar is checked during emission.
    public init(_ kind: JoinKind, _ table: TableReference, constraint: JoinConstraint) {
        self.kind = kind
        self.table = table
        self.constraint = constraint
    }
}

/// A named or explicitly aliased derived JOIN contribution.
public indirect enum JoinContribution: Sendable {
    /// A JOIN to a named table.
    case table(Join)
    /// A JOIN to an aliased structured SELECT.
    case subquery(JoinKind, Select, alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to aliased structured VALUES rows.
    case values(JoinKind, ValuesQuery, alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to an aliased structured query.
    case query(JoinKind, Query, alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to a JSON table-valued function with its explicit alias.
    case jsonTable(JoinKind, JSONTableFunction, [Expression], alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to an FTS5 table queried with one search expression.
    case fts5Table(JoinKind, QualifiedName, Expression, alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to an aliased SQLite-Vector scan.
    case vectorScan(JoinKind, SQLiteVectorScan, alias: Identifier, constraint: JoinConstraint)
    /// A JOIN to joined sources in parentheses.
    case group(JoinKind, JoinGroup, constraint: JoinConstraint)
}

/// An explicit direction for an ORDER BY term.
public enum SortDirection: String, Sendable {
    /// Emit ASC.
    case ascending = "ASC"
    /// Emit DESC.
    case descending = "DESC"
}
/// An explicit placement for NULL values, subject to dialect admission.
public enum NullOrder: String, Sendable {
    /// Emit NULLS FIRST.
    case first = "FIRST"
    /// Emit NULLS LAST.
    case last = "LAST"
}

/// A SQL expression or an explicitly positional output-column reference.
public enum OrderTarget: Sendable {
    /// Order by the supplied SQL expression; native integer-literal interpretation applies.
    case expression(Expression)
    /// Order by a positive one-based result column position.
    case ordinal(Int)
}

/// An ORDER BY term with independently optional direction and NULL placement.
public struct OrderingTerm: Sendable {
    /// The expression or ordinal to order by.
    public let target: OrderTarget
    /// An explicit direction, or nil to omit it.
    public let direction: SortDirection?
    /// Explicit NULL placement, or nil to omit it.
    public let nulls: NullOrder?

    /// Creates an ordering term with independently optional direction and NULL placement.
    public init(_ target: OrderTarget, direction: SortDirection? = nil, nulls: NullOrder? = nil) {
        self.target = target
        self.direction = direction
        self.nulls = nulls
    }
}

/// The LIMIT expression and optional OFFSET expression.
public struct RowLimit: Sendable {
    /// The native LIMIT expression.
    public let count: Expression
    /// An optional native OFFSET expression.
    public let offset: Expression?

    /// Creates limit syntax; native engine rules determine expression validity.
    public init(_ count: Expression, offset: Expression? = nil) {
        self.count = count
        self.offset = offset
    }
}

/// A normalized SELECT. Clause modifiers return values; repeated singleton
/// clauses preserve the first diagnostic instead of overwriting or merging.
/// This syntax value grants no database execution or read-only authority.
public struct Select: Sendable {
    /// The normalized projection items in source order.
    public private(set) var projection: [Selection]
    /// The optional FROM table.
    public private(set) var source: TableReference?
    /// The optional structured FROM query, exclusive with a named source.
    public private(set) var derivedSource: DerivedSource?
    /// All named and derived JOIN contributions in their original order.
    public private(set) var joinContributions: [JoinContribution] = []
    /// Named-table JOIN contributions in their original relative order.
    public var joins: [Join] {
        joinContributions.compactMap { contribution in
            if case .table(let join) = contribution { return join }
            return nil
        }
    }
    /// The optional WHERE expression.
    public private(set) var predicate: Expression?
    /// The optional ordered GROUP BY expression list.
    public private(set) var grouping: [Expression]?
    /// The optional HAVING expression.
    public private(set) var havingPredicate: Expression?
    /// Optional ordered named WINDOW definitions.
    public private(set) var namedWindows: [NamedWindow]?
    /// The optional ordered list of ORDER BY terms.
    public private(set) var ordering: [OrderingTerm]?
    /// The optional LIMIT and OFFSET syntax.
    public private(set) var rowLimit: RowLimit?
    /// Whether SELECT DISTINCT was requested.
    public private(set) var isDistinct = false
    var constructionError: SQLError?
    // Same units as the emitter: statement, selections, tables, joins,
    // ordering terms and expression occurrences. Cached expression counts
    // avoid traversing retained subtrees when another clause is appended.
    private var retainedNodeCount = 1
    // Maximum expression or embedded-query depth anywhere in this query.
    private var retainedExpressionDepth = 0

    // A query contributes one depth level when embedded inside an expression.
    var embeddedDepth: Int { 1 + retainedExpressionDepth }
    var nodeCount: Int { retainedNodeCount }

    /// The first recorded construction failure, if any.
    public var diagnostic: SQLError? { constructionError }

    /// Constructs a concrete normalized projection from explicit result columns.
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

    /// Adds the FROM source; a repeated FROM diagnoses.
    public func from(_ table: TableReference) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.source != nil || copy.derivedSource != nil { copy.record(.duplicateClause(.from)) }
        else if copy.admit(table) { copy.source = table }
        return copy
    }

    /// Adds an explicitly aliased structured FROM subquery.
    public func from(_ query: Select, as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else {
            copy.record(.duplicateClause(.from))
            return copy
        }
        if let error = query.diagnostic { copy.record(error); return copy }
        guard query.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(query.nodeCount) else { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, query.embeddedDepth)
        copy.derivedSource = .subquery(query, alias: alias)
        return copy
    }

    /// Adds explicitly aliased structured VALUES rows as a FROM source.
    public func from(_ values: ValuesQuery, as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else {
            copy.record(.duplicateClause(.from)); return copy
        }
        if let error = values.diagnostic { copy.record(error); return copy }
        guard values.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(values.nodeCount) else { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, values.embeddedDepth)
        copy.derivedSource = .values(values, alias: alias)
        return copy
    }

    /// Adds any admitted structured query as an explicitly aliased FROM source.
    public func from(_ query: Query, as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else {
            copy.record(.duplicateClause(.from)); return copy
        }
        if let error = query.diagnostic { copy.record(error); return copy }
        guard query.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(query.nodeCount) else { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, query.embeddedDepth)
        copy.derivedSource = .query(query, alias: alias)
        return copy
    }

    /// Adds an explicitly aliased JSON table-valued function source.
    public func from(_ function: JSONTableFunction, arguments: [Expression], as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else { copy.record(.duplicateClause(.from)); return copy }
        guard copy.admit(1), copy.admitSourceArguments(arguments) else { return copy }
        copy.derivedSource = .jsonTable(function, arguments, alias: alias)
        return copy
    }

    /// Adds an aliased FTS5 table-valued source with one structured query expression.
    public func fromFTS5(_ table: QualifiedName, query: Expression, as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else { copy.record(.duplicateClause(.from)); return copy }
        guard !table.parts.isEmpty, table.parts.count <= 2 else { copy.record(.invalidQualification(.table, components: table.parts.count)); return copy }
        guard copy.admit(1), copy.admitSourceArguments([query]) else { return copy }
        copy.derivedSource = .fts5Table(table, query, alias: alias)
        return copy
    }

    /// Adds an aliased SQLite-Vector scan source.
    public func from(_ scan: SQLiteVectorScan, as alias: Identifier) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.source == nil && copy.derivedSource == nil else { copy.record(.duplicateClause(.from)); return copy }
        guard copy.admit(1), copy.admitSourceArguments(scan.arguments) else { return copy }
        copy.derivedSource = .vectorScan(scan, alias: alias)
        return copy
    }

    /// Appends a JOIN contribution, preserving join order.
    public func join(_ join: Join) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else {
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
        copy.joinContributions.append(.table(join))
        return copy
    }

    /// Appends a JOIN to an explicitly aliased structured SELECT.
    public func join(
        _ kind: JoinKind, _ query: Select, as alias: Identifier, constraint: JoinConstraint
    ) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if let error = query.diagnostic { copy.record(error); return copy }
        guard query.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(1), copy.admit(query.nodeCount) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, query.embeddedDepth)
        copy.joinContributions.append(.subquery(kind, query, alias: alias, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to explicitly aliased structured VALUES rows.
    public func join(
        _ kind: JoinKind, _ values: ValuesQuery, as alias: Identifier, constraint: JoinConstraint
    ) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if let error = values.diagnostic { copy.record(error); return copy }
        guard values.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(1), copy.admit(values.nodeCount) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, values.embeddedDepth)
        copy.joinContributions.append(.values(kind, values, alias: alias, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to any admitted explicitly aliased structured query.
    public func join(
        _ kind: JoinKind, _ query: Query, as alias: Identifier, constraint: JoinConstraint
    ) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if let error = query.diagnostic { copy.record(error); return copy }
        guard query.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(1), copy.admit(query.nodeCount) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, query.embeddedDepth)
        copy.joinContributions.append(.query(kind, query, alias: alias, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to joined sources in parentheses.
    public func join(_ kind: JoinKind, _ group: JoinGroup, constraint: JoinConstraint) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems {
            copy.record(.limitExceeded(.clauseItems)); return copy
        }
        if let error = group.diagnostic { copy.record(error); return copy }
        guard group.sources.embeddedDepth <= SyntaxLimits.maximumDepth else {
            copy.record(.limitExceeded(.depth)); return copy
        }
        guard copy.admit(1), copy.admit(group.sources.nodeCount) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, group.sources.embeddedDepth)
        copy.joinContributions.append(.group(kind, group, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to an explicitly aliased JSON table-valued function.
    public func join(_ kind: JoinKind, _ function: JSONTableFunction, arguments: [Expression], as alias: Identifier, constraint: JoinConstraint) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else { copy.record(.limitExceeded(.clauseItems)); return copy }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems { copy.record(.limitExceeded(.clauseItems)); return copy }
        guard copy.admit(1), copy.admit(1), copy.admitSourceArguments(arguments) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.joinContributions.append(.jsonTable(kind, function, arguments, alias: alias, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to an aliased FTS5 table-valued query.
    public func joinFTS5(_ kind: JoinKind, _ table: QualifiedName, query: Expression, as alias: Identifier, constraint: JoinConstraint) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else { copy.record(.limitExceeded(.clauseItems)); return copy }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems { copy.record(.limitExceeded(.clauseItems)); return copy }
        guard !table.parts.isEmpty, table.parts.count <= 2 else { copy.record(.invalidQualification(.table, components: table.parts.count)); return copy }
        guard copy.admit(1), copy.admit(1), copy.admitSourceArguments([query]) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.joinContributions.append(.fts5Table(kind, table, query, alias: alias, constraint: constraint))
        return copy
    }

    /// Appends a JOIN to an aliased SQLite-Vector scan.
    public func join(_ kind: JoinKind, _ scan: SQLiteVectorScan, as alias: Identifier, constraint: JoinConstraint) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.joinContributions.count < SyntaxLimits.maximumClauseItems else { copy.record(.limitExceeded(.clauseItems)); return copy }
        if case .using(let columns) = constraint, columns.count > SyntaxLimits.maximumClauseItems { copy.record(.limitExceeded(.clauseItems)); return copy }
        guard copy.admit(1), copy.admit(1), copy.admitSourceArguments(scan.arguments) else { return copy }
        if case .on(let expression) = constraint, !copy.admit(expression) { return copy }
        copy.joinContributions.append(.vectorScan(kind, scan, alias: alias, constraint: constraint))
        return copy
    }

    /// Adds one WHERE expression; compose multiple conditions explicitly.
    public func `where`(_ condition: Expression) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.predicate != nil { copy.record(.duplicateClause(.where)) }
        else if copy.admit(condition) { copy.predicate = condition }
        return copy
    }

    /// Adds a GROUP BY list. Empty or repeated lists diagnose.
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

    /// Adds one HAVING expression. Aggregate legality is checked natively.
    public func having(_ condition: Expression) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        if copy.havingPredicate != nil { copy.record(.duplicateClause(.having)) }
        else if copy.admit(condition) { copy.havingPredicate = condition }
        return copy
    }

    /// Adds one WINDOW clause. Names and inheritance are resolved by SQLite.
    public func windows(_ definitions: [NamedWindow]) -> Self {
        guard constructionError == nil else { return self }
        var copy = self
        guard copy.namedWindows == nil else { copy.record(.duplicateClause(.window)); return copy }
        guard definitions.count <= SyntaxLimits.maximumClauseItems else { copy.record(.limitExceeded(.clauseItems)); return copy }
        for definition in definitions {
            let spec = definition.specification
            if let error = spec.diagnostic { copy.record(error); return copy }
            guard spec.depth <= SyntaxLimits.maximumDepth else { copy.record(.limitExceeded(.depth)); return copy }
            guard copy.admit(1), copy.admit(spec.nodeCount) else { return copy }
            copy.retainedExpressionDepth = max(copy.retainedExpressionDepth, spec.depth)
        }
        copy.namedWindows = definitions
        return copy
    }

    /// Adds an ORDER BY list. Empty or repeated lists diagnose.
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

    /// Adds LIMIT and optionally OFFSET; repeated LIMIT diagnoses.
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

    /// Adds SELECT DISTINCT; repetition diagnoses.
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
        guard admit(expression.nodeCount) else { return false }
        retainedExpressionDepth = max(retainedExpressionDepth, expression.depth)
        return true
    }

    private mutating func admit(_ table: TableReference) -> Bool {
        guard !table.name.parts.isEmpty, table.name.parts.count <= 2 else {
            record(.invalidQualification(.table, components: table.name.parts.count))
            return false
        }
        return admit(1)
    }

    private mutating func admitSourceArguments(_ arguments: [Expression]) -> Bool {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else { record(.limitExceeded(.clauseItems)); return false }
        for argument in arguments {
            if case .invalid(let error) = argument.syntax { record(error); return false }
            guard argument.depth < SyntaxLimits.maximumDepth else { record(.limitExceeded(.depth)); return false }
            guard admit(argument) else { return false }
            retainedExpressionDepth = max(retainedExpressionDepth, argument.depth + 1)
        }
        return true
    }

    /// Emits SQL and separate ordered bindings, or throws a typed diagnostic. The profile does not inspect a native engine.
    public func emit(
        profile: SQLiteProfile = .baseline,
        limits: SQLLimits = .default
    ) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }

    /// Emits this query for DuckDB, or throws when its meaning could change there.
    public func emit(profile: DuckDBProfile, limits: SQLLimits = .default) throws(SQLError) -> RenderedDuckDBSQL {
        try Query.select(self).emit(profile: profile, limits: limits)
    }
}
