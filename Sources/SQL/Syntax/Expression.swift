/// The closed unary operator vocabulary admitted by F1.
public enum UnaryOperator: String, Sendable {
    /// Unary SQL +.
    case plus = "+"
    /// Unary SQL -.
    case minus = "-"
    /// SQL NOT.
    case not = "NOT"
    /// Unary SQL ~.
    case bitwiseNot = "~"
}

/// The closed binary operator vocabulary. F2A operators require explicit profile admission.
public enum BinaryOperator: String, Sendable {
    /// SQL addition.
    case add = "+"
    /// SQL subtraction.
    case subtract = "-"
    /// SQL multiplication.
    case multiply = "*"
    /// SQL division.
    case divide = "/"
    /// SQL remainder.
    case remainder = "%"
    /// SQL concatenation.
    case concatenate = "||"
    /// SQL bitwise AND; admitted by the F2A profile.
    case bitwiseAnd = "&"
    /// SQL bitwise OR; admitted by the F2A profile.
    case bitwiseOr = "|"
    /// SQL left shift; admitted by the F2A profile.
    case shiftLeft = "<<"
    /// SQL right shift; admitted by the F2A profile.
    case shiftRight = ">>"
    /// SQLite JSON extraction producing JSON text or NULL; admitted by F2A.
    case jsonText = "->"
    /// SQLite JSON extraction producing an SQL scalar or NULL; admitted by F2A.
    case jsonValue = "->>"
    /// SQLite REGEXP syntax; a connection-provided function is required.
    case regexp = "REGEXP"
    /// SQLite NOT REGEXP syntax; a connection-provided function is required.
    case notRegexp = "NOT REGEXP"
    /// SQLite MATCH syntax; a suitable native provider and context are required.
    case match = "MATCH"
    /// SQLite NOT MATCH syntax; native providers may reject the context.
    case notMatch = "NOT MATCH"
    /// SQL equality.
    case equal = "="
    /// SQL inequality.
    case notEqual = "<>"
    /// SQL less-than comparison.
    case lessThan = "<"
    /// SQL less-than-or-equal comparison.
    case lessThanOrEqual = "<="
    /// SQL greater-than comparison.
    case greaterThan = ">"
    /// SQL greater-than-or-equal comparison.
    case greaterThanOrEqual = ">="
    /// SQL IS, with native NULL behavior.
    case `is` = "IS"
    /// SQL IS NOT, with native NULL behavior.
    case isNot = "IS NOT"
    /// SQL IS DISTINCT FROM; admitted by the F2A profile.
    case isDistinctFrom = "IS DISTINCT FROM"
    /// SQL IS NOT DISTINCT FROM; admitted by the F2A profile.
    case isNotDistinctFrom = "IS NOT DISTINCT FROM"
    /// SQL AND.
    case and = "AND"
    /// SQL OR.
    case or = "OR"
}

/// Closed built-in function vocabulary, with explicit admission for F2A additions.
/// Arbitrary serializer callbacks are not an escape hatch.
public enum SQLFunction: Sendable, Equatable {
    /// count with one expression argument.
    case count
    /// sum with one expression argument.
    case sum
    /// SQLite total with one expression argument.
    case total
    /// avg with one expression argument.
    case average
    /// min with one or more expressions; native context determines scalar or aggregate behavior.
    case minimum
    /// max with one or more expressions; native context determines scalar or aggregate behavior.
    case maximum
    /// length with one expression argument.
    case length
    /// lower with one expression argument.
    case lower
    /// upper with one expression argument.
    case upper
    /// abs with one expression argument.
    case absolute
    /// coalesce with at least two expressions.
    case coalesce
    /// nullif with exactly two expressions.
    case nullIf
    /// typeof with one expression argument.
    case typeOf
    /// hex with one expression argument.
    case hex
    /// SQLite ifnull with two arguments; admitted by the F2A profile.
    case ifNull
    /// SQLite substr with two or three arguments; admitted by the F2A profile.
    case substring
    /// SQLite octet_length with one argument; admitted by the F2A profile.
    case octetLength
    /// SQLite instr with two arguments; admitted by the F2A profile.
    case instr
    /// SQLite replace with three arguments; admitted by the F2A profile.
    case replace
    /// SQLite trim with one or two arguments; admitted by the F2A profile.
    case trim
    /// SQLite ltrim with one or two arguments; admitted by the F2A profile.
    case leftTrim
    /// SQLite rtrim with one or two arguments; admitted by the F2A profile.
    case rightTrim
    /// SQLite unicode with one argument; admitted by the F2A profile.
    case unicode
    /// SQLite unhex with one or two arguments; admitted by the F2A profile.
    case unhex
    /// SQLite quote with one argument; admitted by the F2A profile.
    case quote
    /// SQLite char with zero or more arguments; admitted by the F2A profile.
    case character
    /// SQLite format with zero or more arguments; admitted by the F2A profile.
    case format
    /// SQLite concat with one or more arguments; admitted by the F2A profile.
    case concat
    /// SQLite concat_ws with at least two arguments; admitted by the F2A profile.
    case concatWS
    /// SQLite round with one or two arguments; admitted by the F2A profile.
    case round
    /// SQLite sign with one argument; admitted by the F2A profile.
    case sign
    /// SQLite iif with at least two arguments; admitted by the F2A profile.
    case iif
    /// SQLite if with at least two arguments; admitted by the F2A profile.
    case ifFunction
    /// SQLite random with no arguments; admitted by the F2A profile.
    case randomValue
    /// SQLite randomblob with one argument; admitted by the F2A profile.
    case randomBlob
    /// SQLite zeroblob with one argument; admitted by the F2A profile.
    case zeroBlob
    /// SQLite changes with no arguments; result is connection-dependent.
    case changes
    /// SQLite total_changes with no arguments; result is connection-dependent.
    case totalChanges
    /// SQLite last_insert_rowid with no arguments; result is connection-dependent.
    case lastInsertRowID
    /// SQLite sqlite_version with no arguments; result is runtime-dependent.
    case sqliteVersion
    /// SQLite sqlite_source_id with no arguments; result is runtime-dependent.
    case sqliteSourceID
    /// SQLite sqlite_compileoption_get with one argument; runtime build options apply.
    case sqliteCompileOptionGet
    /// SQLite sqlite_compileoption_used with one argument; runtime build options apply.
    case sqliteCompileOptionUsed
    /// SQLite date with zero or more arguments; admitted by the F2A profile.
    case date
    /// SQLite time with zero or more arguments; admitted by the F2A profile.
    case time
    /// SQLite datetime with zero or more arguments; admitted by the F2A profile.
    case dateTime
    /// SQLite julianday with zero or more arguments; admitted by the F2A profile.
    case julianDay
    /// SQLite unixepoch with zero or more arguments; admitted by the F2A profile.
    case unixEpoch
    /// SQLite strftime with zero or more arguments; admitted by the F2A profile.
    case strftime
    /// SQLite timediff with exactly two arguments; admitted by the F2A profile.
    case timeDiff
    /// SQLite likelihood with a constant probability; admitted by the F2A profile.
    case likelihood
    /// SQLite likely with one argument; admitted by the F2A profile.
    case likely
    /// SQLite unlikely with one argument; admitted by the F2A profile.
    case unlikely

    /// The exact lowercase SQL spelling admitted by F1.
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
        case .ifNull: "ifnull"
        case .substring: "substr"
        case .octetLength: "octet_length"
        case .instr: "instr"
        case .replace: "replace"
        case .trim: "trim"
        case .leftTrim: "ltrim"
        case .rightTrim: "rtrim"
        case .unicode: "unicode"
        case .unhex: "unhex"
        case .quote: "quote"
        case .character: "char"
        case .format: "format"
        case .concat: "concat"
        case .concatWS: "concat_ws"
        case .round: "round"
        case .sign: "sign"
        case .iif: "iif"
        case .ifFunction: "if"
        case .randomValue: "random"
        case .randomBlob: "randomblob"
        case .zeroBlob: "zeroblob"
        case .changes: "changes"
        case .totalChanges: "total_changes"
        case .lastInsertRowID: "last_insert_rowid"
        case .sqliteVersion: "sqlite_version"
        case .sqliteSourceID: "sqlite_source_id"
        case .sqliteCompileOptionGet: "sqlite_compileoption_get"
        case .sqliteCompileOptionUsed: "sqlite_compileoption_used"
        case .date: "date"
        case .time: "time"
        case .dateTime: "datetime"
        case .julianDay: "julianday"
        case .unixEpoch: "unixepoch"
        case .strftime: "strftime"
        case .timeDiff: "timediff"
        case .likelihood: "likelihood"
        case .likely: "likely"
        case .unlikely: "unlikely"
        }
    }

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .minimum, .maximum: count >= 1
        case .coalesce: count >= 2
        case .nullIf, .ifNull, .instr, .likelihood: count == 2
        case .replace: count == 3
        case .substring: count == 2 || count == 3
        case .trim, .leftTrim, .rightTrim, .unhex: count == 1 || count == 2
        case .character, .format: true
        case .concat: count >= 1
        case .concatWS: count >= 2
        case .round: count == 1 || count == 2
        case .iif, .ifFunction: count >= 2
        case .randomValue, .changes, .totalChanges, .lastInsertRowID, .sqliteVersion, .sqliteSourceID: count == 0
        case .date, .time, .dateTime, .julianDay, .unixEpoch, .strftime: true
        case .timeDiff: count == 2
        default: count == 1
        }
    }

    var admitsDistinct: Bool {
        switch self {
        case .count, .sum, .total, .average, .minimum, .maximum: true
        default: false
        }
    }

    var requiresF2A: Bool {
        switch self {
        case .ifNull, .substring, .octetLength, .instr, .replace, .trim,
             .leftTrim, .rightTrim, .unicode, .unhex, .quote,
             .character, .format, .concat, .concatWS, .round, .sign, .iif, .ifFunction,
             .randomValue, .randomBlob, .zeroBlob, .changes, .totalChanges, .lastInsertRowID,
             .sqliteVersion, .sqliteSourceID, .sqliteCompileOptionGet, .sqliteCompileOptionUsed,
             .date, .time, .dateTime, .julianDay, .unixEpoch, .strftime, .timeDiff,
             .likelihood, .likely, .unlikely: true
        default: false
        }
    }
}

/// Aggregate functions admitted with one expression argument.
public enum AggregateFunction: Sendable {
    /// count(expression).
    case count
    /// sum(expression).
    case sum
    /// total(expression).
    case total
    /// avg(expression).
    case average
    /// min(expression), the aggregate one-argument form.
    case minimum
    /// max(expression), the aggregate one-argument form.
    case maximum

    var sqlFunction: SQLFunction {
        switch self {
        case .count: .count
        case .sum: .sum
        case .total: .total
        case .average: .average
        case .minimum: .minimum
        case .maximum: .maximum
        }
    }
}

/// SQLite string aggregate names admitted by the F2C profile.
public enum StringAggregateFunction: String, Sendable {
    /// group_concat(value) or group_concat(value, separator).
    case groupConcat = "group_concat"
    /// string_agg(value, separator).
    case stringAggregate = "string_agg"
}

/// A bounded aggregate-call role for structured aggregate clauses.
public struct AggregateCall: Sendable {
    let expression: Expression

    /// Creates a one-argument aggregate with optional explicit DISTINCT.
    public init(_ function: AggregateFunction, _ argument: Expression, distinct: Bool = false) {
        self.expression = .call(function.sqlFunction, [argument], distinct: distinct)
    }

    private init(expression: Expression) { self.expression = expression }

    /// Creates the aggregate count(*) form.
    public static func countAll() -> Self { Self(expression: .countAll()) }

    /// Creates group_concat(value), with optional DISTINCT.
    public static func groupConcat(_ value: Expression, distinct: Bool = false) -> Self {
        Self(expression: .stringAggregate(.groupConcat, arguments: [value], distinct: distinct))
    }

    /// Creates group_concat(value, separator).
    public static func groupConcat(_ value: Expression, separator: Expression) -> Self {
        Self(expression: .stringAggregate(.groupConcat, arguments: [value, separator], distinct: false))
    }

    /// Creates string_agg(value, separator).
    public static func stringAggregate(_ value: Expression, separator: Expression) -> Self {
        Self(expression: .stringAggregate(.stringAggregate, arguments: [value, separator], distinct: false))
    }

    /// Creates json_group_array(value), with optional DISTINCT.
    public static func jsonGroupArray(_ value: Expression, distinct: Bool = false) -> Self {
        Self(expression: .jsonAggregate(.groupArray, arguments: [value], distinct: distinct))
    }

    /// Creates jsonb_group_array(value), with optional DISTINCT.
    public static func jsonbGroupArray(_ value: Expression, distinct: Bool = false) -> Self {
        Self(expression: .jsonAggregate(.binaryGroupArray, arguments: [value], distinct: distinct))
    }

    /// Creates json_group_object(label, value).
    public static func jsonGroupObject(_ label: Expression, value: Expression) -> Self {
        Self(expression: .jsonAggregate(.groupObject, arguments: [label, value], distinct: false))
    }

    /// Creates jsonb_group_object(label, value).
    public static func jsonbGroupObject(_ label: Expression, value: Expression) -> Self {
        Self(expression: .jsonAggregate(.binaryGroupObject, arguments: [label, value], distinct: false))
    }

    /// Creates median(value) (G-EXT engine-extension profile).
    public static func median(_ value: Expression) -> Self {
        Self(expression: .percentileAggregate(.median, arguments: [value]))
    }

    /// Creates percentile(value, percentage), percentile_cont(value, fraction) or
    /// percentile_disc(value, fraction) (G-EXT engine-extension profile).
    public static func percentile(_ function: PercentileFunction, _ value: Expression, _ position: Expression) -> Self {
        Self(expression: .percentileAggregate(function, arguments: [value, position]))
    }

    /// Adds ordered aggregate input expressions; SQLite determines their runtime semantics.
    public func ordered(by terms: [WindowOrdering]) -> Self {
        Self(expression: .orderedAggregate(expression, terms: terms))
    }
}

/// Caller-supplied scalar function metadata. It does not register or verify a native function.
public struct RegisteredScalarFunction: Sendable {
    /// The single function identifier, emitted with identifier quoting.
    public let name: Identifier
    /// The minimum accepted argument count, inclusive.
    public let minimumArguments: Int
    /// The maximum accepted argument count, or nil for an unbounded declared maximum.
    public let maximumArguments: Int?

    /// Describes a function already supplied by a consumer; emission validates the bounds.
    public init(_ name: Identifier, minimumArguments: Int, maximumArguments: Int? = nil) {
        self.name = name
        self.minimumArguments = minimumArguments
        self.maximumArguments = maximumArguments
    }
}

/// A SQLite keyword expression admitted by the explicit F2A profile.
/// SQLite may resolve TRUE and FALSE as identifiers when schema names shadow them.
public enum SQLKeyword: String, Sendable {
    /// The TRUE spelling; native name resolution may shadow it.
    case trueLiteral = "TRUE"
    /// The FALSE spelling; native name resolution may shadow it.
    case falseLiteral = "FALSE"
    /// SQLite CURRENT_DATE.
    case currentDate = "CURRENT_DATE"
    /// SQLite CURRENT_TIME.
    case currentTime = "CURRENT_TIME"
    /// SQLite CURRENT_TIMESTAMP.
    case currentTimestamp = "CURRENT_TIMESTAMP"
}

/// A closed set of SQLite CAST type names admitted by the F2A profile.
public enum SQLCastType: String, Sendable {
    /// INTEGER affinity.
    case integer = "INTEGER"
    /// REAL affinity.
    case real = "REAL"
    /// TEXT affinity.
    case text = "TEXT"
    /// BLOB affinity.
    case blob = "BLOB"
    /// NUMERIC affinity.
    case numeric = "NUMERIC"
}

/// One ordered WHEN/THEN pair in a structured SQL CASE expression.
public struct CaseArm: Sendable {
    /// The WHEN condition, or comparison value in a simple CASE.
    public let condition: Expression
    /// The result selected when this arm matches.
    public let result: Expression

    /// Creates a pair without evaluating either SQL expression.
    public init(_ condition: Expression, then result: Expression) {
        self.condition = condition
        self.result = result
    }
}

/// A comparison operator for two equally sized SQL row values.
public enum RowComparison: String, Sendable {
    /// SQL equality.
    case equal = "="
    /// SQL inequality.
    case notEqual = "<>"
    /// SQL less-than comparison.
    case lessThan = "<"
    /// SQL less-than-or-equal comparison.
    case lessThanOrEqual = "<="
    /// SQL greater-than comparison.
    case greaterThan = ">"
    /// SQL greater-than-or-equal comparison.
    case greaterThanOrEqual = ">="
    /// SQL IS comparison.
    case `is` = "IS"
    /// SQL IS NOT comparison.
    case isNot = "IS NOT"
    /// SQL IS DISTINCT FROM comparison.
    case isDistinctFrom = "IS DISTINCT FROM"
    /// SQL IS NOT DISTINCT FROM comparison.
    case isNotDistinctFrom = "IS NOT DISTINCT FROM"
}

/// A bounded row value for row-specific operations. It is not a scalar projection.
public struct RowValue: Sendable {
    /// Retained row elements, or an empty list after construction failure.
    public let elements: [Expression]
    /// The first construction error, if any.
    public let diagnostic: SQLError?
    /// Logical node count including the row wrapper and repeated occurrences.
    public let nodeCount: Int
    /// Depth including the row wrapper, with a rejected row at depth one.
    public let depth: Int

    private init(elements: [Expression], diagnostic: SQLError?, nodeCount: Int, depth: Int) {
        self.elements = elements
        self.diagnostic = diagnostic
        self.nodeCount = nodeCount
        self.depth = depth
    }

    /// Creates a row of at least two expressions, checking all limits before retention.
    public init(_ elements: [Expression]) {
        guard elements.count >= 2 else {
            self.init(elements: [], diagnostic: .invalidRowArity, nodeCount: 1, depth: 1)
            return
        }
        guard elements.count <= SyntaxLimits.maximumClauseItems else {
            self.init(elements: [], diagnostic: .limitExceeded(.clauseItems), nodeCount: 1, depth: 1)
            return
        }
        var nodes = 1
        var depth = 1
        for element in elements {
            if case .invalid(let error) = element.syntax {
                self.init(elements: [], diagnostic: error, nodeCount: 1, depth: 1)
                return
            }
            guard element.depth < SyntaxLimits.maximumDepth else {
                self.init(elements: [], diagnostic: .limitExceeded(.depth), nodeCount: 1, depth: 1)
                return
            }
            guard element.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                self.init(elements: [], diagnostic: .limitExceeded(.nodes), nodeCount: 1, depth: 1)
                return
            }
            nodes += element.nodeCount
            depth = max(depth, element.depth + 1)
        }
        self.init(elements: elements, diagnostic: nil, nodeCount: nodes, depth: depth)
    }

    /// Forms a structured comparison without evaluating either row.
    public func compared(_ op: RowComparison, to other: RowValue) -> Expression {
        .compareRows(self, op, other)
    }

    /// Forms row IN with an explicit list of equally sized rows, including an empty list.
    public func inRows(_ values: [RowValue]) -> Expression {
        .rowMembership(self, values, negated: false)
    }

    /// Forms row NOT IN with an explicit list of equally sized rows, including an empty list.
    public func notInRows(_ values: [RowValue]) -> Expression {
        .rowMembership(self, values, negated: true)
    }

    /// Forms row IN against a structured Select; SQLite checks result width.
    public func inSubquery(_ query: Select) -> Expression {
        .rowInSubquery(self, query)
    }

    /// Forms row NOT IN against a structured Select; SQLite checks result width.
    public func notInSubquery(_ query: Select) -> Expression {
        .rowInSubquery(self, query, negated: true)
    }

    /// Forms row IN against any admitted structured query.
    public func inSubquery(_ query: Query) -> Expression {
        .rowInSubquery(self, query)
    }

    /// Forms row NOT IN against any admitted structured query.
    public func notInSubquery(_ query: Query) -> Expression {
        .rowInSubquery(self, query, negated: true)
    }

    /// Forms row BETWEEN with two equally sized row bounds.
    public func between(_ lower: RowValue, and upper: RowValue) -> Expression {
        .rowBetween(self, lower: lower, upper: upper, negated: false)
    }

    /// Forms row NOT BETWEEN with two equally sized row bounds.
    public func notBetween(_ lower: RowValue, and upper: RowValue) -> Expression {
        .rowBetween(self, lower: lower, upper: upper, negated: true)
    }
}

/// A concrete, inspectable expression value. Factories bound recursive structure
/// before retaining it. No algebra, affinity, collation or NULL rewrite occurs.
public struct Expression: Sendable {
    /// The inspectable closed syntax of an expression. Construct expressions through the bounded factories on Expression.
    public indirect enum Syntax: Sendable {
        /// An explicitly qualified column name.
        case column(QualifiedName)
        /// One parameter occurrence and its separate value.
        case bind(SQLValue)
        /// A value emitted directly as SQL literal syntax.
        case literal(SQLValue)
        /// A closed F2A keyword expression; native SQLite resolves its meaning.
        case keyword(SQLKeyword)
        /// A unary operator and its operand.
        case unary(UnaryOperator, Expression)
        /// Left operand, binary operator, and right operand.
        case binary(Expression, BinaryOperator, Expression)
        /// An explicit IS NULL or IS NOT NULL test.
        case isNull(Expression, negated: Bool)
        /// An ordered IN or NOT IN list, which may be empty in SQLite.
        case inList(Expression, [Expression], negated: Bool)
        /// BETWEEN or NOT BETWEEN with separate value, lower, and upper operands.
        case between(Expression, lower: Expression, upper: Expression, negated: Bool)
        /// LIKE or NOT LIKE with a pattern and optional ESCAPE expression.
        case like(Expression, pattern: Expression, escape: Expression?, negated: Bool)
        /// GLOB or NOT GLOB with a structured pattern expression.
        case glob(Expression, pattern: Expression, negated: Bool)
        /// A searched or simple CASE with ordered arms and optional ELSE.
        case caseExpression(base: Expression?, arms: [CaseArm], otherwise: Expression?)
        /// Explicit CAST of an expression to a closed declared type name.
        case cast(Expression, SQLCastType)
        /// A comparison of two equally sized row values.
        case rowComparison(RowValue, RowComparison, RowValue)
        /// A row IN or NOT IN an ordered explicit list of equally sized rows.
        case rowMembership(RowValue, [RowValue], negated: Bool)
        /// Row BETWEEN or NOT BETWEEN with equally sized row bounds.
        case rowBetween(RowValue, lower: RowValue, upper: RowValue, negated: Bool)
        /// A structured scalar subquery, evaluated by the native engine.
        case scalarSubquery(Select)
        /// An EXISTS or NOT EXISTS structured subquery.
        case exists(Select, negated: Bool)
        /// IN or NOT IN with a scalar expression and a structured subquery.
        case inSubquery(Expression, Select, negated: Bool)
        /// Row IN or NOT IN with a structured subquery.
        case rowInSubquery(RowValue, Select, negated: Bool)
        /// A scalar structured query expression.
        case queryScalar(Query)
        /// EXISTS or NOT EXISTS over a structured query.
        case queryExists(Query, negated: Bool)
        /// Scalar IN or NOT IN over a structured query.
        case queryMembership(Expression, Query, negated: Bool)
        /// Row IN or NOT IN over a structured query.
        case queryRowMembership(RowValue, Query, negated: Bool)
        /// An operand with an explicit named collation.
        case collate(Expression, Identifier)
        /// A named built-in F1 function, its ordered arguments and DISTINCT flag.
        case function(SQLFunction, [Expression], distinct: Bool)
        /// A caller-described scalar function and ordered argument expressions.
        case registeredFunction(RegisteredScalarFunction, [Expression])
        /// A checked JSON or JSONB scalar function.
        case jsonFunction(JSONFunction, [Expression])
        /// A checked FTS5 auxiliary call with a table-name role.
        case fts5Function(FTS5Function, Identifier, [Expression])
        /// A typed JSON or JSONB aggregate with fixed arguments.
        case jsonAggregate(JSONAggregateFunction, [Expression], distinct: Bool)
        /// A checked optional math function.
        case mathFunction(MathFunction, [Expression])
        /// A percentile aggregate with its fixed arguments.
        case percentileAggregate(PercentileFunction, [Expression])
        /// A typed string aggregate with its fixed arguments.
        case stringAggregate(StringAggregateFunction, [Expression], distinct: Bool)
        /// A typed aggregate with structured argument-order terms.
        case orderedAggregate(Expression, [WindowOrdering])
        /// An aggregate-call role with an explicit FILTER predicate.
        case aggregateFilter(Expression, predicate: Expression)
        /// A zero-argument window function over an inline specification.
        case windowFunction(WindowFunction, WindowSpec)
        /// ntile with a structured bucket-count expression.
        case windowNtile(Expression, WindowSpec)
        /// A positional value function with a fixed argument form.
        case windowValue(WindowValueCall, WindowSpec)
        /// An aggregate, optional FILTER and inline window specification.
        case aggregateWindow(Expression, predicate: Expression?, WindowSpec)
        /// A zero-argument function referencing a named window.
        case namedWindowFunction(WindowFunction, Identifier)
        /// ntile referencing a named window.
        case namedWindowNtile(Expression, Identifier)
        /// A positional value function referencing a named window.
        case namedWindowValue(WindowValueCall, Identifier)
        /// An aggregate, optional FILTER and named window reference.
        case namedAggregateWindow(Expression, predicate: Expression?, Identifier)
        /// The special count(*) form.
        case countAll
        /// A retained explicit parenthesis group.
        case grouped(Expression)
        /// A construction error without retained rejected children.
        case invalid(SQLError)
    }

    /// The normalized syntax or a construction diagnostic.
    public let syntax: Syntax
    /// The retained expression depth, with a leaf or rejected expression at depth one.
    public let depth: Int
    /// The retained logical node count, including repeated occurrences.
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
        additionalNodes: Int = 0,
        additionalDepth: Int = 0,
        _ syntax: () -> Syntax
    ) -> Self {
        var depth = 1
        var nodes = 1
        guard additionalNodes >= 0, additionalNodes <= SyntaxLimits.maximumNodes - nodes,
              additionalDepth >= 0, additionalDepth < SyntaxLimits.maximumDepth else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        nodes += additionalNodes
        for child in children {
            if case .invalid(let error) = child.syntax { return Self(.invalid(error)) }
            guard child.depth < SyntaxLimits.maximumDepth - additionalDepth else {
                return Self(.invalid(.limitExceeded(.depth)))
            }
            guard child.nodeCount <= SyntaxLimits.maximumNodes - nodes else {
                return Self(.invalid(.limitExceeded(.nodes)))
            }
            nodes += child.nodeCount
            depth = max(depth, child.depth + 1 + additionalDepth)
        }
        return Self(syntax(), depth: depth, nodes: nodes)
    }

    /// Creates a column reference with one to three explicit name components.
    public static func column(_ name: QualifiedName) -> Self {
        guard !name.parts.isEmpty, name.parts.count <= 3 else {
            return Self(.invalid(.invalidQualification(.column, components: name.parts.count)))
        }
        return Self(.column(name))
    }
    /// Creates a bound parameter occurrence; the value is not SQL source.
    public static func bind(_ value: SQLValue) -> Self { Self(.bind(value)) }
    /// Creates an explicit SQL literal, validated on emission.
    public static func literal(_ value: SQLValue) -> Self { Self(.literal(value)) }
    /// Creates an F2A keyword expression without converting it to a Swift value.
    public static func keyword(_ keyword: SQLKeyword) -> Self { Self(.keyword(keyword)) }
    /// Forms a scalar subquery while sharing construction depth and node ceilings.
    public static func scalarSubquery(_ query: Select) -> Self {
        subquery(query) { .scalarSubquery(query) }
    }

    /// Forms EXISTS or NOT EXISTS while sharing construction depth and node ceilings.
    public static func exists(_ query: Select, negated: Bool = false) -> Self {
        subquery(query) { .exists(query, negated: negated) }
    }

    /// Forms a scalar expression from any admitted structured query.
    public static func scalarSubquery(_ query: Query) -> Self {
        queryExpression(query) { .queryScalar(query) }
    }

    /// Forms EXISTS or NOT EXISTS over any admitted structured query.
    public static func exists(_ query: Query, negated: Bool = false) -> Self {
        queryExpression(query) { .queryExists(query, negated: negated) }
    }

    /// Forms scalar IN or NOT IN against any admitted structured query.
    public static func inSubquery(_ value: Self, _ query: Query, negated: Bool = false) -> Self {
        if case .invalid(let error) = value.syntax { return Self(.invalid(error)) }
        if let error = query.diagnostic { return Self(.invalid(error)) }
        let depth = max(value.depth, query.embeddedDepth)
        guard depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard value.nodeCount < SyntaxLimits.maximumNodes,
              query.nodeCount <= SyntaxLimits.maximumNodes - 1 - value.nodeCount else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        return Self(.queryMembership(value, query, negated: negated), depth: depth + 1,
                    nodes: 1 + value.nodeCount + query.nodeCount)
    }

    /// Forms row IN or NOT IN against any admitted structured query.
    public static func rowInSubquery(_ value: RowValue, _ query: Query, negated: Bool = false) -> Self {
        if let error = value.diagnostic { return Self(.invalid(error)) }
        if let error = query.diagnostic { return Self(.invalid(error)) }
        let depth = max(value.depth, query.embeddedDepth)
        guard depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard value.nodeCount < SyntaxLimits.maximumNodes,
              query.nodeCount <= SyntaxLimits.maximumNodes - 1 - value.nodeCount else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        return Self(.queryRowMembership(value, query, negated: negated), depth: depth + 1,
                    nodes: 1 + value.nodeCount + query.nodeCount)
    }

    private static func queryExpression(_ query: Query, _ syntax: () -> Syntax) -> Self {
        if let error = query.diagnostic { return Self(.invalid(error)) }
        guard query.embeddedDepth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard query.nodeCount < SyntaxLimits.maximumNodes else { return Self(.invalid(.limitExceeded(.nodes))) }
        return Self(syntax(), depth: query.embeddedDepth + 1, nodes: query.nodeCount + 1)
    }

    /// Forms scalar IN or NOT IN against a structured query with shared limits.
    public static func inSubquery(_ value: Self, _ query: Select, negated: Bool = false) -> Self {
        if case .invalid(let error) = value.syntax { return Self(.invalid(error)) }
        if let error = query.diagnostic { return Self(.invalid(error)) }
        let childDepth = max(value.depth, query.embeddedDepth)
        guard childDepth < SyntaxLimits.maximumDepth else {
            return Self(.invalid(.limitExceeded(.depth)))
        }
        guard value.nodeCount < SyntaxLimits.maximumNodes,
              query.nodeCount <= SyntaxLimits.maximumNodes - 1 - value.nodeCount else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        return Self(.inSubquery(value, query, negated: negated), depth: childDepth + 1,
                    nodes: 1 + value.nodeCount + query.nodeCount)
    }

    /// Forms row IN or NOT IN against a structured query with shared limits.
    public static func rowInSubquery(_ value: RowValue, _ query: Select, negated: Bool = false) -> Self {
        if let error = value.diagnostic { return Self(.invalid(error)) }
        if let error = query.diagnostic { return Self(.invalid(error)) }
        let childDepth = max(value.depth, query.embeddedDepth)
        guard childDepth < SyntaxLimits.maximumDepth else {
            return Self(.invalid(.limitExceeded(.depth)))
        }
        guard value.nodeCount < SyntaxLimits.maximumNodes,
              query.nodeCount <= SyntaxLimits.maximumNodes - 1 - value.nodeCount else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        return Self(.rowInSubquery(value, query, negated: negated), depth: childDepth + 1,
                    nodes: 1 + value.nodeCount + query.nodeCount)
    }

    private static func subquery(_ query: Select, _ syntax: () -> Syntax) -> Self {
        if let error = query.diagnostic { return Self(.invalid(error)) }
        guard query.embeddedDepth < SyntaxLimits.maximumDepth else {
            return Self(.invalid(.limitExceeded(.depth)))
        }
        guard query.nodeCount < SyntaxLimits.maximumNodes else {
            return Self(.invalid(.limitExceeded(.nodes)))
        }
        return Self(syntax(), depth: query.embeddedDepth + 1, nodes: query.nodeCount + 1)
    }
    /// Forms a unary expression, checking retained structure limits.
    public static func unary(_ op: UnaryOperator, _ value: Self) -> Self {
        make([value]) { .unary(op, value) }
    }
    /// Forms a binary expression with unchanged left and right operand order.
    public static func binary(_ lhs: Self, _ op: BinaryOperator, _ rhs: Self) -> Self {
        make([lhs, rhs]) { .binary(lhs, op, rhs) }
    }
    /// Forms IS NULL, or IS NOT NULL when negated.
    public static func isNull(_ value: Self, negated: Bool = false) -> Self {
        make([value]) { .isNull(value, negated: negated) }
    }
    /// Forms IN or NOT IN with an explicitly ordered expression list.
    public static func inList(_ value: Self, _ values: [Self], negated: Bool = false) -> Self {
        guard values.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        return make([value] + values) { .inList(value, values, negated: negated) }
    }
    /// Forms BETWEEN or NOT BETWEEN with explicit lower and upper expressions.
    public static func between(
        _ value: Self, lower: Self, upper: Self, negated: Bool = false
    ) -> Self {
        make([value, lower, upper]) { .between(value, lower: lower, upper: upper, negated: negated) }
    }
    /// Forms LIKE or NOT LIKE with a structured pattern and optional ESCAPE expression.
    public static func like(
        _ value: Self, pattern: Self, escape: Self? = nil, negated: Bool = false
    ) -> Self {
        var children = [value, pattern]
        if let escape { children.append(escape) }
        return make(children) { .like(value, pattern: pattern, escape: escape, negated: negated) }
    }
    /// Forms GLOB or NOT GLOB with a structured pattern expression.
    public static func glob(_ value: Self, pattern: Self, negated: Bool = false) -> Self {
        make([value, pattern]) { .glob(value, pattern: pattern, negated: negated) }
    }
    /// Forms a searched or simple CASE, bounding all arms and children before retention.
    public static func caseExpression(
        base: Self? = nil, arms: [CaseArm], otherwise: Self? = nil
    ) -> Self {
        guard !arms.isEmpty else { return Self(.invalid(.emptyCase)) }
        guard arms.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        var children: [Self] = []
        if let base { children.append(base) }
        for arm in arms { children.append(arm.condition); children.append(arm.result) }
        if let otherwise { children.append(otherwise) }
        return make(children, additionalNodes: arms.count) {
            .caseExpression(base: base, arms: arms, otherwise: otherwise)
        }
    }
    /// Forms an explicit CAST without converting the value in Swift.
    public static func cast(_ value: Self, as type: SQLCastType) -> Self {
        make([value]) { .cast(value, type) }
    }
    /// Compares equally sized row values, checking combined limits before retention.
    public static func compareRows(_ lhs: RowValue, _ op: RowComparison, _ rhs: RowValue) -> Self {
        if let error = lhs.diagnostic { return Self(.invalid(error)) }
        if let error = rhs.diagnostic { return Self(.invalid(error)) }
        guard lhs.elements.count == rhs.elements.count else { return Self(.invalid(.mismatchedRowArity)) }
        return make(lhs.elements + rhs.elements, additionalNodes: 2, additionalDepth: 1) {
            .rowComparison(lhs, op, rhs)
        }
    }
    /// Forms row IN or NOT IN, validating the complete row list before retention.
    public static func rowMembership(_ lhs: RowValue, _ values: [RowValue], negated: Bool = false) -> Self {
        if let error = lhs.diagnostic { return Self(.invalid(error)) }
        guard values.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        guard lhs.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard lhs.nodeCount <= SyntaxLimits.maximumNodes - 1 else { return Self(.invalid(.limitExceeded(.nodes))) }
        var nodes = 1 + lhs.nodeCount
        var depth = 1 + lhs.depth
        for row in values {
            if let error = row.diagnostic { return Self(.invalid(error)) }
            guard row.elements.count == lhs.elements.count else { return Self(.invalid(.mismatchedRowArity)) }
            guard row.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
            guard row.nodeCount <= SyntaxLimits.maximumNodes - nodes else { return Self(.invalid(.limitExceeded(.nodes))) }
            nodes += row.nodeCount
            depth = max(depth, row.depth + 1)
        }
        return Self(.rowMembership(lhs, values, negated: negated), depth: depth, nodes: nodes)
    }
    /// Forms row BETWEEN or NOT BETWEEN, validating all rows before retention.
    public static func rowBetween(
        _ value: RowValue, lower: RowValue, upper: RowValue, negated: Bool = false
    ) -> Self {
        if let error = value.diagnostic { return Self(.invalid(error)) }
        if let error = lower.diagnostic { return Self(.invalid(error)) }
        if let error = upper.diagnostic { return Self(.invalid(error)) }
        guard value.elements.count == lower.elements.count, value.elements.count == upper.elements.count else {
            return Self(.invalid(.mismatchedRowArity))
        }
        var nodes = 1
        var depth = 1
        for row in [value, lower, upper] {
            guard row.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
            guard row.nodeCount <= SyntaxLimits.maximumNodes - nodes else { return Self(.invalid(.limitExceeded(.nodes))) }
            nodes += row.nodeCount
            depth = max(depth, row.depth + 1)
        }
        return Self(.rowBetween(value, lower: lower, upper: upper, negated: negated), depth: depth, nodes: nodes)
    }
    /// Applies one explicitly named collation.
    public static func collate(_ value: Self, _ collation: Identifier) -> Self {
        make([value]) { .collate(value, collation) }
    }
    /// Forms a vocabulary-checked function call. Arity and DISTINCT are checked on emission.
    public static func call(_ function: SQLFunction, _ arguments: [Self], distinct: Bool = false) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        return make(arguments) { .function(function, arguments, distinct: distinct) }
    }

    /// Forms a checked JSON or JSONB call without reclassifying arguments or results.
    public static func call(_ function: JSONFunction, _ arguments: [Self]) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else { return Self(.invalid(.limitExceeded(.clauseItems))) }
        return make(arguments) { .jsonFunction(function, arguments) }
    }

    /// Forms a checked optional math function call; native availability is separate.
    public static func call(_ function: MathFunction, _ arguments: [Self]) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else { return Self(.invalid(.limitExceeded(.clauseItems))) }
        return make(arguments) { .mathFunction(function, arguments) }
    }

    /// Forms an FTS5 auxiliary call with a quoted table identifier and structured arguments.
    public static func fts5(_ function: FTS5Function, table: Identifier, arguments: [Self] = []) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else { return Self(.invalid(.limitExceeded(.clauseItems))) }
        return make(arguments) { .fts5Function(function, table, arguments) }
    }
    /// Forms a caller-described scalar function call; native registration remains external.
    public static func call(_ function: RegisteredScalarFunction, _ arguments: [Self]) -> Self {
        guard arguments.count <= SyntaxLimits.maximumClauseItems else {
            return Self(.invalid(.limitExceeded(.clauseItems)))
        }
        return make(arguments) { .registeredFunction(function, arguments) }
    }
    /// Forms an aggregate FILTER with a structured predicate and shared limits.
    public static func aggregateFilter(_ aggregate: AggregateCall, predicate: Self) -> Self {
        make([aggregate.expression, predicate]) { .aggregateFilter(aggregate.expression, predicate: predicate) }
    }

    static func stringAggregate(_ function: StringAggregateFunction, arguments: [Expression], distinct: Bool) -> Self {
        make(arguments) { .stringAggregate(function, arguments, distinct: distinct) }
    }

    static func percentileAggregate(_ function: PercentileFunction, arguments: [Expression]) -> Self {
        make(arguments) { .percentileAggregate(function, arguments) }
    }

    static func jsonAggregate(_ function: JSONAggregateFunction, arguments: [Expression], distinct: Bool) -> Self {
        make(arguments) { .jsonAggregate(function, arguments, distinct: distinct) }
    }

    static func orderedAggregate(_ aggregate: Expression, terms: [WindowOrdering]) -> Self {
        if case .invalid = aggregate.syntax { return aggregate }
        if case .orderedAggregate = aggregate.syntax { return Self(.invalid(.duplicateClause(.orderBy))) }
        if case .countAll = aggregate.syntax { return Self(.invalid(.invalidAggregateOrdering)) }
        guard !terms.isEmpty else { return Self(.invalid(.emptyClause(.orderBy))) }
        guard terms.count <= SyntaxLimits.maximumClauseItems else { return Self(.invalid(.limitExceeded(.clauseItems))) }
        guard aggregate.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard aggregate.nodeCount < SyntaxLimits.maximumNodes else { return Self(.invalid(.limitExceeded(.nodes))) }
        var nodes = 1 + aggregate.nodeCount
        var depth = aggregate.depth + 1
        for term in terms {
            if case .invalid(let error) = term.expression.syntax { return Self(.invalid(error)) }
            guard term.expression.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
            guard nodes < SyntaxLimits.maximumNodes else { return Self(.invalid(.limitExceeded(.nodes))) }
            nodes += 1
            guard term.expression.nodeCount <= SyntaxLimits.maximumNodes - nodes else { return Self(.invalid(.limitExceeded(.nodes))) }
            nodes += term.expression.nodeCount; depth = max(depth, term.expression.depth + 1)
        }
        return Self(.orderedAggregate(aggregate, terms), depth: depth, nodes: nodes)
    }
    /// Forms a zero-argument analytic function over a bounded inline window.
    public static func window(_ function: WindowFunction, over spec: WindowSpec) -> Self {
        windowExpression([], spec: spec) { .windowFunction(function, spec) }
    }

    /// Forms a zero-argument analytic function over a named window.
    public static func window(_ function: WindowFunction, over name: Identifier) -> Self {
        windowExpression([], spec: WindowSpec()) { .namedWindowFunction(function, name) }
    }

    /// Forms ntile with a bucket count evaluated by SQLite at execution time.
    public static func ntile(_ buckets: Expression, over spec: WindowSpec) -> Self {
        windowExpression([buckets], spec: spec) { .windowNtile(buckets, spec) }
    }

    /// Forms ntile over a named window.
    public static func ntile(_ buckets: Expression, over name: Identifier) -> Self {
        windowExpression([buckets], spec: WindowSpec()) { .namedWindowNtile(buckets, name) }
    }

    /// Forms a positional value function over a bounded inline window.
    public static func window(_ call: WindowValueCall, over spec: WindowSpec) -> Self {
        windowExpression(call.arguments, spec: spec) { .windowValue(call, spec) }
    }

    /// Forms a positional value function over a named window.
    public static func window(_ call: WindowValueCall, over name: Identifier) -> Self {
        windowExpression(call.arguments, spec: WindowSpec()) { .namedWindowValue(call, name) }
    }

    /// Forms an aggregate over an inline window with an optional FILTER predicate.
    public static func aggregateWindow(_ aggregate: AggregateCall, predicate: Self? = nil, over spec: WindowSpec) -> Self {
        if case .orderedAggregate = aggregate.expression.syntax { return Self(.invalid(.orderedWindowAggregate)) }
        if aggregate.expression.isDistinctAggregate {
            return Self(.invalid(.distinctWindowAggregate))
        }
        var children = [aggregate.expression]
        if let predicate { children.append(predicate) }
        return windowExpression(children, spec: spec) { .aggregateWindow(aggregate.expression, predicate: predicate, spec) }
    }

    /// Forms an aggregate over a named window with an optional FILTER predicate.
    public static func aggregateWindow(_ aggregate: AggregateCall, predicate: Self? = nil, over name: Identifier) -> Self {
        if case .orderedAggregate = aggregate.expression.syntax { return Self(.invalid(.orderedWindowAggregate)) }
        if aggregate.expression.isDistinctAggregate {
            return Self(.invalid(.distinctWindowAggregate))
        }
        var children = [aggregate.expression]
        if let predicate { children.append(predicate) }
        return windowExpression(children, spec: WindowSpec()) { .namedAggregateWindow(aggregate.expression, predicate: predicate, name) }
    }

    private static func windowExpression(_ children: [Expression], spec: WindowSpec, _ syntax: () -> Syntax) -> Self {
        var nodes = 1
        var depth = 1
        for child in children {
            if case .invalid(let error) = child.syntax { return Self(.invalid(error)) }
            guard child.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
            guard child.nodeCount <= SyntaxLimits.maximumNodes - nodes else { return Self(.invalid(.limitExceeded(.nodes))) }
            nodes += child.nodeCount; depth = max(depth, child.depth + 1)
        }
        if let error = spec.diagnostic { return Self(.invalid(error)) }
        guard spec.depth < SyntaxLimits.maximumDepth else { return Self(.invalid(.limitExceeded(.depth))) }
        guard spec.nodeCount <= SyntaxLimits.maximumNodes - nodes else { return Self(.invalid(.limitExceeded(.nodes))) }
        return Self(syntax(), depth: max(depth, spec.depth + 1), nodes: nodes + spec.nodeCount)
    }
    private var isDistinctAggregate: Bool {
        switch syntax {
        case .function(_, _, let distinct), .stringAggregate(_, _, let distinct), .jsonAggregate(_, _, let distinct): distinct
        default: false
        }
    }
    /// Creates the special count(*) expression.
    public static func countAll() -> Self { Self(.countAll) }
    /// Retains a new explicit grouping node.
    public static func grouped(_ value: Self) -> Self { make([value]) { .grouped(value) } }
}
