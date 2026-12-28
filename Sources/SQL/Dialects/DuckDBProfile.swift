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
    /// CAST to this type gives other values.
    case cast(SQLCastType)
    /// The math function, or this number of arguments, gives other values.
    case mathFunction(MathFunction)
    /// The percentile function gives other values, or its percentage isn't a literal within its range.
    case percentileFunction(PercentileFunction)
    /// The ESCAPE of LIKE must be a visible text of one ASCII character, and not a letter, `%` or `_`.
    case likeEscape
    /// DuckDB doesn't promise the order in which it joins rows to text. Add ORDER BY to the aggregate.
    case textAggregateWithoutOrder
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
        case .cast(let type): "CAST AS \(type.rawValue)"
        case .mathFunction(let function): "\(function.rawValue) with these arguments"
        case .percentileFunction(let function): "\(function.rawValue) with these arguments"
        case .likeEscape: "this ESCAPE character"
        case .textAggregateWithoutOrder: "a text aggregate without ORDER BY"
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
            case .remainder: isReal(lhs) || isReal(rhs) ? .binaryOperator(operation) : nil
            case .equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual,
                 .is, .isNot, .isDistinctFrom, .isNotDistinctFrom: mixesTypes([lhs, rhs]) ? .mixedTypes : nil
            case .divide: isReal(lhs) || isReal(rhs) ? nil : .divisionWithoutReal
            case .concatenate: [lhs, rhs].contains(where: changesAsText) ? .textConversion : nil
            case .shiftLeft, .shiftRight: integer(rhs).map((0...63).contains) == true ? nil : .binaryOperator(operation)
            case .jsonText, .jsonValue, .regexp, .notRegexp, .match, .notMatch: .binaryOperator(operation)
            }
        case .inList(let value, let values, _): values.isEmpty ? .emptyList : mixesTypes([value] + values) ? .mixedTypes : nil
        case .between(let value, let lower, let upper, _): mixesTypes([value, lower, upper]) ? .mixedTypes : nil
        case .caseExpression(let base, let arms, let otherwise):
            if let base, mixesTypes([base] + arms.map(\.condition)) { .mixedTypes }
            else if mixesTypes(arms.map(\.result) + (otherwise.map { [$0] } ?? [])) { .mixedTypes }
            else { nil }
        case .function(let function, let arguments, _):
            refusal(of: function, arguments)
        case .keyword: .feature(.keywordExpressions)
        case .like(_, _, let escape, _): escape.map(isPlainEscape) == false ? .likeEscape : nil
        case .glob: .feature(.globExpression)
        case .cast(let value, let type):
            switch type {
            case .integer, .real: isText(value) ? .cast(type) : nil
            case .text: changesAsText(value) ? .textConversion : nil
            case .blob, .numeric: .cast(type)
            }
        case .rowComparison: .feature(.rowComparisons)
        case .rowMembership, .rowInSubquery, .queryRowMembership: .feature(.rowMembership)
        case .rowBetween: .feature(.rowBetween)
        case .collate: .collation
        case .registeredFunction: .feature(.registeredScalarFunctions)
        case .jsonFunction: .feature(.jsonFunctions)
        case .fts5Function: .feature(.fts5Functions)
        case .jsonAggregate: .feature(.jsonAggregates)
        case .mathFunction(let function, let arguments):
            function == .mod || function == .log && arguments.count == 2 ? .mathFunction(function) : nil
        case .percentileAggregate(let function, let arguments):
            switch function {
            case .median: nil
            case .percentile: isLiteral(arguments.last, in: 0...100) ? nil : .percentileFunction(function)
            case .continuous: isLiteral(arguments.last, in: 0...1) ? nil : .percentileFunction(function)
            case .discrete: .percentileFunction(function)
            }
        case .stringAggregate: .textAggregateWithoutOrder
        case .orderedAggregate(let aggregate, _):
            if case .stringAggregate(_, let arguments, _) = aggregate.syntax {
                arguments.contains(where: changesAsText) ? .textConversion : nil
            } else {
                refusal(of: aggregate)
            }
        }
    }

    private static func refusal(of function: SQLFunction, _ arguments: [Expression]) -> Self? {
        switch function {
        case .count, .length, .lower, .upper, .octetLength, .instr, .replace, .trim, .leftTrim, .rightTrim, .unicode: nil
        case .sum, .average, .absolute, .sign: arguments.contains(where: isText) ? .function(function) : nil
        case .minimum, .maximum: arguments.count == 1 ? nil : .function(function)
        case .coalesce, .nullIf, .ifNull: mixesTypes(arguments) ? .mixedTypes : nil
        case .iif, .ifFunction:
            mixesTypes(arguments.enumerated().filter { index, _ in
                index % 2 == 1 || index == arguments.count - 1
            }.map(\.element)) ? .mixedTypes : nil
        case .concat, .concatWS: arguments.contains(where: changesAsText) ? .textConversion : nil
        case .substring: arguments.dropFirst().contains(where: isReal) ? .function(function) : nil
        case .round:
            // With more digits the last one often differs.
            if arguments.first.map(isText) == true { .function(function) }
            else if arguments.count < 2 || integer(arguments[1]).map((0...12).contains) == true { nil }
            else { .function(function) }
        case .date, .time, .dateTime, .unixEpoch, .strftime:
            DuckDBSpelling.date(function, arguments) == nil ? .function(function) : nil
        default: .function(function)
        }
    }

    private static func integer(_ expression: Expression) -> Int64? {
        switch expression.syntax {
        case .literal(.integer(let value)), .bind(.integer(let value)): value
        default: nil
        }
    }

    private static func isLiteral(_ expression: Expression?, in range: ClosedRange<Double>) -> Bool {
        switch expression?.syntax {
        case .literal(.integer(let value)): range.contains(Double(value))
        case .literal(.real(let value)): range.contains(value)
        default: false
        }
    }

    private static func isPlainEscape(_ expression: Expression) -> Bool {
        guard case .literal(.text(let text)) = expression.syntax else {
            if case .bind(.text(let text)) = expression.syntax { return isPlainEscape(.literal(.text(text))) }
            return false
        }
        guard let byte = text.utf8.first, text.utf8.count == 1, byte < 128 else { return false }
        let isLetter = (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 32)
        return !isLetter && byte != UInt8(ascii: "%") && byte != UInt8(ascii: "_")
    }

    /// SQLite reads a number from the start of any text, DuckDB only from a complete number.
    private static func isText(_ expression: Expression) -> Bool {
        valueType(expression) == .text
    }

    private static func changesAsText(_ expression: Expression) -> Bool {
        isCondition(expression) || isReal(expression)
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
            case .countAll, .unary, .cast(_, .integer), .cast(_, .real), .mathFunction, .percentileAggregate:
                return .number
            case .cast(_, .text), .binary(_, .concatenate, _): return .text
            case .function(let function, _, _):
                switch function {
                case .count, .sum, .average, .length, .absolute, .octetLength, .instr, .unicode, .sign, .round, .unixEpoch:
                    return .number
                case .lower, .upper, .replace, .trim, .leftTrim, .rightTrim, .substring, .concat, .concatWS,
                     .date, .time, .dateTime, .strftime: return .text
                default: return nil
                }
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
            case .literal(.real), .bind(.real), .function(.average, _, _), .function(.round, _, _), .cast(_, .real),
                 .percentileAggregate: return true
            case .mathFunction(let function, _):
                switch function {
                case .ceil, .ceiling, .floor, .trunc: break
                default: return true
                }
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
        case .isNull, .inList, .between, .like, .exists, .inSubquery, .queryExists, .queryMembership, .unary(.not, _): return true
        case .binary(_, let operation, _):
            switch operation {
            case .equal, .notEqual, .lessThan, .lessThanOrEqual, .greaterThan, .greaterThanOrEqual,
                 .is, .isNot, .isDistinctFrom, .isNotDistinctFrom, .and, .or: return true
            default: return false
            }
        default: return false
        }
    }
}
