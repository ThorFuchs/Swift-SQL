/// An authoring value that produces one concrete SQL expression.
/// Its Swift type describes intent; SQLite still checks schema and affinity.
public protocol SQLExpressible: ProjectionContent, ExpressionContent {
    var sqlExpression: Expression { get }
}

extension SQLExpressible {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(.expression(sqlExpression, alias: nil), to: &output)
    }

    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        try appendClauseItem(sqlExpression, to: &output)
    }

    public func eq(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .equal, other.sqlExpression)
    }

    public func notEquals(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .notEqual, other.sqlExpression)
    }

    public func lessThan(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .lessThan, other.sqlExpression)
    }

    public func lessThanOrEqual(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .lessThanOrEqual, other.sqlExpression)
    }

    public func greaterThan(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .greaterThan, other.sqlExpression)
    }

    public func greaterThanOrEqual(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .greaterThanOrEqual, other.sqlExpression)
    }

    public func `is`(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .is, other.sqlExpression)
    }

    public func isNot(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .isNot, other.sqlExpression)
    }

    public func and(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .and, other.sqlExpression)
    }

    public func or(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .or, other.sqlExpression)
    }

    public func adding(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .add, other.sqlExpression)
    }

    public func subtracting(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .subtract, other.sqlExpression)
    }

    public func multiplied(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .multiply, other.sqlExpression)
    }

    public func divided(by other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .divide, other.sqlExpression)
    }

    public func remainder(dividingBy other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .remainder, other.sqlExpression)
    }

    public func concatenating(_ other: some SQLExpressible) -> Expression {
        .binary(sqlExpression, .concatenate, other.sqlExpression)
    }

    public func not() -> Expression { .unary(.not, sqlExpression) }
    public func negated() -> Expression { .unary(.minus, sqlExpression) }
    public func unaryPlus() -> Expression { .unary(.plus, sqlExpression) }
    public func bitwiseNot() -> Expression { .unary(.bitwiseNot, sqlExpression) }

    public func isNull() -> Expression { .isNull(sqlExpression) }
    public func isNotNull() -> Expression { .isNull(sqlExpression, negated: true) }

    /// Empty lists and NULL members retain the selected SQL dialect's semantics.
    public func `in`(_ values: [Expression]) -> Expression {
        .inList(sqlExpression, values)
    }

    public func notIn(_ values: [Expression]) -> Expression {
        .inList(sqlExpression, values, negated: true)
    }

    public func between(
        _ lower: some SQLExpressible, and upper: some SQLExpressible
    ) -> Expression {
        .between(sqlExpression, lower: lower.sqlExpression, upper: upper.sqlExpression)
    }

    public func notBetween(
        _ lower: some SQLExpressible, and upper: some SQLExpressible
    ) -> Expression {
        .between(sqlExpression, lower: lower.sqlExpression, upper: upper.sqlExpression, negated: true)
    }

    public func collated(_ collation: String) -> Expression {
        .collate(sqlExpression, Identifier(collation))
    }

    public func grouped() -> Expression { .grouped(sqlExpression) }

    public func `as`(_ alias: String) -> Selection {
        .expression(sqlExpression, alias: Identifier(alias))
    }

    public func asc(nulls: NullOrder? = nil) -> OrderingTerm {
        OrderingTerm(.expression(sqlExpression), direction: .ascending, nulls: nulls)
    }

    public func desc(nulls: NullOrder? = nil) -> OrderingTerm {
        OrderingTerm(.expression(sqlExpression), direction: .descending, nulls: nulls)
    }
}

extension Expression: SQLExpressible {
    public var sqlExpression: Expression { self }
}

/// A separate prepared-statement binding, never interpolated into SQL source.
public struct Bind: SQLExpressible {
    public let value: SQLValue
    public init(_ value: SQLValue) { self.value = value }
    public var sqlExpression: Expression { .bind(value) }
}

/// An explicit SQL literal. Use Bind for values supplied at execution time.
public struct Literal: SQLExpressible {
    public let value: SQLValue
    public init(_ value: SQLValue) { self.value = value }
    public var sqlExpression: Expression { .literal(value) }
}

/// SELECT * or SELECT table.*. This is projection content, not an expression.
public struct AllColumns: ProjectionContent {
    public let table: Identifier?

    public init() { self.table = nil }
    public init(of table: String) { self.table = Identifier(table) }

    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(.wildcard(table: table), to: &output)
    }
}

extension Select {
    public func `where`(_ condition: some SQLExpressible) -> Self {
        self.where(condition.sqlExpression)
    }

    public func having(_ condition: some SQLExpressible) -> Self {
        having(condition.sqlExpression)
    }

    public func limit(_ count: some SQLExpressible) -> Self {
        limit(count.sqlExpression)
    }

    public func limit(
        _ count: some SQLExpressible, offset: some SQLExpressible
    ) -> Self {
        // Select the canonical overload with its optional offset parameter.
        // A non-optional Expression also conforms to SQLExpressible and would
        // otherwise select this overload again before optional promotion.
        limit(count.sqlExpression, offset: Optional<Expression>.some(offset.sqlExpression))
    }
}
