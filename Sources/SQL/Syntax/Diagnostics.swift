public enum SQLLimitKind: String, Sendable {
    case sqlBytes, nodes, depth, bindings, bindingBytes, clauseItems
}

public enum SQLClause: String, Sendable {
    case projection, from, `where`, groupBy, having, orderBy, limit, distinct
}

public enum SQLNameRole: String, Sendable { case column, table }

/// Diagnostics deliberately contain no identifiers, literal values or bind data.
public enum SQLError: Error, Sendable, Equatable, CustomStringConvertible {
    case limitExceeded(SQLLimitKind)
    case invalidLimits
    case nulInIdentifier
    case nulInTextLiteral
    case invalidQualification(SQLNameRole, components: Int)
    case emptyClause(SQLClause)
    case duplicateClause(SQLClause)
    case joinWithoutFrom
    case invalidJoinConstraint
    case invalidOrderOrdinal
    case nonFiniteReal
    case invalidFunctionArity(SQLFunction)
    case invalidDistinctFunction(SQLFunction)
    case unsupportedFeature(SQLiteFeature)

    public var description: String {
        switch self {
        case .limitExceeded(let kind): "SQL limit exceeded: \(kind.rawValue)"
        case .invalidLimits: "SQL limits must be nonnegative and depth must be positive"
        case .nulInIdentifier: "NUL is not permitted in an SQL identifier"
        case .nulInTextLiteral: "Use a binding to transport text containing NUL"
        case .invalidQualification(let role, let count):
            "Invalid \(role.rawValue) qualification: \(count) components"
        case .emptyClause(let clause): "Empty SQL clause: \(clause.rawValue)"
        case .duplicateClause(let clause): "Duplicate SQL clause: \(clause.rawValue)"
        case .joinWithoutFrom: "A JOIN requires a FROM source"
        case .invalidJoinConstraint: "JOIN constraint does not match the admitted grammar"
        case .invalidOrderOrdinal: "An ORDER BY ordinal must name an output column"
        case .nonFiniteReal: "Non-finite SQL real values require a qualified adapter policy"
        case .invalidFunctionArity(let function): "Invalid argument count for \(function.sqlName)"
        case .invalidDistinctFunction(let function): "DISTINCT is not admitted for \(function.sqlName) in this form"
        case .unsupportedFeature(let feature): "SQLite profile does not admit \(feature.rawValue)"
        }
    }
}

/// Construction ceilings protect retained recursive syntax and its teardown.
/// Emission limits may be lower. Host code executed by a builder is not sandboxed.
public enum SyntaxLimits {
    public static let maximumDepth = 128
    public static let maximumNodes = 100_000
    public static let maximumClauseItems = 4_096
}

public struct SQLLimits: Sendable {
    public var sqlBytes: Int
    public var nodes: Int
    public var depth: Int
    public var bindings: Int
    public var bindingBytes: Int
    public var clauseItems: Int

    public init(
        sqlBytes: Int = 1_048_576,
        nodes: Int = 100_000,
        depth: Int = 128,
        bindings: Int = 999,
        bindingBytes: Int = 16_777_216,
        clauseItems: Int = 4_096
    ) {
        self.sqlBytes = sqlBytes
        self.nodes = nodes
        self.depth = depth
        self.bindings = bindings
        self.bindingBytes = bindingBytes
        self.clauseItems = clauseItems
    }

    public static let `default` = Self()
}
