/// An ordered SQLite version triple used for syntax admission, not a runtime probe.
public struct SQLiteVersion: Sendable, Equatable, Comparable {
    /// The major version component.
    public let major: Int
    /// The minor version component.
    public let minor: Int
    /// The patch version component.
    public let patch: Int

    /// Creates an explicitly supplied version triple.
    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Compares major, minor and patch components lexicographically.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// A syntax feature admitted by an explicit profile and, where applicable, its version.
public enum SQLiteFeature: String, Sendable {
    /// Explicit NULLS FIRST or NULLS LAST, admitted at SQLite 3.30.0 or later.
    case nullsOrdering
    /// Binary bitwise and shift operators in the explicitly selected F2A profile.
    case binaryBitwise
    /// IS DISTINCT FROM and IS NOT DISTINCT FROM in the F2A profile.
    case distinctComparison
    /// LIKE and NOT LIKE, with optional ESCAPE, in the F2A profile.
    case likeExpression
    /// GLOB and NOT GLOB in the F2A profile.
    case globExpression
    /// TRUE, FALSE and CURRENT_* keyword expressions in the F2A profile.
    case keywordExpressions
    /// Searched and simple CASE expressions in the F2A profile.
    case caseExpression
    /// CAST with a closed F2A type-name vocabulary.
    case castExpression
    /// SQLite JSON extraction operators; actual JSON capability is a runtime question.
    case jsonOperators
    /// The explicitly registered F2A scalar function subset.
    case scalarFunctions
    /// Caller-described scalar function calls; native registration is independent.
    case registeredScalarFunctions
    /// REGEXP and NOT REGEXP syntax; the runtime must provide a matching function.
    case regexpOperators
    /// MATCH and NOT MATCH syntax; native provider and contextual legality are separate.
    case matchOperators
    /// Structured row-value comparisons in the F2A profile.
    case rowComparisons
    /// Structured row IN and NOT IN lists in the F2A profile.
    case rowMembership
    /// Structured row BETWEEN and NOT BETWEEN in the F2A profile.
    case rowBetween
    /// Explicit INDEXED BY and NOT INDEXED on named table sources.
    case tableIndex
    /// Additional explicit outer and natural join keywords in the F2B profile.
    case extendedJoins
    /// Structured scalar and EXISTS subqueries in the F2B profile.
    case expressionSubqueries
    /// Explicitly aliased SELECT and VALUES sources.
    case derivedSources
    /// Top-level compound SELECT terms with explicit set operators.
    case compoundSelect
    /// VALUES queries with structured rows.
    case valuesQuery
    /// Structured WITH and WITH RECURSIVE queries.
    case withSelect
    /// EXPLAIN and EXPLAIN QUERY PLAN before an admitted statement.
    case explain
    /// FILTER clauses on the explicitly admitted aggregate-call role.
    case aggregateFilter
    /// Inline windows for the explicitly admitted analytic functions and aggregates.
    case inlineWindows
    /// Structured explicit frames on inline windows.
    case windowFrames
    /// Named window definitions, references and base-window inheritance.
    case namedWindows
    /// Typed group_concat and string_agg aggregate signatures.
    case stringAggregates
    /// ORDER BY terms inside admitted aggregate calls.
    case aggregateOrdering
    /// Explicitly admitted JSON and JSONB scalar signatures.
    case jsonFunctions
    /// Checked JSON and JSONB aggregate signatures.
    case jsonAggregates
    /// Checked JSON and JSONB table-valued function sources.
    case jsonTableFunctions
    /// Checked FTS5 auxiliary function syntax; native provider availability is separate.
    case fts5Functions
    /// One-query-argument FTS5 table-valued sources.
    case fts5TableQuery
    /// Structured INSERT statements in the F3A profile.
    case insertStatement
    /// Structured UPDATE statements in the F3A profile.
    case updateStatement
    /// Structured DELETE statements in the F3A profile.
    case deleteStatement
    /// A named FROM source on UPDATE.
    case updateFrom
    /// Structured row-value assignments in UPDATE.
    case tupleAssignments
    /// INSERT ON CONFLICT DO NOTHING with an optional column target.
    case upsertDoNothing
    /// INSERT ON CONFLICT DO UPDATE with ordered scalar and tuple assignments.
    case upsertDoUpdate
    /// WITH and WITH RECURSIVE before INSERT, UPDATE and DELETE.
    case withChanges
    /// Structured DROP TABLE, INDEX, VIEW and TRIGGER statements.
    case schemaDrop
    /// Structured CREATE VIEW with a query definition.
    case schemaView
    /// Structured CREATE TABLE AS a query.
    case schemaTableAs
    /// Structured CREATE TABLE with bounded column definitions.
    case schemaCreateTable
    /// Literal DEFAULT values in structured column definitions.
    case schemaColumnDefaults
    /// Named COLLATE clauses in structured column definitions.
    case schemaColumnCollation
    /// Structured column REFERENCES clauses with explicit actions.
    case schemaColumnReferences
    /// Structured named or unnamed column CHECK constraints.
    case schemaColumnChecks
    /// Structured generated columns with explicit storage.
    case schemaGeneratedColumns
    /// Table-level PRIMARY KEY, UNIQUE, CHECK and FOREIGN KEY constraints.
    case schemaTableConstraints
    /// WITHOUT ROWID and STRICT table options.
    case schemaTableOptions
    /// Structured CREATE INDEX with expression terms and an optional predicate.
    case schemaCreateIndex
    /// Structured ALTER TABLE rename, add-column and drop-column operations.
    case schemaAlter
    /// Structured CREATE VIRTUAL TABLE USING fts5 with typed columns and options.
    case schemaVirtualTableFTS5
    /// SQLite-Vector 1.2.0 vector_full_scan and vector_quantize_scan sources.
    case sqliteVectorScan
    /// SQLite's optional math functions.
    case mathFunctions
    /// median, percentile, percentile_cont and percentile_disc aggregates.
    case percentileAggregates
    /// Structured CREATE VIRTUAL TABLE USING rtree or rtree_i32.
    case schemaVirtualTableRTree
}

/// Syntax admission only. This is not a runtime probe, connection, extension
/// receipt or authorization policy. Native preparation is still required.
public struct SQLiteProfile: Sendable {
    /// The version used for syntax checks.
    public let version: SQLiteVersion
    private let f2aEnabled: Bool
    private let f2bEnabled: Bool
    private let f2cEnabled: Bool
    private let f2dEnabled: Bool
    private let f3aEnabled: Bool
    private let f3bEnabled: Bool
    private let f3cEnabled: Bool
    private let sqliteVectorEnabled: Bool
    private let engineExtensionsEnabled: Bool

    /// Creates a syntax profile without inspecting a runtime.
    public init(version: SQLiteVersion) { self.version = version; self.f2aEnabled = false; self.f2bEnabled = false; self.f2cEnabled = false; self.f2dEnabled = false; self.f3aEnabled = false; self.f3bEnabled = false; self.f3cEnabled = false; self.sqliteVectorEnabled = false; self.engineExtensionsEnabled = false }

    private init(version: SQLiteVersion, f2aEnabled: Bool, f2bEnabled: Bool = false, f2cEnabled: Bool = false, f2dEnabled: Bool = false, f3aEnabled: Bool = false, f3bEnabled: Bool = false, f3cEnabled: Bool = false, sqliteVectorEnabled: Bool = false, engineExtensionsEnabled: Bool = false) {
        self.version = version
        self.f2aEnabled = f2aEnabled
        self.f2bEnabled = f2bEnabled
        self.f2cEnabled = f2cEnabled
        self.f2dEnabled = f2dEnabled
        self.f3aEnabled = f3aEnabled
        self.f3bEnabled = f3bEnabled
        self.f3cEnabled = f3cEnabled
        self.sqliteVectorEnabled = sqliteVectorEnabled
        self.engineExtensionsEnabled = engineExtensionsEnabled
    }

    /// The F1 syntax baseline, SQLite 3.54.1.
    public static let baseline = Self(version: SQLiteVersion(3, 54, 1))

    /// The experimental SQLite 3.54.1 F2A subset; no runtime capabilities are inferred.
    public static let f2a = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true)

    /// The experimental F2B subset plus F2A, without a runtime capability claim.
    public static let f2b = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true)

    /// The experimental F2C subset plus F2A/F2B; runtime capabilities are separate.
    public static let f2c = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true)

    /// The experimental SQLite 3.54.1 F2D subset plus prior profiles; native JSON capability is separate.
    public static let f2d = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true)

    /// The experimental F3A subset plus earlier profiles; execution authority remains separate.
    public static let f3a = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true, f3aEnabled: true)

    /// Experimental F3B schema subset plus prior profiles; no execution authority.
    public static let f3b = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true, f3aEnabled: true, f3bEnabled: true)

    /// Experimental F3C virtual-table subset plus prior profiles. Syntax admission
    /// only: whether the engine was built with a module is a separate native check.
    public static let f3c = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true, f3aEnabled: true, f3bEnabled: true, f3cEnabled: true)

    /// The F3C profile plus the optional engine features math functions, percentile
    /// aggregates and RTree tables. Syntax admission only: whether the engine was
    /// compiled with `SQLITE_ENABLE_MATH_FUNCTIONS`, `SQLITE_ENABLE_PERCENTILE` and
    /// `SQLITE_ENABLE_RTREE` is a separate native check.
    public static let engineExtensions = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true, f3aEnabled: true, f3bEnabled: true, f3cEnabled: true, engineExtensionsEnabled: true)

    /// The engine-extension profile plus the SQLite-Vector 1.2.0 scan sources. Syntax
    /// admission only: whether the provider is registered and a column prepared is native state.
    public static let sqliteVector = Self(version: SQLiteVersion(3, 54, 1), f2aEnabled: true, f2bEnabled: true, f2cEnabled: true, f2dEnabled: true, f3aEnabled: true, f3bEnabled: true, f3cEnabled: true, sqliteVectorEnabled: true, engineExtensionsEnabled: true)

    /// Reports syntax admission for the requested feature; this is not runtime detection.
    public func admits(_ feature: SQLiteFeature) -> Bool {
        switch feature {
        case .nullsOrdering: version >= SQLiteVersion(3, 30, 0)
        case .binaryBitwise: f2aEnabled
        case .distinctComparison: f2aEnabled
        case .likeExpression: f2aEnabled
        case .globExpression: f2aEnabled
        case .keywordExpressions: f2aEnabled
        case .caseExpression: f2aEnabled
        case .castExpression: f2aEnabled
        case .jsonOperators: f2aEnabled
        case .scalarFunctions: f2aEnabled
        case .registeredScalarFunctions: f2aEnabled
        case .regexpOperators: f2aEnabled
        case .matchOperators: f2aEnabled
        case .rowComparisons: f2aEnabled
        case .rowMembership: f2aEnabled
        case .rowBetween: f2aEnabled
        case .tableIndex: f2bEnabled
        case .extendedJoins: f2bEnabled
        case .expressionSubqueries: f2bEnabled
        case .derivedSources: f2bEnabled
        case .compoundSelect: f2bEnabled
        case .valuesQuery: f2bEnabled
        case .withSelect: f2bEnabled
        case .explain: f2bEnabled
        case .aggregateFilter: f2cEnabled
        case .inlineWindows: f2cEnabled
        case .windowFrames: f2cEnabled
        case .namedWindows: f2cEnabled
        case .stringAggregates: f2cEnabled
        case .aggregateOrdering: f2cEnabled
        case .jsonFunctions: f2dEnabled
        case .jsonAggregates: f2dEnabled
        case .jsonTableFunctions: f2dEnabled
        case .fts5Functions: f2dEnabled
        case .fts5TableQuery: f2dEnabled
        case .insertStatement: f3aEnabled
        case .updateStatement: f3aEnabled
        case .deleteStatement: f3aEnabled
        case .updateFrom: f3aEnabled
        case .tupleAssignments: f3aEnabled
        case .upsertDoNothing: f3aEnabled
        case .upsertDoUpdate: f3aEnabled
        case .withChanges: f3aEnabled
        case .schemaDrop: f3bEnabled
        case .schemaView: f3bEnabled
        case .schemaTableAs: f3bEnabled
        case .schemaCreateTable: f3bEnabled
        case .schemaColumnDefaults: f3bEnabled
        case .schemaColumnCollation: f3bEnabled
        case .schemaColumnReferences: f3bEnabled
        case .schemaColumnChecks: f3bEnabled
        case .schemaGeneratedColumns: f3bEnabled
        case .schemaTableConstraints: f3bEnabled
        case .schemaTableOptions: f3bEnabled
        case .schemaCreateIndex: f3bEnabled
        case .schemaAlter: f3bEnabled
        case .schemaVirtualTableFTS5: f3cEnabled
        case .sqliteVectorScan: sqliteVectorEnabled
        case .mathFunctions: engineExtensionsEnabled
        case .percentileAggregates: engineExtensionsEnabled
        case .schemaVirtualTableRTree: engineExtensionsEnabled
        }
    }
}
