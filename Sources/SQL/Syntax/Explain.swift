/// What SQLite reports about a statement it doesn't run.
public enum ExplainMode: String, Sendable {
    /// The query plan, for example which index SQLite would use.
    case queryPlan = "EXPLAIN QUERY PLAN"
    /// The program of virtual machine instructions.
    case program = "EXPLAIN"
}

/// A statement that ``Explain`` can wrap.
public indirect enum ExplainedStatement: Sendable {
    /// A structured query.
    case query(Query)
    /// A structured INSERT.
    case insert(Insert)
    /// A structured UPDATE.
    case update(Update)
    /// A structured DELETE.
    case delete(Delete)

    var diagnostic: SQLError? {
        switch self {
        case .query(let query): query.diagnostic
        case .insert(let statement): statement.diagnostic
        case .update(let statement): statement.diagnostic
        case .delete(let statement): statement.diagnostic
        }
    }
}

/// An immutable EXPLAIN or EXPLAIN QUERY PLAN statement.
///
/// SQLite compiles the inner statement but doesn't run it, so explaining a change
/// leaves the data as it is. The result is a query. Its rows are meant for
/// people: SQLite can change their format in every version.
public struct Explain: Sendable {
    /// The wrapped statement, with its own bindings.
    public let statement: ExplainedStatement
    /// Whether SQLite reports the plan or the program.
    public let mode: ExplainMode
    /// The first construction diagnostic of the wrapped statement, if any.
    public var diagnostic: SQLError? { statement.diagnostic }

    /// Wraps a statement without inspecting a database.
    public init(_ statement: ExplainedStatement, _ mode: ExplainMode = .queryPlan) {
        self.statement = statement; self.mode = mode
    }

    /// Emits the prefix and the unchanged statement, with separate ordered bindings.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSQL {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
