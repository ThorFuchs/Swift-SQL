/// The unit of a resource budget exceeded during construction or emission.
public enum SQLLimitKind: String, Sendable {
    /// The budget for UTF-8 SQL source bytes.
    case sqlBytes
    /// The budget for logical syntax node visits.
    case nodes
    /// The budget for expression depth, including nested query levels, with root one.
    case depth
    /// The budget for parameter occurrences.
    case bindings
    /// The budget for binding payload bytes.
    case bindingBytes
    /// The budget for items per bounded list.
    case clauseItems
}

/// The statement clause named by a structured diagnostic.
public enum SQLClause: String, Sendable {
    /// The PROJECTION clause.
    case projection
    /// The FROM clause.
    case from
    /// The WHERE clause.
    case `where`
    /// The GROUP BY clause.
    case groupBy
    /// The HAVING clause.
    case having
    /// The WINDOW clause.
    case window
    /// An INSERT column list.
    case insertColumns
    /// An explicit CREATE VIEW column list.
    case viewColumns
    /// A CREATE TABLE column list.
    case tableColumns
    /// The column list of a table-level key constraint.
    case keyColumns
    /// A CREATE INDEX term list.
    case indexTerms
    /// A CREATE VIRTUAL TABLE module argument list.
    case moduleArguments
    /// A RETURNING clause.
    case returning
    /// An UPDATE assignment list.
    case assignments
    /// An INSERT UPSERT clause.
    case upsert
    /// The ORDER BY clause.
    case orderBy
    /// The LIMIT clause.
    case limit
    /// The DISTINCT clause.
    case distinct
    /// The WITH prefix of a change.
    case with
}

/// The qualification role used to validate a compound SQL name.
public enum SQLNameRole: String, Sendable {
    /// A column name with one to three components.
    case column
    /// A table name with one or two components.
    case table
    /// A schema object name with one or two components.
    case schemaObject
}

/// Diagnostics deliberately contain no identifiers, literal values or bind data.
public enum SQLError: Error, Sendable, Equatable, CustomStringConvertible {
    /// A specified construction or emission budget was exceeded.
    case limitExceeded(SQLLimitKind)
    /// A negative limit or a nonpositive expression depth was requested.
    case invalidLimits
    /// An identifier contains a forbidden NUL byte.
    case nulInIdentifier
    /// An explicit text literal contains NUL; use a binding instead.
    case nulInTextLiteral
    /// The number of components is invalid for the named role.
    case invalidQualification(SQLNameRole, components: Int)
    /// A clause that requires at least one item was empty.
    case emptyClause(SQLClause)
    /// A singleton clause was requested more than once.
    case duplicateClause(SQLClause)
    /// A JOIN was supplied without a FROM source.
    case joinWithoutFrom
    /// A compound statement needs another term and this subset forbids term-local ORDER BY or LIMIT.
    case invalidCompoundSelect
    /// A VALUES statement requires at least one nonempty row.
    case emptyValues
    /// VALUES rows must have the same number of columns.
    case mismatchedValuesWidth
    /// WITH requires at least one common table expression.
    case emptyCTEList
    /// An explicit CTE column list cannot be empty.
    case emptyCTEColumns
    /// A WITH main query cannot itself begin with another WITH prefix in this form.
    case invalidWithMain
    /// A join constraint is incompatible with its kind or has empty USING.
    case invalidJoinConstraint
    /// A CASE expression requires at least one WHEN/THEN pair.
    case emptyCase
    /// A row value needs at least two elements.
    case invalidRowArity
    /// Row comparison operands must have equal arity.
    case mismatchedRowArity
    /// An explicitly positional ordering target is out of range.
    case invalidOrderOrdinal
    /// A non-finite Double value was supplied for emission.
    case nonFiniteReal
    /// The expression argument count is outside the F1 signature.
    case invalidFunctionArity(SQLFunction)
    /// The argument count does not match the admitted JSON signature.
    case invalidJSONFunctionArity(JSONFunction)
    /// The argument count does not match the admitted JSON table signature.
    case invalidJSONTableFunctionArity(JSONTableFunction)
    /// An FTS5 auxiliary function has an unsupported argument count.
    case invalidFTS5FunctionArity(FTS5Function)
    /// DISTINCT was requested for an unsupported function or arity.
    case invalidDistinctFunction(SQLFunction)
    /// SQLite forbids DISTINCT in window-function calls.
    case distinctWindowAggregate
    /// Window frame endpoints do not form an admitted SQLite frame.
    case invalidWindowFrame
    /// INSERT column and VALUES row widths differ.
    case mismatchedInsertWidth
    /// RETURNING does not admit a qualified table wildcard.
    case invalidReturningWildcard
    /// SQLite does not admit an UPSERT after DEFAULT VALUES.
    case invalidUpsertSource
    /// A bound parameter cannot be stored in a schema definition.
    case schemaBindingForbidden
    /// A foreign key names a different number of referencing and referenced columns.
    case mismatchedForeignKeyWidth
    /// Aggregate argument ordering cannot be attached to count(*).
    case invalidAggregateOrdering
    /// SQLite does not admit aggregate argument ordering in a window call.
    case orderedWindowAggregate
    /// Caller-supplied scalar function argument bounds are invalid.
    case invalidRegisteredFunctionSignature
    /// A caller-described scalar function received an out-of-range argument count.
    case invalidRegisteredFunctionArity
    /// likelihood requires a nonnegative REAL literal from 0.0 through 1.0.
    case invalidLikelihoodProbability
    /// An FTS5 table option is outside its documented range or tokenizer shape.
    case invalidFTS5Option
    /// The argument count does not match the admitted math function signature.
    case invalidMathFunctionArity(MathFunction)
    /// An RTree table needs one to five dimensions and at most 100 columns.
    case invalidRTreeShape
    /// A feature is not admitted by the selected syntax profile.
    case unsupportedFeature(SQLiteFeature)
    /// The DuckDB rules refuse a form, because DuckDB lacks it or gives it another meaning.
    case unsupportedInDuckDB(DuckDBRestriction)

    /// A data-free human-readable description of the diagnostic.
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
        case .invalidCompoundSelect: "Invalid compound SELECT structure for the admitted profile"
        case .emptyValues: "VALUES requires nonempty rows"
        case .mismatchedValuesWidth: "VALUES rows must have equal width"
        case .emptyCTEList: "WITH requires at least one common table expression"
        case .emptyCTEColumns: "A CTE column list cannot be empty"
        case .invalidWithMain: "A WITH main query cannot begin with another WITH prefix"
        case .invalidJoinConstraint: "JOIN constraint does not match the admitted grammar"
        case .emptyCase: "CASE requires at least one WHEN/THEN pair"
        case .invalidRowArity: "A row value requires at least two elements"
        case .mismatchedRowArity: "Row comparison operands must have equal arity"
        case .invalidOrderOrdinal: "An ORDER BY ordinal must name an output column"
        case .nonFiniteReal: "Non-finite SQL real values require a qualified adapter policy"
        case .invalidFunctionArity(let function): "Invalid argument count for \(function.sqlName)"
        case .invalidJSONFunctionArity(let function): "Invalid argument count for \(function.rawValue)"
        case .invalidJSONTableFunctionArity(let function): "Invalid argument count for \(function.rawValue)"
        case .invalidFTS5FunctionArity(let function): "Invalid argument count for \(function.rawValue)"
        case .invalidDistinctFunction(let function): "DISTINCT is not admitted for \(function.sqlName) in this form"
        case .distinctWindowAggregate: "DISTINCT is not admitted for a window aggregate"
        case .invalidWindowFrame: "Invalid window frame boundaries"
        case .mismatchedInsertWidth: "INSERT column and row widths differ"
        case .invalidReturningWildcard: "RETURNING does not admit a qualified wildcard"
        case .invalidUpsertSource: "UPSERT is not admitted after DEFAULT VALUES"
        case .schemaBindingForbidden: "Bind parameters are not permitted in schema definitions"
        case .mismatchedForeignKeyWidth: "Foreign key column lists differ in width"
        case .invalidAggregateOrdering: "Aggregate ordering is not admitted for count(*)"
        case .orderedWindowAggregate: "Aggregate argument ordering is not admitted in a window call"
        case .invalidRegisteredFunctionSignature: "Invalid registered scalar function argument bounds"
        case .invalidRegisteredFunctionArity: "Invalid argument count for registered scalar function"
        case .invalidLikelihoodProbability: "likelihood requires a REAL probability literal between 0.0 and 1.0"
        case .invalidFTS5Option: "FTS5 table option is outside the admitted grammar"
        case .invalidMathFunctionArity(let function): "Invalid argument count for \(function.rawValue)"
        case .invalidRTreeShape: "An RTree table needs one to five dimensions and at most 100 columns"
        case .unsupportedFeature(let feature): "SQLite profile does not admit \(feature.rawValue)"
        case .unsupportedInDuckDB(let form): "The DuckDB rules do not admit \(form.text)"
        }
    }
}

/// Construction ceilings protect retained recursive syntax and its teardown.
/// Emission limits may be lower. Host code executed by a builder is not sandboxed.
public enum SyntaxLimits {
    /// The hard construction ceiling of 128 expression and nested-query levels.
    public static let maximumDepth = 128
    /// The hard construction ceiling of 100,000 retained logical syntax nodes.
    public static let maximumNodes = 100_000
    /// The hard construction ceiling of 4,096 items per normalized list.
    public static let maximumClauseItems = 4_096
}

/// Configurable emission budgets. Construction ceilings remain independent.
public struct SQLLimits: Sendable {
    /// The maximum UTF-8 SQL source bytes admitted by emission.
    public var sqlBytes: Int
    /// The maximum logical syntax node visits admitted by emission.
    public var nodes: Int
    /// The maximum expression and nested-query depth with root one admitted by emission.
    public var depth: Int
    /// The maximum parameter occurrences admitted by emission.
    public var bindings: Int
    /// The maximum binding payload bytes admitted by emission.
    public var bindingBytes: Int
    /// The maximum items per bounded list admitted by emission.
    public var clauseItems: Int

    /// Creates explicit emission budgets; invalid values diagnose when emitting.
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

    /// The F1 default emission budgets.
    public static let `default` = Self()
}
