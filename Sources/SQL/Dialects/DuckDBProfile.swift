/// The rules for writing queries that DuckDB runs with the same values as SQLite.
///
/// A query gets a DuckDB spelling where the two engines would silently differ, for
/// example in the place of NULL when sorting. Forms without such a spelling are
/// refused with ``SQLError/unsupportedInDuckDB(_:)``. Syntax admission only: it
/// neither checks an engine nor grants execution authority.
public struct DuckDBProfile: Sendable {
    /// Experimental rules for queries, compared with DuckDB 2.0.1.
    public static let duckDB2 = Self()

    private init() {}
}

/// DuckDB SQL and its ordered occurrence bindings. Values are never interpolated.
/// This distinct type keeps DuckDB SQL out of the SQLite adapter.
public struct RenderedDuckDBSQL: Sendable, Equatable {
    /// The emitted SQL source without a terminating semicolon.
    public let sql: String
    /// The exact value sequence for `?1`, `?2` and so on.
    public let bindings: [SQLValue]

    /// Tests exact UTF-8 SQL and ordered representation values.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sql.utf8.elementsEqual(rhs.sql.utf8) && lhs.bindings == rhs.bindings
    }
}

/// A form that the DuckDB rules refuse, because DuckDB lacks it or gives it another meaning.
public enum DuckDBRestriction: Sendable, Equatable {
    /// The whole feature is not admitted.
    case feature(SQLiteFeature)
    /// The operator is missing in DuckDB or gives other results there.
    case binaryOperator(BinaryOperator)
    /// The function, or this number of arguments, is not admitted.
    case function(SQLFunction)
    /// `/` divides integers as real numbers in DuckDB. Make one operand real, such as `1.0 * a / b`.
    case divisionWithoutReal
    /// NULL is in an empty list differently: SQLite returns false, DuckDB NULL.
    case emptyList
    /// Conditions and real numbers become other text: `true` instead of `1`, `1e+20` instead of `1.0e+20`.
    case textConversion
    /// DuckDB converts text, numbers and BLOBs that meet in one comparison or result. SQLite keeps them apart.
    case mixedTypes
    /// COLLATE names differ between the engines.
    case collation
    /// DuckDB runs INTERSECT before UNION and EXCEPT, SQLite from left to right.
    case intersectAfterOtherOperator

    var text: String {
        switch self {
        case .feature(let feature): feature.rawValue
        case .binaryOperator(let value): "the operator \(value.rawValue)"
        case .function(let function): "\(function.sqlName) with these arguments"
        case .divisionWithoutReal: "division without a visibly real operand"
        case .emptyList: "IN with an empty list"
        case .textConversion: "concatenation of a condition or a real number"
        case .mixedTypes: "text, numbers or BLOBs together in one comparison or result"
        case .collation: "COLLATE"
        case .intersectAfterOtherOperator: "INTERSECT after another set operator"
        }
    }

    /// Checks one level of an expression. Every case is listed, so new syntax needs a decision here.
    static func refusal(of expression: Expression) -> Self? {
        switch expression.syntax {
        case .column, .bind, .literal, .unary, .isNull, .countAll, .grouped, .invalid,
             .scalarSubquery, .exists, .inSubquery, .queryScalar, .queryExists, .queryMembership,
             .aggregateFilter, .windowFunction, .windowNtile, .windowValue, .aggregateWindow,
             .namedWindowFunction, .namedWindowNtile, .namedWindowValue, .namedAggregateWindow:
            nil
        case .binary(let lhs, let operation, let rhs):
            switch operation {
            case .add, .subtract, .multiply, .bitwiseAnd, .bitwiseOr, .and, .or: nil
            case .equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual,
                 .isDistinctFrom, .isNotDistinctFrom: mixesTypes([lhs, rhs]) ? .mixedTypes : nil
            case .divide: isReal(lhs) || isReal(rhs) ? nil : .divisionWithoutReal
            case .concatenate: [lhs, rhs].contains { isCondition($0) || isReal($0) } ? .textConversion : nil
            case .remainder, .shiftLeft, .shiftRight, .jsonText, .jsonValue, .regexp, .notRegexp, .match, .notMatch,
                 .is, .isNot: .binaryOperator(operation)
            }
        case .inList(let value, let values, _): values.isEmpty ? .emptyList : mixesTypes([value] + values) ? .mixedTypes : nil
        case .between(let value, let lower, let upper, _): mixesTypes([value, lower, upper]) ? .mixedTypes : nil
        case .caseExpression(let base, let arms, let otherwise):
            if let base, mixesTypes([base] + arms.map(\.condition)) { .mixedTypes }
            else if mixesTypes(arms.map(\.result) + (otherwise.map { [$0] } ?? [])) { .mixedTypes }
            else { nil }
        case .function(let function, let arguments, _):
            switch function {
            case .count, .sum, .average, .length, .absolute: nil
            case .coalesce, .nullIf, .ifNull: mixesTypes(arguments) ? .mixedTypes : nil
            case .minimum, .maximum: arguments.count == 1 ? nil : .function(function)
            default: .function(function)
            }
        case .keyword: .feature(.keywordExpressions)
        case .like: .feature(.likeExpression)
        case .glob: .feature(.globExpression)
        case .cast: .feature(.castExpression)
        case .rowComparison: .feature(.rowComparisons)
        case .rowMembership, .rowInSubquery, .queryRowMembership: .feature(.rowMembership)
        case .rowBetween: .feature(.rowBetween)
        case .collate: .collation
        case .registeredFunction: .feature(.registeredScalarFunctions)
        case .jsonFunction: .feature(.jsonFunctions)
        case .fts5Function: .feature(.fts5Functions)
        case .jsonAggregate: .feature(.jsonAggregates)
        case .mathFunction: .feature(.mathFunctions)
        case .percentileAggregate: .feature(.percentileAggregates)
        case .stringAggregate: .feature(.stringAggregates)
        case .orderedAggregate: .feature(.aggregateOrdering)
        }
    }

    private enum ValueType { case number, text, blob }

    /// Whether the syntax alone shows values of different types. Columns have no known type here.
    static func mixesTypes(_ expressions: [Expression]) -> Bool {
        var first: ValueType?
        for case let type? in expressions.lazy.map(valueType) {
            if let first, first != type { return true }
            first = type
        }
        return false
    }

    private static func valueType(_ expression: Expression) -> ValueType? {
        var current = expression
        while true {
            switch current.syntax {
            case .grouped(let child), .unary(.plus, let child): current = child
            case .bind(let value), .literal(let value):
                switch value {
                case .null: return nil
                case .integer, .real: return .number
                case .text: return .text
                case .blob: return .blob
                }
            case .countAll, .unary, .function(.count, _, _), .function(.sum, _, _), .function(.average, _, _),
                 .function(.length, _, _), .function(.absolute, _, _): return .number
            case .binary(_, .concatenate, _): return .text
            case .binary: return .number
            default: return nil
            }
        }
    }

    /// Whether the syntax alone shows a real number. Columns have no known type here.
    private static func isReal(_ expression: Expression) -> Bool {
        var remaining = [expression]
        while let next = remaining.popLast() {
            switch next.syntax {
            case .literal(.real), .bind(.real), .function(.average, _, _): return true
            case .grouped(let child), .unary(.minus, let child), .unary(.plus, let child): remaining.append(child)
            case .binary(let lhs, .add, let rhs), .binary(let lhs, .subtract, let rhs),
                 .binary(let lhs, .multiply, let rhs), .binary(let lhs, .divide, let rhs):
                remaining.append(lhs); remaining.append(rhs)
            default: break
            }
        }
        return false
    }

    /// Whether the expression is itself a condition, which DuckDB returns as a Boolean.
    private static func isCondition(_ expression: Expression) -> Bool {
        var current = expression
        while case .grouped(let child) = current.syntax { current = child }
        switch current.syntax {
        case .isNull, .inList, .between, .exists, .inSubquery, .queryExists, .queryMembership, .unary(.not, _): return true
        case .binary(_, let operation, _):
            switch operation {
            case .equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual,
                 .isDistinctFrom, .isNotDistinctFrom, .and, .or: return true
            default: return false
            }
        default: return false
        }
    }
}
