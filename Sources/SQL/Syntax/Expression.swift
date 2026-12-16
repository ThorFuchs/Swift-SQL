public enum UnaryOperator: String, Sendable {
    case plus = "+", minus = "-", not = "NOT", bitwiseNot = "~"
}

public enum BinaryOperator: String, Sendable {
    case add = "+", subtract = "-", multiply = "*", divide = "/", remainder = "%"
    case concatenate = "||"
    case equal = "=", notEqual = "<>", lessThan = "<", lessThanOrEqual = "<="
    case greaterThan = ">", greaterThanOrEqual = ">=", `is` = "IS", isNot = "IS NOT"
    case and = "AND", or = "OR"
}

/// F1's explicitly admitted function vocabulary. Extensions will have their own
/// checked signatures; arbitrary serializer callbacks are not an escape hatch.
public enum SQLFunction: Sendable, Equatable {
    case count, sum, total, average, minimum, maximum
    case length, lower, upper, absolute, coalesce, nullIf, typeOf, hex

    public var sqlName: String {
        switch self {
        case .count: "count"
        case .sum: "sum"
        case .total: "total"
        case .average: "avg"
        case .minimum: "min"
        case .maximum: "max"
        case .length: "length"
        case .lower: "lower"
        case .upper: "upper"
        case .absolute: "abs"
        case .coalesce: "coalesce"
        case .nullIf: "nullif"
        case .typeOf: "typeof"
        case .hex: "hex"
        }
    }

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .minimum, .maximum: count >= 1
        case .coalesce: count >= 2
        case .nullIf: count == 2
        default: count == 1
        }
    }

    var admitsDistinct: Bool {
        switch self {
        case .count, .sum, .total, .average, .minimum, .maximum: true
        default: false
        }
    }
}

/// A concrete, inspectable expression value. Factories bound recursive structure
/// before retaining it. No algebra, affinity, collation or NULL rewrite occurs.
public struct Expression: Sendable {
    public indirect enum Syntax: Sendable {
        case column(QualifiedName)
        case bind(SQLValue)
        case literal(SQLValue)
        case unary(UnaryOperator, Expression)
        case binary(Expression, BinaryOperator, Expression)
        case isNull(Expression, negated: Bool)
        case inList(Expression, [Expression], negated: Bool)
        case between(Expression, lower: Expression, upper: Expression, negated: Bool)
        case collate(Expression, Identifier)
        case function(SQLFunction, [Expression], distinct: Bool)
        case countAll
        case grouped(Expression)
        case invalid(SQLError)
    }

    public let syntax: Syntax
    public let depth: Int
    public let nodeCount: Int

    private init(_ syntax: Syntax, depth: Int = 1, nodes: Int = 1) {
        self.syntax = syntax
        self.depth = depth
        self.nodeCount = nodes
    }

    // The factory closure is called only after every child has passed the
    // construction ceilings. An invalid expression does not retain its inputs.
    private static func make(
        _ children: [Expression],
        _ syntax: () -> Syntax
    ) -> Self {
        var depth = 1
        var nodes = 1
        for child in children {
            if case .invalid(let error) = child.syntax { return Self(.invalid(error)) }
            guard child.depth < SyntaxLimits.maximumDepth else {
                return Self(.invalid(.limitExceeded(.depth)))
            }
            guard child.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                return Self(.invalid(.limitExceeded(.nodes)))
            }
            nodes += child.nodeCount
            depth = max(depth, child.depth + 1)
        }
        return Self(syntax(), depth: depth, nodes: nodes)
    }

    public static func column(_ name: QualifiedName) -> Self {
        guard !name.parts.isEmpty, name.parts.count <= 3 else {
            return Self(.invalid(.invalidQualification(.column, components: name.parts.count)))
        }
        return Self(.column(name))
    }
    public static func bind(_ value: SQLValue) -> Self { Self(.bind(value)) }
    public static func literal(_ value: SQLValue) -> Self { Self(.literal(value)) }
    public static func unary(_ op: UnaryOperator, _ value: Self) -> Self {
        make([value]) { .unary(op, value) }
    }
    public static func binary(_ lhs: Self, _ op: BinaryOperator, _ rhs: Self) -> Self {
        make([lhs, rhs]) { .binary(lhs, op, rhs) }
    }
    public static func isNull(_ value: Self, negated: Bool = false) -> Self {
        make([value]) { .isNull(value, negated: negated) }
    }
    public static func inList(_ value: Self, _ values: [Self], negated: Bool = false) -> Self {
        guard values.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        return make([value] + values) { .inList(value, values, negated: negated) }
    }
    public static func between(
        _ value: Self, lower: Self, upper: Self, negated: Bool = false
    ) -> Self {
        make([value, lower, upper]) { .between(value, lower: lower, upper: upper, negated: negated) }
    }
    public static func collate(_ value: Self, _ collation: Identifier) -> Self {
        make([value]) { .collate(value, collation) }
    }
    public static func call(_ function: SQLFunction, _ arguments: [Self], distinct: Bool = false) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        return make(arguments) { .function(function, arguments, distinct: distinct) }
    }
    public static func countAll() -> Self { Self(.countAll) }
    public static func grouped(_ value: Self) -> Self { make([value]) { .grouped(value) } }
}
