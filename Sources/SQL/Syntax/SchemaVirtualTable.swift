/// The unicode61 diacritic folding mode, spelled as its documented digit.
public enum FTS5DiacriticRemoval: String, Sendable {
    /// `remove_diacritics 0`: keep diacritics.
    case keep = "0"
    /// `remove_diacritics 1`: the legacy folding mode.
    case legacy = "1"
    /// `remove_diacritics 2`: fold diacritics, including composed forms.
    case complete = "2"
}

/// A built-in FTS5 tokenizer with its documented arguments. Arguments are
/// typed; tokenizer names and argument keys are never caller text.
public indirect enum FTS5Tokenizer: Sendable {
    /// The `unicode61` tokenizer. Character lists must be nonempty and free of NUL.
    case unicode61(removeDiacritics: FTS5DiacriticRemoval? = nil, tokenCharacters: String? = nil, separators: String? = nil)
    /// The `ascii` tokenizer. Character lists must be nonempty and free of NUL.
    case ascii(tokenCharacters: String? = nil, separators: String? = nil)
    /// The `porter` stemmer wrapping a unicode61 or ascii base tokenizer.
    case porter(FTS5Tokenizer)
    /// The `trigram` tokenizer. SQLite decides which flag combinations it accepts.
    case trigram(caseSensitive: Bool? = nil, removeDiacritics: Bool? = nil)
}

/// The documented FTS5 `detail` option values.
public enum FTS5Detail: String, Sendable {
    /// `detail=full`.
    case full
    /// `detail=columns`; phrase and NEAR queries are then a native error.
    case columns
    /// `detail=none`.
    case none
}

/// The FTS5 content mode. Each case carries only the options SQLite documents for it.
public enum FTS5Content: Sendable {
    /// `content='table'` with an optional `content_rowid` column. Both names are
    /// unqualified; SQLite reads the content table in the FTS5 table's schema.
    case external(Identifier, rowid: Identifier? = nil)
    /// `content=''` with optional `contentless_delete` and `contentless_unindexed` flags.
    case contentless(delete: Bool? = nil, unindexedStorage: Bool? = nil)
}

/// One FTS5 column, optionally `UNINDEXED`. Reserved names are a native error.
public struct FTS5Column: Sendable {
    /// The unqualified column name.
    public let name: Identifier
    /// Whether the column is stored but not indexed.
    public let unindexed: Bool

    /// Creates a column declaration without inspecting a database.
    public init(_ name: Identifier, unindexed: Bool = false) {
        self.name = name
        self.unindexed = unindexed
    }
}

/// Typed FTS5 table options, emitted in a fixed documented order. An omitted
/// option keeps SQLite's default. Operational commands remain consumer-owned.
public struct FTS5TableOptions: Sendable {
    /// The `tokenize` option.
    public var tokenizer: FTS5Tokenizer?
    /// The `prefix` option: 1 to 31 lengths, each from 1 through 999, in order.
    public var prefixLengths: [Int]
    /// The `content` mode with its dependent options.
    public var content: FTS5Content?
    /// The `columnsize` flag.
    public var columnSize: Bool?
    /// The `detail` option.
    public var detail: FTS5Detail?
    /// The `locale` flag.
    public var locale: Bool?
    /// The `tokendata` flag.
    public var tokenData: Bool?

    /// Creates options; validation happens when the table is constructed.
    public init(
        tokenizer: FTS5Tokenizer? = nil,
        prefixLengths: [Int] = [],
        content: FTS5Content? = nil,
        columnSize: Bool? = nil,
        detail: FTS5Detail? = nil,
        locale: Bool? = nil,
        tokenData: Bool? = nil
    ) {
        self.tokenizer = tokenizer
        self.prefixLengths = prefixLengths
        self.content = content
        self.columnSize = columnSize
        self.detail = detail
        self.locale = locale
        self.tokenData = tokenData
    }

    /// The number of emitted options.
    var count: Int {
        var count = 0
        if tokenizer != nil { count += 1 }
        if !prefixLengths.isEmpty { count += 1 }
        switch content {
        case .external(_, let rowid): count += rowid == nil ? 1 : 2
        case .contentless(let delete, let unindexed): count += 1 + (delete == nil ? 0 : 1) + (unindexed == nil ? 0 : 1)
        case nil: break
        }
        for flag in [columnSize, locale, tokenData] where flag != nil { count += 1 }
        if detail != nil { count += 1 }
        return count
    }
}

/// One RTree dimension: the columns holding its lower and upper bound.
public struct RTreeDimension: Sendable {
    /// The lower-bound column.
    public let minimum: Identifier
    /// The upper-bound column.
    public let maximum: Identifier

    /// Names the two bound columns of one dimension.
    public init(minimum: Identifier, maximum: Identifier) {
        self.minimum = minimum; self.maximum = maximum
    }
}

/// How an RTree stores coordinates.
public enum RTreeCoordinates: Sendable {
    /// The `rtree` module: 32-bit floating-point bounds, rounded outward.
    case real32
    /// The `rtree_i32` module: 32-bit integer bounds.
    case int32
}

/// A virtual-table module with a typed argument grammar. Only modules whose
/// documented arguments are modelled are admitted; there is no raw module text.
public enum SchemaVirtualTableModule: Sendable {
    /// The FTS5 full-text module.
    case fts5(columns: [FTS5Column], options: FTS5TableOptions = FTS5TableOptions())
    /// The RTree module: an integer id column, one to five dimensions and optional
    /// auxiliary columns (emitted with the `+` prefix SQLite documents). Column
    /// names are single SQL tokens; SQLite applies no type to auxiliary columns.
    case rtree(id: Identifier, dimensions: [RTreeDimension], auxiliary: [Identifier] = [], coordinates: RTreeCoordinates = .real32)
}

/// An immutable CREATE VIRTUAL TABLE statement. Construction never executes SQL,
/// loads a module or probes whether the engine was compiled with it.
public struct SchemaVirtualTable: Sendable {
    /// A one- or two-component table name.
    public let name: QualifiedName
    /// The module and its typed arguments.
    public let module: SchemaVirtualTableModule
    /// Whether SQLite should apply IF NOT EXISTS.
    public let ifNotExists: Bool
    /// The first construction diagnostic, if any.
    public let diagnostic: SQLError?

    private init(error: SQLError) {
        name = QualifiedName(""); module = .fts5(columns: []); ifNotExists = false; diagnostic = error
    }

    private init(name: QualifiedName, module: SchemaVirtualTableModule, ifNotExists: Bool) {
        self.name = name; self.module = module; self.ifNotExists = ifNotExists; diagnostic = nil
    }

    /// Constructs CREATE VIRTUAL TABLE with validated module arguments.
    public init(_ name: QualifiedName, using module: SchemaVirtualTableModule, ifNotExists: Bool = false) {
        guard !name.parts.isEmpty, name.parts.count <= 2 else { self.init(error: .invalidQualification(.schemaObject, components: name.parts.count)); return }
        switch module {
        case .fts5(let columns, let options):
            guard !columns.isEmpty else { self.init(error: .emptyClause(.moduleArguments)); return }
            guard columns.count <= SyntaxLimits.maximumClauseItems - options.count else { self.init(error: .limitExceeded(.clauseItems)); return }
            if let error = Self.validate(options) { self.init(error: error); return }
        case .rtree(_, let dimensions, let auxiliary, _):
            // rtreeInit: 1...5 dimensions (RTREE_MAX_DIMENSIONS); argc <= RTREE_MAX_AUX_COLUMN + 3,
            // so at most 100 columns including the id.
            guard (1...5).contains(dimensions.count), 1 + 2 * dimensions.count + auxiliary.count <= 100 else {
                self.init(error: .invalidRTreeShape); return
            }
        }
        self.init(name: name, module: module, ifNotExists: ifNotExists)
    }

    private static func validate(_ options: FTS5TableOptions) -> SQLError? {
        guard options.prefixLengths.count <= 31,
              options.prefixLengths.allSatisfy({ (1...999).contains($0) }) else { return .invalidFTS5Option }
        if let tokenizer = options.tokenizer { return validate(tokenizer, wrapped: false) }
        return nil
    }

    private static func validate(_ tokenizer: FTS5Tokenizer, wrapped: Bool) -> SQLError? {
        func characters(_ text: String?) -> Bool { text.map { !$0.isEmpty } ?? true }
        switch tokenizer {
        case .unicode61(_, let tokens, let separators), .ascii(let tokens, let separators):
            return characters(tokens) && characters(separators) ? nil : .invalidFTS5Option
        case .porter(let base):
            guard !wrapped else { return .invalidFTS5Option }
            switch base {
            case .unicode61, .ascii: return validate(base, wrapped: true)
            case .porter, .trigram: return .invalidFTS5Option
            }
        case .trigram:
            return wrapped ? .invalidFTS5Option : nil
        }
    }

    /// Emits schema SQL without granting execution authority.
    public func emit(profile: SQLiteProfile = .baseline, limits: SQLLimits = .default) throws(SQLError) -> RenderedSchema {
        var emitter = SQLiteEmitter(profile: profile, limits: limits)
        return try emitter.emit(self)
    }
}
