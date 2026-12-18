/// An authoring value that produces one concrete SQL expression.
/// Its Swift type describes intent; SQLite still checks schema and affinity.
public protocol SQLExpressible: ProjectionContent, ExpressionContent {
    /// The normalized expression contributed by this authoring value.
    var sqlExpression: Expression { get }
}

extension SQLExpressible {
    /// Forms scalar IN with any admitted structured query.
    public func inSubquery(_ query: Query) -> Expression { .inSubquery(sqlExpression, query) }

    /// Forms scalar NOT IN with any admitted structured query.
    public func notInSubquery(_ query: Query) -> Expression { .inSubquery(sqlExpression, query, negated: true) }

    /// Forms scalar IN with a structured Select subquery.
    public func inSubquery(_ query: Select) -> Expression {
        .inSubquery(sqlExpression, query)
    }

    /// Forms scalar NOT IN with a structured Select subquery.
    public func notInSubquery(_ query: Select) -> Expression {
        .inSubquery(sqlExpression, query, negated: true)
    }
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(.expression(sqlExpression, alias: nil), to: &output)
    }

    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        try appendClauseItem(sqlExpression, to: &output)
    }

    /// Forms SQL = without evaluating Swift equality.
    public func eq(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .equal, other.sqlExpression)
    }

    /// Forms SQL <>. NULL is not converted into Swift optional comparison.
    public func notEquals(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .notEqual, other.sqlExpression)
    }

    /// Forms SQL < with this expression as the left operand.
    public func lessThan(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .lessThan, other.sqlExpression)
    }

    /// Forms SQL <= with this expression as the left operand.
    public func lessThanOrEqual(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .lessThanOrEqual, other.sqlExpression)
    }

    /// Forms SQL > with this expression as the left operand.
    public func greaterThan(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .greaterThan, other.sqlExpression)
    }

    /// Forms SQL >= with this expression as the left operand.
    public func greaterThanOrEqual(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .greaterThanOrEqual, other.sqlExpression)
    }

    /// Forms SQL IS, retaining native NULL semantics.
    public func `is`(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .is, other.sqlExpression)
    }

    /// Forms SQL IS NOT, retaining native NULL semantics.
    public func isNot(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .isNot, other.sqlExpression)
    }

    /// Forms SQL IS DISTINCT FROM; emission requires the F2A profile.
    public func isDistinctFrom(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .isDistinctFrom, other.sqlExpression)
    }

    /// Forms SQL IS NOT DISTINCT FROM; emission requires the F2A profile.
    public func isNotDistinctFrom(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .isNotDistinctFrom, other.sqlExpression)
    }

    /// Combines two SQL expressions with AND; it is not Swift short-circuit evaluation.
    public func and(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .and, other.sqlExpression)
    }

    /// Combines two SQL expressions with OR; it is not Swift short-circuit evaluation.
    public func or(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .or, other.sqlExpression)
    }

    /// Forms SQL + without performing Swift arithmetic.
    public func adding(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .add, other.sqlExpression)
    }

    /// Forms SQL - with this expression as the left operand.
    public func subtracting(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .subtract, other.sqlExpression)
    }

    /// Forms SQL multiplication without evaluating it.
    public func multiplied(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .multiply, other.sqlExpression)
    }

    /// Forms SQL division without evaluating it.
    public func divided(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .divide, other.sqlExpression)
    }

    /// Forms SQL remainder without evaluating it.
    public func remainder(dividingBy other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .remainder, other.sqlExpression)
    }

    /// Forms the SQL concatenation operator, retaining native conversion rules.
    public func concatenating(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .concatenate, other.sqlExpression)
    }

    /// Forms SQL bitwise AND; emission requires the F2A profile.
    public func bitwiseAnd(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .bitwiseAnd, other.sqlExpression)
    }
    /// Forms SQL bitwise OR; emission requires the F2A profile.
    public func bitwiseOr(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .bitwiseOr, other.sqlExpression)
    }
    /// Forms SQL left shift; SQLite defines operand conversion and shift behavior.
    public func shiftedLeft(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .shiftLeft, other.sqlExpression)
    }
    /// Forms SQL right shift; SQLite defines operand conversion and shift behavior.
    public func shiftedRight(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .shiftRight, other.sqlExpression)
    }

    /// Forms SQLite's JSON-text extraction operator; runtime JSON support is separate.
    public func jsonText(at path: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .jsonText, path.sqlExpression)
    }

    /// Forms SQLite's SQL-value JSON extraction operator; runtime JSON support is separate.
    public func jsonValue(at path: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .jsonValue, path.sqlExpression)
    }

    /// Forms SQLite REGEXP syntax; a runtime-provided function defines matching.
    public func regexp(_ pattern: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .regexp, pattern.sqlExpression)
    }

    /// Forms SQLite NOT REGEXP syntax; a runtime-provided function defines matching.
    public func notRegexp(_ pattern: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .notRegexp, pattern.sqlExpression)
    }

    /// Forms SQLite MATCH syntax; the native provider defines query semantics.
    public func matches(_ query: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .match, query.sqlExpression)
    }

    /// Forms SQLite NOT MATCH syntax; native providers may reject the context.
    public func notMatches(_ query: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .notMatch, query.sqlExpression)
    }

    /// Forms unary SQL NOT.
    public func not() -> Expression { .unary(.not, sqlExpression) }
    /// Forms unary SQL minus.
    public func negated() -> Expression { .unary(.minus, sqlExpression) }
    /// Forms unary SQL plus; native affinity effects are preserved.
    public func unaryPlus() -> Expression { .unary(.plus, sqlExpression) }
    /// Forms unary SQL bitwise complement.
    public func bitwiseNot() -> Expression { .unary(.bitwiseNot, sqlExpression) }

    /// Forms SQL IS NULL.
    public func isNull() -> Expression { .isNull(sqlExpression) }
    /// Forms SQL IS NOT NULL.
    public func isNotNull() -> Expression { .isNull(sqlExpression, negated: true) }

    /// Empty lists and NULL members retain the selected SQL dialect's semantics.
    public func `in`(_ values: [Expression]) -> Expression {
        .inList(sqlExpression, values)
    }

    /// Forms SQL NOT IN; empty lists and NULL members retain native semantics.
    public func notIn(_ values: [Expression]) -> Expression {
        .inList(sqlExpression, values, negated: true)
    }

    /// Forms BETWEEN with explicit lower and upper expressions.
    public func between(
        _ lower: some SQLExpressible, and upper: some SQLExpressible
    ) -> Expression {
        .between(sqlExpression, lower: lower.sqlExpression, upper: upper.sqlExpression)
    }

    /// Forms NOT BETWEEN with explicit lower and upper expressions.
    public func notBetween(
        _ lower: some SQLExpressible, and upper: some SQLExpressible
    ) -> Expression {
        .between(sqlExpression, lower: lower.sqlExpression, upper: upper.sqlExpression, negated: true)
    }

    /// Forms SQL LIKE with an explicit pattern; F2A profile admission is required.
    public func like(_ pattern: some SQLExpressible) -> Expression {
        .like(sqlExpression, pattern: pattern.sqlExpression)
    }

    /// Forms SQL LIKE with an explicit pattern and ESCAPE expression.
    public func like(_ pattern: some SQLExpressible, escape: some SQLExpressible) -> Expression {
        .like(sqlExpression, pattern: pattern.sqlExpression, escape: escape.sqlExpression)
    }

    /// Forms SQL NOT LIKE with an explicit pattern; F2A profile admission is required.
    public func notLike(_ pattern: some SQLExpressible) -> Expression {
        .like(sqlExpression, pattern: pattern.sqlExpression, negated: true)
    }

    /// Forms SQL NOT LIKE with an explicit pattern and ESCAPE expression.
    public func notLike(_ pattern: some SQLExpressible, escape: some SQLExpressible) -> Expression {
        .like(sqlExpression, pattern: pattern.sqlExpression, escape: escape.sqlExpression, negated: true)
    }

    /// Forms SQL GLOB with an explicit pattern; F2A profile admission is required.
    public func glob(_ pattern: some SQLExpressible) -> Expression {
        .glob(sqlExpression, pattern: pattern.sqlExpression)
    }

    /// Forms SQL NOT GLOB with an explicit pattern; F2A profile admission is required.
    public func notGlob(_ pattern: some SQLExpressible) -> Expression {
        .glob(sqlExpression, pattern: pattern.sqlExpression, negated: true)
    }

    /// Forms an explicit SQL CAST; SQLite performs the conversion.
    public func cast(as type: SQLCastType) -> Expression {
        .cast(sqlExpression, as: type)
    }

    /// Applies a named SQL collation. Its existence and behavior are native questions.
    public func collated(_ collation: String) -> Expression {
        .collate(sqlExpression, Identifier(collation))
    }

    /// Wraps this expression in an additional explicit pair of parentheses.
    public func grouped() -> Expression { .grouped(sqlExpression) }

    /// Forms an aliased projection item, not an expression alias usable in every role.
    public func `as`(_ alias: String) -> Selection {
        .expression(sqlExpression, alias: Identifier(alias))
    }

    /// Forms an ascending ordering term with optional NULL placement.
    public func asc(nulls: NullOrder? = nil) -> OrderingTerm {
        OrderingTerm(.expression(sqlExpression), direction: .ascending, nulls: nulls)
    }

    /// Forms a descending ordering term with optional NULL placement.
    public func desc(nulls: NullOrder? = nil) -> OrderingTerm {
        OrderingTerm(.expression(sqlExpression), direction: .descending, nulls: nulls)
    }
}

extension Expression: SQLExpressible {
    /// This already-normalized expression.
    public var sqlExpression: Expression { self }
}

extension AggregateCall: SQLExpressible {
    /// The aggregate's structured expression for a projection or other expression role.
    public var sqlExpression: Expression { expression }

    /// Adds an explicit FILTER (WHERE ...) predicate to this aggregate.
    public func filter(_ predicate: some SQLExpressible) -> Expression {
        .aggregateFilter(self, predicate: predicate.sqlExpression)
    }

    /// Adds an inline OVER specification to this aggregate.
    public func over(_ spec: WindowSpec) -> Expression { .aggregateWindow(self, over: spec) }

    /// Adds FILTER and an inline OVER specification to this aggregate.
    public func over(_ spec: WindowSpec, filter predicate: some SQLExpressible) -> Expression {
        .aggregateWindow(self, predicate: predicate.sqlExpression, over: spec)
    }

    /// Adds a named window reference to this aggregate.
    public func over(_ name: Identifier) -> Expression { .aggregateWindow(self, over: name) }

    /// Adds FILTER and a named window reference to this aggregate.
    public func over(_ name: Identifier, filter predicate: some SQLExpressible) -> Expression {
        .aggregateWindow(self, predicate: predicate.sqlExpression, over: name)
    }
}

extension CaseArm {
    /// Creates a CASE arm from authoring values without evaluating SQL.
    public init(_ condition: some SQLExpressible, then result: some SQLExpressible) {
        self.init(condition.sqlExpression, then: result.sqlExpression)
    }
}

/// A separate prepared-statement binding, never interpolated into SQL source.
public struct Bind: SQLExpressible {
    /// The value to transport separately from SQL text.
    public let value: SQLValue
    /// Creates an explicit binding.
    public init(_ value: SQLValue) { self.value = value }
    /// The corresponding parameter occurrence expression.
    public var sqlExpression: Expression { .bind(value) }
}

/// An explicit SQL literal. Use Bind for values supplied at execution time.
public struct Literal: SQLExpressible {
    /// The value to represent as SQL literal syntax.
    public let value: SQLValue
    /// Creates an explicit literal.
    public init(_ value: SQLValue) { self.value = value }
    /// The corresponding literal expression.
    public var sqlExpression: Expression { .literal(value) }
}

/// SELECT * or SELECT table.*. This is projection content, not an expression.
public struct AllColumns: ProjectionContent {
    /// The optional single-component wildcard qualifier.
    public let table: Identifier?

    /// Creates a wildcard projection, optionally qualified by the named source.
    public init() { self.table = nil }
    /// Creates a wildcard projection, optionally qualified by the named source.
    public init(of table: String) { self.table = Identifier(table) }

    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(.wildcard(table: table), to: &output)
    }
}

extension Select {
    /// Adds one WHERE expression; compose multiple conditions explicitly.
    public func `where`(_ condition: some SQLExpressible) -> Self {
        self.where(condition.sqlExpression)
    }

    /// Adds one HAVING expression. Aggregate legality is checked natively.
    public func having(_ condition: some SQLExpressible) -> Self {
        having(condition.sqlExpression)
    }

    /// Adds LIMIT and optionally OFFSET; repeated LIMIT diagnoses.
    public func limit(_ count: some SQLExpressible) -> Self {
        limit(count.sqlExpression)
    }

    /// Adds LIMIT and optionally OFFSET; repeated LIMIT diagnoses.
    public func limit(
        _ count: some SQLExpressible, offset: some SQLExpressible
    ) -> Self {
        // Select the canonical overload with its optional offset parameter.
        // A non-optional Expression also conforms to SQLExpressible and would
        // otherwise select this overload again before optional promotion.
        limit(count.sqlExpression, offset: Optional<Expression>.some(offset.sqlExpression))
    }
}
