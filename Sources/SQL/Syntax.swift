/// Exact UTF-8 spelling of a name or text value. Equality is byte equality.
public struct SQLText: Sendable, Hashable {
    public let bytes: [UInt8]
    public init(_ value: String) { bytes = Array(value.utf8) }
    public var string: String { String(decoding: bytes, as: UTF8.self) }
}

/// One identifier component. Validation is performed during emission.
public struct Identifier: Sendable, Hashable {
    public let text: SQLText
    public init(_ name: String) { text = SQLText(name) }
}

/// F1 portable bind/literal domain. REAL identity uses IEEE 754 bit patterns.
public enum SQLValue: Sendable, Hashable {
    case null, integer(Int64), realBits(UInt64), text(SQLText), blob([UInt8])
    public static func real(_ value: Double) -> Self { .realBits(value.bitPattern) }
    public static func text(_ value: String) -> Self { .text(SQLText(value)) }
}

public enum BinaryOperator: String, Sendable, Hashable {
    case equal = "=", notEqual = "<>", less = "<", lessEqual = "<=", greater = ">", greaterEqual = ">="
    case `is` = "IS", isNot = "IS NOT", and = "AND", or = "OR"
    case add = "+", subtract = "-", multiply = "*", divide = "/", remainder = "%", concat = "||"
}

public enum UnaryOperator: String, Sendable, Hashable {
    case not = "NOT", negative = "-", positive = "+", isNull = "IS NULL", isNotNull = "IS NOT NULL"
}

/// Fixed built-in function vocabulary for the first SQLite syntax slice.
public enum Function: String, Sendable, Hashable {
    case count = "COUNT", sum = "SUM", avg = "AVG", total = "TOTAL", min = "MIN", max = "MAX"
    case length = "LENGTH", coalesce = "COALESCE", abs = "ABS", typeof = "TYPEOF"
    var arity: ClosedRange<Int> {
        switch self { case .coalesce: 2...Int.max; default: 1...1 }
    }
}

/// Concrete, inspectable expression tree, not an executable expression.
public indirect enum Expr: Sendable, Hashable {
    case column([Identifier])
    case bind(SQLValue), literal(SQLValue)
    case binary(BinaryOperator, Expr, Expr), unary(UnaryOperator, Expr)
    case between(Expr, low: Expr, high: Expr, negated: Bool)
    case inList(Expr, [Expr], negated: Bool)
    case call(Function, [Expr]), countAll
}

public enum SelectionItem: Sendable, Hashable {
    case expression(Expr, alias: Identifier?)
    case star(qualifier: Identifier?)
}
public enum Direction: String, Sendable, Hashable { case asc = "ASC", desc = "DESC" }
public enum NullOrder: String, Sendable, Hashable { case first = "NULLS FIRST", last = "NULLS LAST" }
public struct OrderingTerm: Sendable, Hashable {
    public enum Key: Sendable, Hashable { case expression(Expr), ordinal(Int) }
    public let key: Key
    public let direction: Direction
    public let nullOrder: NullOrder?
    public init(_ key: Key, direction: Direction = .asc, nullOrder: NullOrder? = nil) {
        self.key = key; self.direction = direction; self.nullOrder = nullOrder
    }
    public func nullsFirst() -> Self { .init(key, direction: direction, nullOrder: .first) }
    public func nullsLast() -> Self { .init(key, direction: direction, nullOrder: .last) }
}

public struct Table: Sendable, Hashable {
    public let name: Identifier
    public let schema: Identifier?
    public let alias: Identifier?
    public init(_ name: String, schema: String? = nil, alias: String? = nil) {
        self.name = Identifier(name); self.schema = schema.map(Identifier.init); self.alias = alias.map(Identifier.init)
    }
    private init(name: Identifier, schema: Identifier?, alias: Identifier?) {
        self.name = name; self.schema = schema; self.alias = alias
    }
    public func aliased(as alias: String) -> Self { .init(name: name, schema: schema, alias: Identifier(alias)) }
    public func column(_ name: String) -> Expr {
        .column(qualifier + [Identifier(name)])
    }
    var qualifier: [Identifier] {
        if let alias { return [alias] }; if let schema { return [schema, name] }; return [name]
    }
    public var star: SelectionItem { .star(qualifier: alias ?? name) }
}
public enum JoinKind: String, Sendable, Hashable { case inner = "INNER JOIN", left = "LEFT JOIN", cross = "CROSS JOIN" }
public enum JoinConstraint: Sendable, Hashable { case on(Expr), using([Identifier]), none }
public struct Join: Sendable, Hashable {
    public let table: Table
    public let kind: JoinKind
    public let constraint: JoinConstraint
    public init(_ table: Table, kind: JoinKind, constraint: JoinConstraint) {
        self.table = table; self.kind = kind; self.constraint = constraint
    }
}
public enum Clause: String, Sendable, Hashable {
    case distinct, from, `where`, groupBy, having, orderBy, limit, offset
}
