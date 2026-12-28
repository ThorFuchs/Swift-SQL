/// SQL bytes and ordered occurrence bindings. Values are never interpolated.
public struct RenderedSQL: Sendable, Equatable {
    /// The emitted SQL source without a terminating semicolon.
    public let sql: String
    /// The exact value sequence in parameter occurrence order.
    public let bindings: [SQLValue]

    /// Tests exact UTF-8 SQL and ordered representation values.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sql.utf8.elementsEqual(rhs.sql.utf8) && lhs.bindings == rhs.bindings
    }
}

/// Emitted mutation SQL and separate bindings; it carries no execution authority.
/// This distinct type is not accepted by the SELECT query adapter automatically.
public struct RenderedMutation: Sendable, Equatable {
    /// The emitted SQL source without a terminating semicolon.
    public let sql: String
    /// The exact value sequence in parameter occurrence order.
    public let bindings: [SQLValue]

    /// Tests exact UTF-8 SQL and ordered representation values.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sql.utf8.elementsEqual(rhs.sql.utf8) && lhs.bindings == rhs.bindings
    }
}

/// Emitted schema SQL and separate bindings; it carries no execution authority.
/// This distinct type is not accepted by the SELECT query adapter automatically.
public struct RenderedSchema: Sendable, Equatable {
    /// The emitted SQL source without a terminating semicolon.
    public let sql: String
    /// The ordered bindings; schema DROP emits no bindings.
    public let bindings: [SQLValue]
}

struct SQLiteEmitter {
    let profile: SQLiteProfile
    /// DuckDB queries use the same plans. ``DuckDBRestriction`` decides what they admit.
    private let duckDB: Bool
    let limits: SQLLimits
    private var bytes: [UInt8] = []
    private var bindings: [SQLValue] = []
    private var nodes = 0
    private var bindingBytes = 0
    private var schemaDefinition = false
    private var pending: [Step] = []
    private var planStart = 0
    private var planFailed = false
    private var failure: SQLError?
    private var directLevels = 0
    /// Shallow statements skip the heap. The rest of the call stack stays the caller's.
    private static let maximumDirectLevels = 3

    init(profile: SQLiteProfile, limits: SQLLimits) {
        self.profile = profile
        self.duckDB = false
        self.limits = limits
    }

    init(profile: DuckDBProfile, limits: SQLLimits) {
        self.profile = .sqliteVector
        self.duckDB = true
        self.limits = limits
    }

    mutating func emitDuckDB(_ query: Query) throws(SQLError) -> RenderedDuckDBSQL {
        try validateLimits()
        try queryBody(query, expressionDepth: 1)
        return RenderedDuckDBSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: Select) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        try select(statement, expressionDepth: 1)
        return RenderedSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: Explain) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.explain) else { throw .unsupportedFeature(.explain) }
        try visit(); try write(statement.mode.rawValue); try write(" ")
        // The statement appends to the same buffers and budgets.
        switch statement.statement {
        case .query(let query): try queryBody(query, expressionDepth: 1)
        case .insert(let insert): _ = try emit(insert)
        case .update(let update): _ = try emit(update)
        case .delete(let delete): _ = try emit(delete)
        }
        return RenderedSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaDrop) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaDrop) else { throw .unsupportedFeature(.schemaDrop) }
        try visit(); try write("DROP "); try write(statement.kind.rawValue); try write(" ")
        if statement.ifExists { try write("IF EXISTS ") }
        try visit(); try qualified(statement.name, role: .schemaObject)
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaView) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaView) else { throw .unsupportedFeature(.schemaView) }
        try visit(); try write(statement.temporary ? "CREATE TEMP VIEW " : "CREATE VIEW ")
        if statement.ifNotExists { try write("IF NOT EXISTS ") }
        try visit(); try qualified(statement.name, role: .schemaObject)
        if let columns = statement.columns {
            try listSize(columns.count); try write(" (")
            for (index, column) in columns.enumerated() {
                if index != 0 { try write(", ") }
                try identifier(column)
            }
            try write(")")
        }
        guard let query = statement.query else { throw .emptyClause(.projection) }
        schemaDefinition = true
        try write(" AS "); try queryBody(query, expressionDepth: 1)
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaTableAs) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaTableAs) else { throw .unsupportedFeature(.schemaTableAs) }
        try visit(); try write(statement.temporary ? "CREATE TEMP TABLE " : "CREATE TABLE ")
        if statement.ifNotExists { try write("IF NOT EXISTS ") }
        try visit(); try qualified(statement.name, role: .schemaObject)
        guard let query = statement.query else { throw .emptyClause(.projection) }
        try write(" AS "); try queryBody(query, expressionDepth: 1)
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaTable) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaCreateTable) else { throw .unsupportedFeature(.schemaCreateTable) }
        try visit(); try write(statement.temporary ? "CREATE TEMP TABLE " : "CREATE TABLE ")
        if statement.ifNotExists { try write("IF NOT EXISTS ") }
        try visit(); try qualified(statement.name, role: .schemaObject)
        schemaDefinition = true
        try listSize(statement.columns.count); try write(" (")
        for (index, column) in statement.columns.enumerated() {
            if index != 0 { try write(", ") }
            try columnDefinition(column)
        }
        if !statement.constraints.isEmpty {
            guard profile.admits(.schemaTableConstraints) else { throw .unsupportedFeature(.schemaTableConstraints) }
            try listSize(statement.constraints.count)
            for constraint in statement.constraints { try write(", "); try tableConstraint(constraint) }
        }
        try write(")")
        if statement.withoutRowID || statement.strict {
            guard profile.admits(.schemaTableOptions) else { throw .unsupportedFeature(.schemaTableOptions) }
            if statement.withoutRowID { try visit(); try write(" WITHOUT ROWID") }
            if statement.strict { try visit(); try write(statement.withoutRowID ? ", STRICT" : " STRICT") }
        }
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    private mutating func columnDefinition(_ column: SchemaColumn) throws(SQLError) {
        try visit(); try identifier(column.name)
        if let type = column.type { try write(" "); try write(type.rawValue) }
        var clauseCount = column.constraints.count
        if column.defaultValue != nil { clauseCount += 1 }
        if column.collation != nil { clauseCount += 1 }
        if column.reference != nil { clauseCount += 1 }
        if column.check != nil { clauseCount += 1 }
        if column.generated != nil { clauseCount += 1 }
        try listSize(clauseCount)
        if let defaultValue = column.defaultValue {
            guard profile.admits(.schemaColumnDefaults) else { throw .unsupportedFeature(.schemaColumnDefaults) }
            try visit(); try write(" DEFAULT ")
            switch defaultValue {
            case .literal(let value): try literal(value)
            case .expression(let value): try write("("); try expression(value, depth: 1); try write(")")
            }
        }
        if let collation = column.collation {
            guard profile.admits(.schemaColumnCollation) else { throw .unsupportedFeature(.schemaColumnCollation) }
            try visit(); try write(" COLLATE "); try identifier(collation)
        }
        if let reference = column.reference {
            guard profile.admits(.schemaColumnReferences) else { throw .unsupportedFeature(.schemaColumnReferences) }
            try visit(); try write(" REFERENCES "); try identifier(reference.table)
            if let target = reference.column { try write(" ("); try identifier(target); try write(")") }
            if let action = reference.onDelete { try visit(); try write(" ON DELETE "); try write(action.rawValue) }
            if let action = reference.onUpdate { try visit(); try write(" ON UPDATE "); try write(action.rawValue) }
        }
        if let check = column.check {
            guard profile.admits(.schemaColumnChecks) else { throw .unsupportedFeature(.schemaColumnChecks) }
            try visit()
            if let name = check.name { try write(" CONSTRAINT "); try identifier(name) }
            try write(" CHECK ("); try expression(check.condition, depth: 1); try write(")")
        }
        if let generated = column.generated {
            guard profile.admits(.schemaGeneratedColumns) else { throw .unsupportedFeature(.schemaGeneratedColumns) }
            try visit(); try write(" GENERATED ALWAYS AS ("); try expression(generated.expression, depth: 1)
            try write(") "); try write(generated.storage.rawValue)
        }
        for constraint in column.constraints {
            try visit(); try write(" "); try write(constraint.rawValue)
        }
    }

    private mutating func tableConstraint(_ constraint: SchemaTableConstraint) throws(SQLError) {
        try visit()
        switch constraint {
        case .primaryKey(let columns, let name):
            try constraintName(name); try write("PRIMARY KEY ("); try keyColumns(columns); try write(")")
        case .unique(let columns, let name):
            try constraintName(name); try write("UNIQUE ("); try keyColumns(columns); try write(")")
        case .check(let check):
            try constraintName(check.name); try write("CHECK ("); try expression(check.condition, depth: 1); try write(")")
        case .foreignKey(let key, let name):
            try constraintName(name); try write("FOREIGN KEY ("); try identifiers(key.columns)
            try write(") REFERENCES "); try identifier(key.table)
            if let referenced = key.referencedColumns { try write(" ("); try identifiers(referenced); try write(")") }
            if let action = key.onDelete { try visit(); try write(" ON DELETE "); try write(action.rawValue) }
            if let action = key.onUpdate { try visit(); try write(" ON UPDATE "); try write(action.rawValue) }
            if key.initiallyDeferred { try visit(); try write(" DEFERRABLE INITIALLY DEFERRED") }
        }
    }

    private mutating func constraintName(_ name: Identifier?) throws(SQLError) {
        if let name { try write("CONSTRAINT "); try identifier(name); try write(" ") }
    }

    private mutating func keyColumns(_ columns: [SchemaKeyColumn]) throws(SQLError) {
        try listSize(columns.count)
        for (index, column) in columns.enumerated() {
            if index != 0 { try write(", ") }
            try visit(); try identifier(column.name)
            if let collation = column.collation { try write(" COLLATE "); try identifier(collation) }
            if let direction = column.direction { try write(" "); try write(direction.rawValue) }
        }
    }

    private mutating func identifiers(_ names: [Identifier]) throws(SQLError) {
        try listSize(names.count)
        for (index, name) in names.enumerated() {
            if index != 0 { try write(", ") }
            try visit(); try identifier(name)
        }
    }

    mutating func emit(_ statement: SchemaIndex) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaCreateIndex) else { throw .unsupportedFeature(.schemaCreateIndex) }
        try visit(); try write(statement.unique ? "CREATE UNIQUE INDEX " : "CREATE INDEX ")
        if statement.ifNotExists { try write("IF NOT EXISTS ") }
        try visit(); try qualified(statement.name, role: .schemaObject)
        try write(" ON "); try visit(); try identifier(statement.table)
        try listSize(statement.terms.count); try write(" (")
        schemaDefinition = true
        for (index, term) in statement.terms.enumerated() {
            if index != 0 { try write(", ") }
            try visit(); try expression(term.expression, depth: 1)
            if let collation = term.collation { try write(" COLLATE "); try identifier(collation) }
            if let direction = term.direction { try write(" "); try write(direction.rawValue) }
        }
        try write(")")
        if let predicate = statement.predicate {
            try write(" WHERE "); try visit(); try expression(predicate.condition, depth: 1)
        }
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaAlter) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.schemaAlter) else { throw .unsupportedFeature(.schemaAlter) }
        try visit(); try write("ALTER TABLE "); try visit(); try qualified(statement.table, role: .schemaObject)
        try visit()
        switch statement.operation {
        case .renameTable(let name):
            try write(" RENAME TO "); try identifier(name)
        case .renameColumn(let old, let new):
            try write(" RENAME COLUMN "); try identifier(old); try write(" TO "); try identifier(new)
        case .dropColumn(let name):
            try write(" DROP COLUMN "); try identifier(name)
        case .addColumn(let column):
            schemaDefinition = true
            try write(" ADD COLUMN "); try columnDefinition(column)
        }
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: SchemaVirtualTable) throws(SQLError) -> RenderedSchema {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        switch statement.module {
        case .fts5(let columns, let options):
            guard profile.admits(.schemaVirtualTableFTS5) else { throw .unsupportedFeature(.schemaVirtualTableFTS5) }
            try visit(); try write("CREATE VIRTUAL TABLE ")
            if statement.ifNotExists { try write("IF NOT EXISTS ") }
            try visit(); try qualified(statement.name, role: .schemaObject)
            try listSize(columns.count + options.count); try write(" USING fts5(")
            for (index, column) in columns.enumerated() {
                if index != 0 { try write(", ") }
                try visit(); try identifier(column.name)
                if column.unindexed { try write(" UNINDEXED") }
            }
            try fts5Options(options)
            try write(")")
        case .rtree(let id, let dimensions, let auxiliary, let coordinates):
            guard profile.admits(.schemaVirtualTableRTree) else { throw .unsupportedFeature(.schemaVirtualTableRTree) }
            try visit(); try write("CREATE VIRTUAL TABLE ")
            if statement.ifNotExists { try write("IF NOT EXISTS ") }
            try visit(); try qualified(statement.name, role: .schemaObject)
            try listSize(1 + 2 * dimensions.count + auxiliary.count)
            try write(coordinates == .int32 ? " USING rtree_i32(" : " USING rtree(")
            try visit(); try identifier(id)
            for dimension in dimensions {
                try write(", "); try visit(); try identifier(dimension.minimum)
                try write(", "); try visit(); try identifier(dimension.maximum)
            }
            for column in auxiliary {
                try write(", +"); try visit(); try identifier(column)
            }
            try write(")")
        }
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    /// Options are keyword = value pairs. Keys are fixed vocabulary; text values
    /// are single-quoted and FTS5 dequotes them. No option carries a binding.
    private mutating func fts5Options(_ options: FTS5TableOptions) throws(SQLError) {
        func flag(_ value: Bool) -> String { value ? "1" : "0" }
        if let tokenizer = options.tokenizer {
            try visit(); try write(", tokenize = ")
            var budget = limits.sqlBytes - bytes.count
            let spec = try fts5Tokenizer(tokenizer, budget: &budget)
            try quoted(spec, quote: 39, nulError: .nulInTextLiteral)
        }
        if !options.prefixLengths.isEmpty {
            try visit(); try write(", prefix = '")
            for (index, length) in options.prefixLengths.enumerated() {
                if index != 0 { try write(" ") }
                try write(String(length))
            }
            try write("'")
        }
        switch options.content {
        case .external(let table, let rowid):
            try visit(); try write(", content = "); try quoted(table.rawValue, quote: 39, nulError: .nulInIdentifier)
            if let rowid {
                try visit(); try write(", content_rowid = "); try quoted(rowid.rawValue, quote: 39, nulError: .nulInIdentifier)
            }
        case .contentless(let delete, let unindexed):
            try visit(); try write(", content = ''")
            if let delete { try visit(); try write(", contentless_delete = "); try write(flag(delete)) }
            if let unindexed { try visit(); try write(", contentless_unindexed = "); try write(flag(unindexed)) }
        case nil: break
        }
        if let columnSize = options.columnSize { try visit(); try write(", columnsize = "); try write(flag(columnSize)) }
        if let detail = options.detail { try visit(); try write(", detail = "); try write(detail.rawValue) }
        if let locale = options.locale { try visit(); try write(", locale = "); try write(flag(locale)) }
        if let tokenData = options.tokenData { try visit(); try write(", tokendata = "); try write(flag(tokenData)) }
    }

    /// Builds the tokenizer argument list. Character-list arguments are FTS5
    /// literals inside the option string; the size is checked before growth.
    private func fts5Tokenizer(_ tokenizer: FTS5Tokenizer, budget: inout Int) throws(SQLError) -> String {
        func append(_ text: String, to spec: inout String, budget: inout Int) throws(SQLError) {
            guard text.utf8.count <= budget else { throw .limitExceeded(.sqlBytes) }
            budget -= text.utf8.count
            spec += text
        }
        func characters(_ key: String, _ value: String?, to spec: inout String, budget: inout Int) throws(SQLError) {
            guard let value else { return }
            var size = key.utf8.count + 3
            for byte in value.utf8 {
                if byte == 0 { throw .nulInTextLiteral }
                size += byte == 39 ? 2 : 1
                guard size <= budget else { throw .limitExceeded(.sqlBytes) }
            }
            try append(" " + key + " '", to: &spec, budget: &budget)
            var literal = ""
            for scalar in value.unicodeScalars {
                literal.unicodeScalars.append(scalar)
                if scalar == "'" { literal.unicodeScalars.append(scalar) }
            }
            try append(literal + "'", to: &spec, budget: &budget)
        }
        var spec = ""
        switch tokenizer {
        case .unicode61(let removeDiacritics, let tokens, let separators):
            try append("unicode61", to: &spec, budget: &budget)
            if let removeDiacritics { try append(" remove_diacritics " + removeDiacritics.rawValue, to: &spec, budget: &budget) }
            try characters("tokenchars", tokens, to: &spec, budget: &budget)
            try characters("separators", separators, to: &spec, budget: &budget)
        case .ascii(let tokens, let separators):
            try append("ascii", to: &spec, budget: &budget)
            try characters("tokenchars", tokens, to: &spec, budget: &budget)
            try characters("separators", separators, to: &spec, budget: &budget)
        case .porter(let base):
            try append("porter ", to: &spec, budget: &budget)
            spec += try fts5Tokenizer(base, budget: &budget)  // already charged
        case .trigram(let caseSensitive, let removeDiacritics):
            try append("trigram", to: &spec, budget: &budget)
            if let caseSensitive { try append(" case_sensitive " + (caseSensitive ? "1" : "0"), to: &spec, budget: &budget) }
            if let removeDiacritics { try append(" remove_diacritics " + (removeDiacritics ? "1" : "0"), to: &spec, budget: &budget) }
        }
        return spec
    }

    mutating func emit(_ statement: Insert) throws(SQLError) -> RenderedMutation {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.insertStatement) else { throw .unsupportedFeature(.insertStatement) }
        try prefix(statement.withPrefix); try visit(); try write("INSERT ")
        if let conflict = statement.conflict { try write("OR "); try write(conflict.rawValue); try write(" ") }
        try write("INTO "); try visit(); try qualified(statement.table, role: .table)
        if let columns = statement.columns {
            try listSize(columns.count); try write(" (")
            for (index, column) in columns.enumerated() {
                if index != 0 { try write(", ") }
                try identifier(column)
            }
            try write(")")
        }
        switch statement.source {
        case .defaultValues: try write(" DEFAULT VALUES")
        case .values(let values): try write(" "); try valuesQuery(values, expressionDepth: 1)
        case .query(let query): try write(" "); try queryBody(query, expressionDepth: 1)
        }
        if let upsert = statement.upsertDoNothing {
            guard profile.admits(.upsertDoNothing) else { throw .unsupportedFeature(.upsertDoNothing) }
            try visit(); try write(" ON CONFLICT")
            if let target = upsert.target {
                try listSize(target.count); try write(" (")
                for (index, column) in target.enumerated() {
                    if index != 0 { try write(", ") }
                    try identifier(column)
                }
                try write(")")
            }
            try write(" DO NOTHING")
        }
        if let upsert = statement.upsertDoUpdate {
            guard profile.admits(.upsertDoUpdate) else { throw .unsupportedFeature(.upsertDoUpdate) }
            try visit(); try write(" ON CONFLICT")
            if let target = upsert.target {
                try listSize(target.count); try write(" (")
                for (index, column) in target.enumerated() {
                    if index != 0 { try write(", ") }
                    try identifier(column)
                }
                try write(")")
            }
            try listSize(upsert.assignmentContributions.count); try write(" DO UPDATE SET ")
            for (index, contribution) in upsert.assignmentContributions.enumerated() {
                if index != 0 { try write(", ") }
                try visit()
                switch contribution {
                case .column(let assignment):
                    try identifier(assignment.column); try write(" = "); try expression(assignment.value, depth: 1)
                case .tuple(let assignment):
                    guard profile.admits(.tupleAssignments) else { throw .unsupportedFeature(.tupleAssignments) }
                    try listSize(assignment.columns.count); try write("(")
                    for (columnIndex, column) in assignment.columns.enumerated() {
                        if columnIndex != 0 { try write(", ") }
                        try identifier(column)
                    }
                    try write(") = "); try row(assignment.row, depth: 1)
                case .queryTuple(let assignment):
                    guard profile.admits(.tupleAssignments) else { throw .unsupportedFeature(.tupleAssignments) }
                    guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
                    guard limits.depth > 1 else { throw .limitExceeded(.depth) }
                    try listSize(assignment.columns.count); try write("(")
                    for (columnIndex, column) in assignment.columns.enumerated() {
                        if columnIndex != 0 { try write(", ") }
                        try identifier(column)
                    }
                    guard let query = assignment.query else { throw .emptyClause(.assignments) }
                    try write(") = ("); try queryBody(query, expressionDepth: 2); try write(")")
                }
            }
            if let predicate = upsert.predicate { try write(" WHERE "); try expression(predicate, depth: 1) }
        }
        try returning(statement.returningItems)
        return RenderedMutation(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: Update) throws(SQLError) -> RenderedMutation {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.updateStatement) else { throw .unsupportedFeature(.updateStatement) }
        try prefix(statement.withPrefix); try visit(); try write("UPDATE ")
        if let conflict = statement.conflict { try write("OR "); try write(conflict.rawValue); try write(" ") }
        try visit(); try qualified(statement.table, role: .table)
        if let alias = statement.alias { try write(" AS "); try identifier(alias) }
        try listSize(statement.assignmentContributions.count); try write(" SET ")
        for (index, contribution) in statement.assignmentContributions.enumerated() {
            if index != 0 { try write(", ") }
            try visit()
            switch contribution {
            case .column(let assignment):
                try identifier(assignment.column); try write(" = "); try expression(assignment.value, depth: 1)
            case .tuple(let assignment):
                guard profile.admits(.tupleAssignments) else { throw .unsupportedFeature(.tupleAssignments) }
                try listSize(assignment.columns.count); try write("(")
                for (columnIndex, column) in assignment.columns.enumerated() {
                    if columnIndex != 0 { try write(", ") }
                    try identifier(column)
                }
                try write(") = "); try row(assignment.row, depth: 1)
            case .queryTuple(let assignment):
                guard profile.admits(.tupleAssignments) else { throw .unsupportedFeature(.tupleAssignments) }
                guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
                guard limits.depth > 1 else { throw .limitExceeded(.depth) }
                try listSize(assignment.columns.count); try write("(")
                for (columnIndex, column) in assignment.columns.enumerated() {
                    if columnIndex != 0 { try write(", ") }
                    try identifier(column)
                }
                guard let query = assignment.query else { throw .emptyClause(.assignments) }
                try write(") = ("); try queryBody(query, expressionDepth: 2); try write(")")
            }
        }
        if let source = statement.source {
            guard profile.admits(.updateFrom) else { throw .unsupportedFeature(.updateFrom) }
            try write(" FROM "); try table(source)
        }
        if let predicate = statement.predicate { try write(" WHERE "); try expression(predicate, depth: 1) }
        try returning(statement.returningItems)
        return RenderedMutation(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: Delete) throws(SQLError) -> RenderedMutation {
        try validateLimits()
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.deleteStatement) else { throw .unsupportedFeature(.deleteStatement) }
        try prefix(statement.withPrefix); try visit(); try write("DELETE FROM "); try visit(); try qualified(statement.table, role: .table)
        if let alias = statement.alias { try write(" AS "); try identifier(alias) }
        if let predicate = statement.predicate { try write(" WHERE "); try expression(predicate, depth: 1) }
        try returning(statement.returningItems)
        return RenderedMutation(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    private mutating func prefix(_ prefix: WithPrefix?) throws(SQLError) {
        guard let prefix else { return }
        guard profile.admits(.withChanges) else { throw .unsupportedFeature(.withChanges) }
        try run(.prefix(prefix))
    }

    private mutating func returning(_ items: [Selection]?) throws(SQLError) {
        if let items {
            try listSize(items.count); try write(" RETURNING ")
            for (index, item) in items.enumerated() {
                if index != 0 { try write(", ") }
                try visit()
                switch item {
                case .wildcard: try write("*")
                case .expression(let value, let alias):
                    try expression(value, depth: 1)
                    if let alias { try write(" AS "); try identifier(alias) }
                }
            }
        }
    }

    mutating func emit(_ compound: CompoundSelect) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        try compoundQuery(compound, expressionDepth: 1)
        return RenderedSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ values: ValuesQuery) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        try valuesQuery(values, expressionDepth: 1)
        return RenderedSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    mutating func emit(_ statement: WithSelect) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        try withQuery(statement, expressionDepth: 1)
        return RenderedSQL(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
    }

    private func validateLimits() throws(SQLError) {
        guard limits.sqlBytes >= 0, limits.nodes >= 0, limits.depth > 0,
              limits.bindings >= 0, limits.bindingBytes >= 0, limits.clauseItems >= 0 else {
            throw .invalidLimits
        }
    }

    // MARK: Steps

    /// One unit of nested output. Queries and expressions are planned one level at a
    /// time. Beyond a few levels they wait in `pending`, on the heap, because worker
    /// threads on Apple platforms have a call stack of only 512 KiB.
    private enum Step {
        case write(String), visit, fail(SQLError)
        case identifier(Identifier), nameArgument(String), qualified(QualifiedName, SQLNameRole)
        case bind(SQLValue), literal(SQLValue)
        case expression(Expression, Int), row(RowValue, Int), query(Query, Int)
        indirect case table(TableReference), window(WindowSpec, Int)
        indirect case select(Select, Int), sources(Select, Int), compound(CompoundSelect, Int), with(WithSelect, Int), values(ValuesQuery, Int)
        indirect case prefix(WithPrefix)
    }

    /// Runs `step` and everything it plans, in source order. The first error wins.
    private mutating func run(_ step: Step) throws(SQLError) {
        pending = [step]
        while failure == nil, let next = pending.popLast() {
            planStart = pending.count
            planFailed = false
            perform(next)
            if pending.count - planStart > 1 { pending[planStart...].reverse() }
        }
        if let failure { throw failure }
    }

    /// Plans one level of nested output, or writes a leaf.
    private mutating func perform(_ step: Step) {
        switch step {
        case .expression(let value, let depth): plan(value, depth: depth)
        case .row(let value, let depth): plan(value, depth: depth)
        case .query(let query, let depth): plan(query, expressionDepth: depth)
        case .window(let spec, let depth): plan(spec, depth: depth)
        case .select(let statement, let depth): plan(statement, expressionDepth: depth)
        case .sources(let statement, let depth): planSources(statement, expressionDepth: depth)
        case .compound(let statement, let depth): plan(statement, expressionDepth: depth)
        case .with(let statement, let depth): plan(statement, expressionDepth: depth)
        case .values(let values, let depth): plan(values, expressionDepth: depth)
        case .prefix(let prefix): planPrefix(prefix.ctes, recursive: prefix.recursive, expressionDepth: 1)
        default: do throws(SQLError) { try leaf(step) } catch { failure = error }
        }
    }

    /// Performs `step` now if nothing planned before it is waiting, and for nested output
    /// only while few levels are active; otherwise adds it after the steps this plan
    /// already holds. Nothing follows a failure.
    private mutating func then(_ step: Step) {
        guard failure == nil, !planFailed else { return }
        if pending.count == planStart {
            switch step {
            case .expression, .row, .query, .window, .select, .sources, .compound, .with, .values:
                if directLevels < Self.maximumDirectLevels {
                    directLevels += 1
                    perform(step)
                    directLevels -= 1
                    return
                }
            default:
                do throws(SQLError) { try leaf(step) } catch { failure = error }
                return
            }
        }
        if case .fail = step { planFailed = true }
        pending.append(step)
    }

    private mutating func leaf(_ step: Step) throws(SQLError) {
        switch step {
        case .write(let text): try write(text)
        case .visit: try visit()
        case .fail(let error): throw error
        case .identifier(let name): try identifier(name)
        case .nameArgument(let name): try quoted(name, quote: 39, nulError: .nulInIdentifier)
        case .qualified(let name, let role): try qualified(name, role: role)
        case .table(let reference): try table(reference)
        case .bind(let value): try bind(value)
        case .literal(let value): try literal(value)
        case .expression, .row, .query, .window, .select, .sources, .compound, .with, .values, .prefix:
            preconditionFailure("nested output is planned, not written")
        }
    }

    private mutating func select(_ statement: Select, expressionDepth: Int) throws(SQLError) {
        try run(.select(statement, expressionDepth))
    }

    private mutating func compoundQuery(_ compound: CompoundSelect, expressionDepth: Int) throws(SQLError) {
        try run(.compound(compound, expressionDepth))
    }

    private mutating func withQuery(_ statement: WithSelect, expressionDepth: Int) throws(SQLError) {
        try run(.with(statement, expressionDepth))
    }

    private mutating func valuesQuery(_ values: ValuesQuery, expressionDepth: Int) throws(SQLError) {
        try run(.values(values, expressionDepth))
    }

    private mutating func queryBody(_ query: Query, expressionDepth: Int) throws(SQLError) {
        try run(.query(query, expressionDepth))
    }

    private mutating func expression(_ value: Expression, depth: Int) throws(SQLError) {
        try run(.expression(value, depth))
    }

    private mutating func row(_ value: RowValue, depth: Int) throws(SQLError) {
        try run(.row(value, depth))
    }

    // MARK: Plans. They hand everything to `then`; a check that fails hands over its error as the last step.

    private mutating func plan(_ statement: Select, expressionDepth: Int) {
        if let error = statement.diagnostic { return then(.fail(error)) }
        then(.visit)
        guard !statement.projection.isEmpty else { return then(.fail(.emptyClause(.projection))) }
        planListSize(statement.projection.count)
        then(.write(statement.isDistinct ? "SELECT DISTINCT " : "SELECT "))
        for (index, item) in statement.projection.enumerated() {
            if index != 0 { then(.write(", ")) }
            then(.visit)
            switch item {
            case .expression(let value, let alias):
                then(.expression(value, expressionDepth))
                if let alias { then(.write(" AS ")); then(.identifier(alias)) }
            case .wildcard(let table):
                if let table { then(.identifier(table)); then(.write(".")) }
                then(.write("*"))
            }
        }
        if statement.source != nil || statement.derivedSource != nil {
            then(.write(" FROM ")); planSources(statement, expressionDepth: expressionDepth)
        } else if !statement.joinContributions.isEmpty {
            return then(.fail(.joinWithoutFrom))
        }
        if let predicate = statement.predicate { then(.write(" WHERE ")); then(.expression(predicate, expressionDepth)) }
        if let grouping = statement.grouping {
            guard !grouping.isEmpty else { return then(.fail(.emptyClause(.groupBy))) }
            then(.write(" GROUP BY "))
            expressionList(grouping, depth: expressionDepth)
        }
        if let having = statement.havingPredicate { then(.write(" HAVING ")); then(.expression(having, expressionDepth)) }
        if let windows = statement.namedWindows {
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            guard !windows.isEmpty else { return then(.fail(.emptyClause(.window))) }
            planListSize(windows.count); then(.write(" WINDOW "))
            for (index, window) in windows.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.visit); then(.identifier(window.name)); then(.write(" AS "))
                then(.window(window.specification, expressionDepth))
            }
        }
        if let ordering = statement.ordering {
            guard !ordering.isEmpty else { return then(.fail(.emptyClause(.orderBy))) }
            planListSize(ordering.count)
            then(.write(" ORDER BY "))
            let hasWildcard = statement.projection.contains { item in
                if case .wildcard = item { return true }
                return false
            }
            for (index, term) in ordering.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.visit)
                switch term.target {
                case .expression(let value): then(.expression(value, expressionDepth))
                case .ordinal(let ordinal):
                    guard ordinal > 0, hasWildcard || ordinal <= statement.projection.count else {
                        return then(.fail(.invalidOrderOrdinal))
                    }
                    then(.write(String(ordinal)))
                }
                sortOrder(term.direction, nulls: term.nulls)
            }
        }
        if let limit = statement.rowLimit {
            then(.write(" LIMIT ")); then(.expression(limit.count, expressionDepth))
            if let offset = limit.offset { then(.write(" OFFSET ")); then(.expression(offset, expressionDepth)) }
        }
    }

    /// Plans the first source and its joins. The caller has checked that there is one.
    private mutating func planSources(_ statement: Select, expressionDepth: Int) {
        if let source = statement.source { then(.table(source)) }
        if let source = statement.derivedSource {
            guard profile.admits(.derivedSources) else { return then(.fail(.unsupportedFeature(.derivedSources))) }
            guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.visit)
            switch source {
            case .subquery(let query, let alias):
                then(.write("(")); then(.select(query, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias))
            case .values(let values, let alias):
                then(.write("(")); then(.values(values, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias)); valuesColumnNames(.values(values))
            case .query(let query, let alias):
                then(.write("(")); then(.query(query, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias)); valuesColumnNames(query)
            case .jsonTable(let function, let arguments, let alias):
                jsonTable(function, arguments: arguments, alias: alias, depth: expressionDepth + 1)
            case .fts5Table(let table, let query, let alias):
                fts5Table(table, query: query, alias: alias, depth: expressionDepth + 1)
            case .vectorScan(let scan, let alias):
                vectorScan(scan, alias: alias, depth: expressionDepth + 1)
            }
        }
        planListSize(statement.joinContributions.count)
        for contribution in statement.joinContributions {
            then(.visit)
            let kind: JoinKind
            let constraint: JoinConstraint
            switch contribution {
            case .table(let join): kind = join.kind; constraint = join.constraint
            case .subquery(let joinKind, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .values(let joinKind, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .query(let joinKind, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .jsonTable(let joinKind, _, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .fts5Table(let joinKind, _, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .vectorScan(let joinKind, _, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            case .group(let joinKind, _, let joinConstraint): kind = joinKind; constraint = joinConstraint
            }
            switch kind {
            case .inner, .left, .cross: break
            default:
                guard profile.admits(.extendedJoins) else { return then(.fail(.unsupportedFeature(.extendedJoins))) }
            }
            switch (kind, constraint) {
            case (.cross, .none), (.inner, .on), (.inner, .using), (.left, .on), (.left, .using): break
            case (.leftOuter, .on), (.leftOuter, .using), (.right, .on), (.right, .using),
                 (.rightOuter, .on), (.rightOuter, .using), (.full, .on), (.full, .using),
                 (.fullOuter, .on), (.fullOuter, .using), (.natural, .none), (.naturalLeft, .none),
                 (.naturalRight, .none), (.naturalFull, .none), (.comma, .none): break
            default: return then(.fail(.invalidJoinConstraint))
            }
            // DuckDB joins before it reads a comma; CROSS JOIN keeps the order from left to right.
            let keyword = duckDB && kind == .comma ? JoinKind.cross : kind
            if keyword != .comma { then(.write(" ")) }
            then(.write(keyword.rawValue))
            then(.write(" "))
            switch contribution {
            case .table(let join): then(.table(join.table))
            case .subquery(_, let query, let alias, _):
                guard profile.admits(.derivedSources) else { return then(.fail(.unsupportedFeature(.derivedSources))) }
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); then(.write("(")); then(.select(query, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias))
            case .values(_, let values, let alias, _):
                guard profile.admits(.derivedSources) else { return then(.fail(.unsupportedFeature(.derivedSources))) }
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); then(.write("(")); then(.values(values, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias)); valuesColumnNames(.values(values))
            case .query(_, let query, let alias, _):
                guard profile.admits(.derivedSources) else { return then(.fail(.unsupportedFeature(.derivedSources))) }
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); then(.write("(")); then(.query(query, expressionDepth + 1))
                then(.write(") AS ")); then(.identifier(alias)); valuesColumnNames(query)
            case .jsonTable(_, let function, let arguments, let alias, _):
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); jsonTable(function, arguments: arguments, alias: alias, depth: expressionDepth + 1)
            case .fts5Table(_, let table, let query, let alias, _):
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); fts5Table(table, query: query, alias: alias, depth: expressionDepth + 1)
            case .group(_, let group, _):
                guard profile.admits(.extendedJoins) else { return then(.fail(.unsupportedFeature(.extendedJoins))) }
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); then(.write("(")); then(.sources(group.sources, expressionDepth + 1)); then(.write(")"))
            case .vectorScan(_, let scan, let alias, _):
                guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
                then(.visit); vectorScan(scan, alias: alias, depth: expressionDepth + 1)
            }
            switch constraint {
            case .none: break
            case .on(let condition): then(.write(" ON ")); then(.expression(condition, expressionDepth))
            case .using(let columns):
                guard !columns.isEmpty else { return then(.fail(.invalidJoinConstraint)) }
                planListSize(columns.count)
                then(.write(" USING ("))
                for (index, column) in columns.enumerated() {
                    if index != 0 { then(.write(", ")) }
                    then(.identifier(column))
                }
                then(.write(")"))
            }
        }
    }

    private mutating func plan(_ compound: CompoundSelect, expressionDepth: Int) {
        if let error = compound.diagnostic { return then(.fail(error)) }
        guard profile.admits(.compoundSelect) else { return then(.fail(.unsupportedFeature(.compoundSelect))) }
        guard !compound.contributions.isEmpty else { return then(.fail(.invalidCompoundSelect)) }
        planListSize(compound.contributions.count + 1)
        then(.visit)
        let firstWidth: Int
        let hasWildcard: Bool
        if let first = compound.first {
            guard first.ordering == nil && first.rowLimit == nil else { return then(.fail(.invalidCompoundSelect)) }
            firstWidth = first.projection.count
            hasWildcard = first.projection.contains { item in
                if case .wildcard = item { return true }
                return false
            }
            then(.select(first, expressionDepth))
        } else if let values = compound.firstValues {
            firstWidth = values.columnCount; hasWildcard = false
            then(.values(values, expressionDepth))
        } else { return then(.fail(.invalidCompoundSelect)) }
        var onlyIntersect = true
        for contribution in compound.contributions {
            let operation: CompoundOperator
            switch contribution {
            case .select(let term): operation = term.operation
            case .values(let value, _): operation = value
            }
            if duckDB, operation == .intersect, !onlyIntersect {
                return then(.fail(.unsupportedInDuckDB(.intersectAfterOtherOperator)))
            }
            onlyIntersect = onlyIntersect && operation == .intersect
            switch contribution {
            case .select(let term):
                guard term.select.ordering == nil && term.select.rowLimit == nil else { return then(.fail(.invalidCompoundSelect)) }
                then(.write(" ")); then(.write(term.operation.rawValue)); then(.write(" "))
                then(.select(term.select, expressionDepth))
            case .values(let operation, let values):
                then(.write(" ")); then(.write(operation.rawValue)); then(.write(" "))
                then(.values(values, expressionDepth))
            }
        }
        if case .values = compound.contributions.last,
           compound.ordering != nil || compound.rowLimit != nil {
            return then(.fail(.invalidCompoundSelect))
        }
        if let ordering = compound.ordering {
            guard !ordering.isEmpty else { return then(.fail(.emptyClause(.orderBy))) }
            planListSize(ordering.count)
            then(.write(" ORDER BY "))
            for (index, term) in ordering.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.visit)
                switch term.target {
                case .expression(let value): then(.expression(value, expressionDepth))
                case .ordinal(let ordinal):
                    guard ordinal > 0, hasWildcard || ordinal <= firstWidth else {
                        return then(.fail(.invalidOrderOrdinal))
                    }
                    then(.write(String(ordinal)))
                }
                sortOrder(term.direction, nulls: term.nulls)
            }
        }
        if let limit = compound.rowLimit {
            then(.write(" LIMIT ")); then(.expression(limit.count, expressionDepth))
            if let offset = limit.offset { then(.write(" OFFSET ")); then(.expression(offset, expressionDepth)) }
        }
    }

    private mutating func plan(_ statement: WithSelect, expressionDepth: Int) {
        if let error = statement.diagnostic { return then(.fail(error)) }
        guard profile.admits(.withSelect) else { return then(.fail(.unsupportedFeature(.withSelect))) }
        guard statement.body != nil || statement.queryBody != nil else { return then(.fail(.emptyCTEList)) }
        planPrefix(statement.ctes, recursive: statement.recursive, expressionDepth: expressionDepth)
        if let body = statement.body { then(.select(body, expressionDepth)) }
        else if let body = statement.queryBody { then(.query(body, expressionDepth)) }
    }

    private mutating func planPrefix(_ ctes: [CommonTableExpression], recursive: Bool, expressionDepth: Int) {
        then(.visit); planListSize(ctes.count)
        then(.write(recursive ? "WITH RECURSIVE " : "WITH "))
        for (index, cte) in ctes.enumerated() {
            if index != 0 { then(.write(", ")) }
            then(.visit); then(.identifier(cte.name))
            if let columns = cte.columns {
                planListSize(columns.count); then(.write(" ("))
                for (columnIndex, column) in columns.enumerated() {
                    if columnIndex != 0 { then(.write(", ")) }
                    then(.identifier(column))
                }
                then(.write(")"))
            } else if let query = cte.body {
                valuesColumnNames(query)
            }
            then(.write(" AS "))
            if let materialization = cte.materialization { then(.write(materialization.rawValue)); then(.write(" ")) }
            guard expressionDepth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            guard let query = cte.body else { return then(.fail(.emptyCTEList)) }
            then(.write("("))
            then(.query(query, expressionDepth + 1))
            then(.write(")"))
        }
        then(.write(" "))
    }

    /// Gives VALUES columns their SQLite names in DuckDB, which calls them `col0`, `col1` and so on.
    private mutating func valuesColumnNames(_ query: Query) {
        guard duckDB else { return }
        var current: Query? = query
        var width = 0
        while let next = current {
            current = nil
            switch next {
            case .values(let values): width = values.columnCount
            case .compound(let compound): width = compound.firstValues?.columnCount ?? 0
            case .withSelect(let with): current = with.queryBody
            case .select: break
            }
        }
        guard width > 0 else { return }
        then(.write("("))
        for column in 1...width { then(.write(column == 1 ? "\"column1\"" : ", \"column\(column)\"")) }
        then(.write(")"))
    }

    private mutating func plan(_ values: ValuesQuery, expressionDepth: Int) {
        if let error = values.diagnostic { return then(.fail(error)) }
        guard profile.admits(.valuesQuery) else { return then(.fail(.unsupportedFeature(.valuesQuery))) }
        if duckDB, (0..<values.columnCount).contains(where: { column in
            DuckDBRestriction.mixesTypes(values.rows.map { $0[column] })
        }) { return then(.fail(.unsupportedInDuckDB(.mixedTypes))) }
        then(.visit)
        planListSize(values.rows.count)
        then(.write("VALUES "))
        for (index, row) in values.rows.enumerated() {
            if index != 0 { then(.write(", ")) }
            then(.visit); then(.write("(")); expressionList(row, depth: expressionDepth); then(.write(")"))
        }
    }

    private mutating func plan(_ query: Query, expressionDepth: Int) {
        switch query {
        case .select(let selectBody): then(.select(selectBody, expressionDepth))
        case .compound(let compoundBody): then(.compound(compoundBody, expressionDepth))
        case .values(let valuesBody): then(.values(valuesBody, expressionDepth))
        case .withSelect(let withBody): then(.with(withBody, expressionDepth))
        }
    }

    private mutating func plan(_ value: Expression, depth: Int) {
        guard depth <= limits.depth else { return then(.fail(.limitExceeded(.depth))) }
        then(.visit)
        if duckDB, let refusal = DuckDBRestriction.refusal(of: value) { return then(.fail(.unsupportedInDuckDB(refusal))) }
        if duckDB, let parts = DuckDBSpelling.parts(of: value) {
            for part in parts {
                switch part {
                case .sql(let sql): then(.write(sql))
                case .argument(let argument): then(.expression(argument, depth + 1))
                }
            }
            return
        }
        switch value.syntax {
        case .invalid(let error): return then(.fail(error))
        case .column(let name): then(.qualified(name, .column))
        case .bind(let value): then(.bind(value))
        case .literal(let value): then(.literal(value))
        case .keyword(let keyword):
            guard profile.admits(.keywordExpressions) else { return then(.fail(.unsupportedFeature(.keywordExpressions))) }
            then(.write(keyword.rawValue))
        case .unary(let op, let child):
            then(.write("(")); then(.write(op.rawValue)); then(.write(" "))
            then(.expression(child, depth + 1))
            then(.write(")"))
        case .binary(let lhs, let op, let rhs):
            switch op {
            case .bitwiseAnd, .bitwiseOr, .shiftLeft, .shiftRight:
                guard profile.admits(.binaryBitwise) else { return then(.fail(.unsupportedFeature(.binaryBitwise))) }
            case .isDistinctFrom, .isNotDistinctFrom:
                guard profile.admits(.distinctComparison) else { return then(.fail(.unsupportedFeature(.distinctComparison))) }
            case .jsonText, .jsonValue:
                guard profile.admits(.jsonOperators) else { return then(.fail(.unsupportedFeature(.jsonOperators))) }
            case .regexp, .notRegexp:
                guard profile.admits(.regexpOperators) else { return then(.fail(.unsupportedFeature(.regexpOperators))) }
            case .match, .notMatch:
                guard profile.admits(.matchOperators) else { return then(.fail(.unsupportedFeature(.matchOperators))) }
            default: break
            }
            then(.write("(")); then(.expression(lhs, depth + 1))
            then(.write(" ")); then(.write(op.rawValue)); then(.write(" "))
            then(.expression(rhs, depth + 1)); then(.write(")"))
        case .isNull(let child, let negated):
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " IS NOT NULL)" : " IS NULL)"))
        case .inList(let child, let values, let negated):
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            expressionList(values, depth: depth + 1); then(.write("))"))
        case .between(let child, let lower, let upper, let negated):
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT BETWEEN " : " BETWEEN "))
            then(.expression(lower, depth + 1)); then(.write(" AND "))
            then(.expression(upper, depth + 1)); then(.write(")"))
        case .like(let child, let pattern, let escape, let negated):
            guard profile.admits(.likeExpression) else { return then(.fail(.unsupportedFeature(.likeExpression))) }
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT LIKE " : " LIKE "))
            then(.expression(pattern, depth + 1))
            if let escape { then(.write(" ESCAPE ")); then(.expression(escape, depth + 1)) }
            then(.write(")"))
        case .glob(let child, let pattern, let negated):
            guard profile.admits(.globExpression) else { return then(.fail(.unsupportedFeature(.globExpression))) }
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT GLOB " : " GLOB "))
            then(.expression(pattern, depth + 1)); then(.write(")"))
        case .caseExpression(let base, let arms, let otherwise):
            guard profile.admits(.caseExpression) else { return then(.fail(.unsupportedFeature(.caseExpression))) }
            guard !arms.isEmpty else { return then(.fail(.emptyCase)) }
            planListSize(arms.count)
            then(.write("(CASE"))
            if let base { then(.write(" ")); then(.expression(base, depth + 1)) }
            for arm in arms {
                then(.visit)
                then(.write(" WHEN ")); then(.expression(arm.condition, depth + 1))
                then(.write(" THEN ")); then(.expression(arm.result, depth + 1))
            }
            if let otherwise { then(.write(" ELSE ")); then(.expression(otherwise, depth + 1)) }
            then(.write(" END)"))
        case .cast(let child, let type):
            guard profile.admits(.castExpression) else { return then(.fail(.unsupportedFeature(.castExpression))) }
            then(.write("CAST(")); then(.expression(child, depth + 1))
            then(.write(" AS ")); then(.write(type.rawValue)); then(.write(")"))
        case .rowComparison(let lhs, let op, let rhs):
            guard profile.admits(.rowComparisons) else { return then(.fail(.unsupportedFeature(.rowComparisons))) }
            then(.write("("))
            then(.row(lhs, depth + 1))
            then(.write(" ")); then(.write(op.rawValue)); then(.write(" "))
            then(.row(rhs, depth + 1))
            then(.write(")"))
        case .rowMembership(let lhs, let values, let negated):
            guard profile.admits(.rowMembership) else { return then(.fail(.unsupportedFeature(.rowMembership))) }
            planListSize(values.count)
            then(.write("(")); then(.row(lhs, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            for (index, value) in values.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.row(value, depth + 1))
            }
            then(.write("))"))
        case .rowBetween(let value, let lower, let upper, let negated):
            guard profile.admits(.rowBetween) else { return then(.fail(.unsupportedFeature(.rowBetween))) }
            then(.write("(")); then(.row(value, depth + 1))
            then(.write(negated ? " NOT BETWEEN " : " BETWEEN "))
            then(.row(lower, depth + 1)); then(.write(" AND "))
            then(.row(upper, depth + 1)); then(.write(")"))
        case .scalarSubquery(let query):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.select(query, depth + 2)); then(.write(")"))
        case .exists(let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write(negated ? "NOT EXISTS (" : "EXISTS ("))
            then(.select(query, depth + 2)); then(.write(")"))
        case .inSubquery(let child, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            then(.select(query, depth + 2)); then(.write("))"))
        case .rowInSubquery(let value, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.row(value, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            then(.select(query, depth + 2)); then(.write("))"))
        case .queryScalar(let query):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.query(query, depth + 2)); then(.write(")"))
        case .queryExists(let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write(negated ? "NOT EXISTS (" : "EXISTS ("))
            then(.query(query, depth + 2)); then(.write(")"))
        case .queryMembership(let child, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            then(.query(query, depth + 2)); then(.write("))"))
        case .queryRowMembership(let value, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { return then(.fail(.unsupportedFeature(.expressionSubqueries))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.write("(")); then(.row(value, depth + 1))
            then(.write(negated ? " NOT IN (" : " IN ("))
            then(.query(query, depth + 2)); then(.write("))"))
        case .collate(let child, let collation):
            then(.write("(")); then(.expression(child, depth + 1))
            then(.write(" COLLATE ")); then(.identifier(collation)); then(.write(")"))
        case .function(let function, let arguments, let distinct):
            if function.requiresF2A && !profile.admits(.scalarFunctions) {
                return then(.fail(.unsupportedFeature(.scalarFunctions)))
            }
            guard function.accepts(arguments.count) else { return then(.fail(.invalidFunctionArity(function))) }
            if distinct && (!function.admitsDistinct || arguments.count != 1) {
                return then(.fail(.invalidDistinctFunction(function)))
            }
            if function == .likelihood {
                guard case .literal(.real(let probability)) = arguments[1].syntax,
                      probability.isFinite, probability.sign != .minus,
                      probability >= 0.0, probability <= 1.0 else {
                    return then(.fail(.invalidLikelihoodProbability))
                }
            }
            then(.write(function.sqlName)); then(.write("("))
            if distinct { then(.write("DISTINCT ")) }
            expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .registeredFunction(let function, let arguments):
            guard profile.admits(.registeredScalarFunctions) else { return then(.fail(.unsupportedFeature(.registeredScalarFunctions))) }
            guard function.minimumArguments >= 0,
                  function.maximumArguments.map({ $0 >= function.minimumArguments }) ?? true else {
                return then(.fail(.invalidRegisteredFunctionSignature))
            }
            guard arguments.count >= function.minimumArguments,
                  function.maximumArguments.map({ arguments.count <= $0 }) ?? true else {
                return then(.fail(.invalidRegisteredFunctionArity))
            }
            then(.identifier(function.name)); then(.write("("))
            expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .jsonFunction(let function, let arguments):
            guard profile.admits(.jsonFunctions) else { return then(.fail(.unsupportedFeature(.jsonFunctions))) }
            guard function.accepts(arguments.count) else { return then(.fail(.invalidJSONFunctionArity(function))) }
            then(.write(function.rawValue)); then(.write("(")); expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .fts5Function(let function, let table, let arguments):
            guard profile.admits(.fts5Functions) else { return then(.fail(.unsupportedFeature(.fts5Functions))) }
            guard function.accepts(arguments.count) else { return then(.fail(.invalidFTS5FunctionArity(function))) }
            then(.write(function.rawValue)); then(.write("(")); then(.identifier(table))
            if !arguments.isEmpty { then(.write(", ")); expressionList(arguments, depth: depth + 1) }
            then(.write(")"))
        case .jsonAggregate(let function, let arguments, let distinct):
            guard profile.admits(.jsonAggregates) else { return then(.fail(.unsupportedFeature(.jsonAggregates))) }
            then(.write(function.rawValue)); then(.write("("))
            if distinct { then(.write("DISTINCT ")) }
            expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .mathFunction(let function, let arguments):
            guard profile.admits(.mathFunctions) else { return then(.fail(.unsupportedFeature(.mathFunctions))) }
            guard function.accepts(arguments.count) else { return then(.fail(.invalidMathFunctionArity(function))) }
            then(.write(function.rawValue)); then(.write("(")); expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .percentileAggregate(let function, let arguments):
            guard profile.admits(.percentileAggregates) else { return then(.fail(.unsupportedFeature(.percentileAggregates))) }
            then(.write(function.rawValue)); then(.write("(")); expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .stringAggregate(let function, let arguments, let distinct):
            guard profile.admits(.stringAggregates) else { return then(.fail(.unsupportedFeature(.stringAggregates))) }
            then(.write(function.rawValue)); then(.write("("))
            if distinct { then(.write("DISTINCT ")) }
            expressionList(arguments, depth: depth + 1); then(.write(")"))
        case .orderedAggregate(let aggregate, let terms):
            guard profile.admits(.aggregateOrdering) else { return then(.fail(.unsupportedFeature(.aggregateOrdering))) }
            guard depth < limits.depth else { return then(.fail(.limitExceeded(.depth))) }
            then(.visit)
            let name: String
            let arguments: [Expression]
            let distinct: Bool
            switch aggregate.syntax {
            case .function(let function, let values, let requestedDistinct):
                guard function.accepts(values.count) else { return then(.fail(.invalidFunctionArity(function))) }
                if requestedDistinct && (!function.admitsDistinct || values.count != 1) { return then(.fail(.invalidDistinctFunction(function))) }
                name = function.sqlName; arguments = values; distinct = requestedDistinct
            case .stringAggregate(let function, let values, let requestedDistinct):
                guard profile.admits(.stringAggregates) else { return then(.fail(.unsupportedFeature(.stringAggregates))) }
                name = duckDB ? "string_agg" : function.rawValue; arguments = values; distinct = requestedDistinct
            case .jsonAggregate(let function, let values, let requestedDistinct):
                guard profile.admits(.jsonAggregates) else { return then(.fail(.unsupportedFeature(.jsonAggregates))) }
                name = function.rawValue; arguments = values; distinct = requestedDistinct
            default: return then(.fail(.invalidAggregateOrdering))
            }
            then(.write(name)); then(.write("("))
            if distinct { then(.write("DISTINCT ")) }
            expressionList(arguments, depth: depth + 2)
            planListSize(terms.count); then(.write(" ORDER BY "))
            for (index, term) in terms.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.visit); then(.expression(term.expression, depth + 1))
                sortOrder(term.direction, nulls: term.nulls)
            }
            then(.write(")"))
        case .aggregateFilter(let aggregate, let predicate):
            guard profile.admits(.aggregateFilter) else { return then(.fail(.unsupportedFeature(.aggregateFilter))) }
            then(.write("(")); then(.expression(aggregate, depth + 1))
            then(.write(" FILTER (WHERE ")); then(.expression(predicate, depth + 1)); then(.write("))"))
        case .windowFunction(let function, let spec):
            guard profile.admits(.inlineWindows) else { return then(.fail(.unsupportedFeature(.inlineWindows))) }
            then(.write("(")); then(.write(function.rawValue)); then(.write("() OVER "))
            then(.window(spec, depth + 1)); then(.write(")"))
        case .windowNtile(let buckets, let spec):
            guard profile.admits(.inlineWindows) else { return then(.fail(.unsupportedFeature(.inlineWindows))) }
            then(.write("(ntile(")); then(.expression(buckets, depth + 1)); then(.write(") OVER "))
            then(.window(spec, depth + 1)); then(.write(")"))
        case .windowValue(let call, let spec):
            guard profile.admits(.inlineWindows) else { return then(.fail(.unsupportedFeature(.inlineWindows))) }
            then(.write("(")); then(.write(call.sqlName)); then(.write("("))
            expressionList(call.arguments, depth: depth + 1); then(.write(") OVER "))
            then(.window(spec, depth + 1)); then(.write(")"))
        case .aggregateWindow(let aggregate, let predicate, let spec):
            guard profile.admits(.inlineWindows) else { return then(.fail(.unsupportedFeature(.inlineWindows))) }
            then(.write("(")); then(.expression(aggregate, depth + 1))
            if let predicate {
                guard profile.admits(.aggregateFilter) else { return then(.fail(.unsupportedFeature(.aggregateFilter))) }
                then(.write(" FILTER (WHERE ")); then(.expression(predicate, depth + 1)); then(.write(")"))
            }
            then(.write(" OVER ")); then(.window(spec, depth + 1)); then(.write(")"))
        case .namedWindowFunction(let function, let name):
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            then(.write("(")); then(.write(function.rawValue)); then(.write("() OVER "))
            windowName(name, depth: depth + 1); then(.write(")"))
        case .namedWindowNtile(let buckets, let name):
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            then(.write("(ntile(")); then(.expression(buckets, depth + 1)); then(.write(") OVER "))
            windowName(name, depth: depth + 1); then(.write(")"))
        case .namedWindowValue(let call, let name):
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            then(.write("(")); then(.write(call.sqlName)); then(.write("(")); expressionList(call.arguments, depth: depth + 1)
            then(.write(") OVER ")); windowName(name, depth: depth + 1); then(.write(")"))
        case .namedAggregateWindow(let aggregate, let predicate, let name):
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            then(.write("(")); then(.expression(aggregate, depth + 1))
            if let predicate {
                guard profile.admits(.aggregateFilter) else { return then(.fail(.unsupportedFeature(.aggregateFilter))) }
                then(.write(" FILTER (WHERE ")); then(.expression(predicate, depth + 1)); then(.write(")"))
            }
            then(.write(" OVER ")); windowName(name, depth: depth + 1); then(.write(")"))
        case .countAll: then(.write("count(*)"))
        case .grouped(let child):
            then(.write("(")); then(.expression(child, depth + 1)); then(.write(")"))
        }
    }

    private mutating func plan(_ value: RowValue, depth: Int) {
        guard depth <= limits.depth else { return then(.fail(.limitExceeded(.depth))) }
        then(.visit)
        planListSize(value.elements.count)
        then(.write("("))
        expressionList(value.elements, depth: depth + 1)
        then(.write(")"))
    }

    private mutating func plan(_ spec: WindowSpec, depth: Int) {
        guard depth <= limits.depth else { return then(.fail(.limitExceeded(.depth))) }
        then(.visit); then(.write("("))
        if let base = spec.base {
            guard profile.admits(.namedWindows) else { return then(.fail(.unsupportedFeature(.namedWindows))) }
            then(.identifier(base))
        }
        if !spec.partitionBy.isEmpty {
            if spec.base != nil { then(.write(" ")) }
            then(.write("PARTITION BY ")); expressionList(spec.partitionBy, depth: depth + 1)
        }
        if !spec.orderBy.isEmpty {
            if spec.base != nil || !spec.partitionBy.isEmpty { then(.write(" ")) }
            planListSize(spec.orderBy.count); then(.write("ORDER BY "))
            for (index, term) in spec.orderBy.enumerated() {
                if index != 0 { then(.write(", ")) }
                then(.visit); then(.expression(term.expression, depth + 1))
                sortOrder(term.direction, nulls: term.nulls)
            }
        }
        if let frame = spec.frame {
            guard profile.admits(.windowFrames) else { return then(.fail(.unsupportedFeature(.windowFrames))) }
            if spec.base != nil || !spec.partitionBy.isEmpty || !spec.orderBy.isEmpty { then(.write(" ")) }
            windowFrame(frame, depth: depth + 1)
        }
        then(.write(")"))
    }

    private mutating func expressionList(_ values: [Expression], depth: Int) {
        planListSize(values.count)
        for (index, value) in values.enumerated() {
            if index != 0 { then(.write(", ")) }
            then(.expression(value, depth))
        }
    }

    private mutating func jsonTable(_ function: JSONTableFunction, arguments: [Expression], alias: Identifier, depth: Int) {
        if duckDB { return then(.fail(.unsupportedInDuckDB(.feature(.jsonTableFunctions)))) }
        guard profile.admits(.jsonTableFunctions) else { return then(.fail(.unsupportedFeature(.jsonTableFunctions))) }
        guard function.accepts(arguments.count) else { return then(.fail(.invalidJSONTableFunctionArity(function))) }
        then(.write(function.rawValue)); then(.write("(")); expressionList(arguments, depth: depth)
        then(.write(") AS ")); then(.identifier(alias))
    }

    private mutating func fts5Table(_ table: QualifiedName, query: Expression, alias: Identifier, depth: Int) {
        if duckDB { return then(.fail(.unsupportedInDuckDB(.feature(.fts5TableQuery)))) }
        guard profile.admits(.fts5TableQuery) else { return then(.fail(.unsupportedFeature(.fts5TableQuery))) }
        then(.qualified(table, .table)); then(.write("(")); then(.expression(query, depth))
        then(.write(") AS ")); then(.identifier(alias))
    }

    /// Table and column are provider name arguments: SQL text, never bindings.
    private mutating func vectorScan(_ scan: SQLiteVectorScan, alias: Identifier, depth: Int) {
        if duckDB { return then(.fail(.unsupportedInDuckDB(.feature(.sqliteVectorScan)))) }
        guard profile.admits(.sqliteVectorScan) else { return then(.fail(.unsupportedFeature(.sqliteVectorScan))) }
        then(.write(scan.function.rawValue)); then(.write("("))
        then(.nameArgument(scan.table.rawValue)); then(.write(", "))
        then(.nameArgument(scan.column.rawValue)); then(.write(", "))
        expressionList(scan.arguments, depth: depth)
        then(.write(") AS ")); then(.identifier(alias))
    }

    private mutating func windowName(_ name: Identifier, depth: Int) {
        guard depth <= limits.depth else { return then(.fail(.limitExceeded(.depth))) }
        then(.visit); then(.identifier(name))
    }

    private mutating func windowFrame(_ frame: WindowFrame, depth: Int) {
        guard depth <= limits.depth else { return then(.fail(.limitExceeded(.depth))) }
        then(.visit); then(.write(frame.unit.rawValue)); then(.write(" "))
        if let end = frame.end {
            then(.write("BETWEEN ")); windowBoundary(frame.start, depth: depth)
            then(.write(" AND ")); windowBoundary(end, depth: depth)
        } else {
            windowBoundary(frame.start, depth: depth)
        }
        if let exclusion = frame.exclusion { then(.write(" EXCLUDE ")); then(.write(exclusion.rawValue)) }
    }

    private mutating func windowBoundary(_ boundary: WindowFrameBoundary, depth: Int) {
        then(.visit)
        switch boundary {
        case .unboundedPreceding: then(.write("UNBOUNDED PRECEDING"))
        case .preceding(let offset): then(.expression(offset, depth + 1)); then(.write(" PRECEDING"))
        case .currentRow: then(.write("CURRENT ROW"))
        case .following(let offset): then(.expression(offset, depth + 1)); then(.write(" FOLLOWING"))
        case .unboundedFollowing: then(.write("UNBOUNDED FOLLOWING"))
        }
    }

    private mutating func sortOrder(_ direction: SortDirection?, nulls: NullOrder?) {
        if let direction { then(.write(" ")); then(.write(direction.rawValue)) }
        if let nulls {
            guard profile.admits(.nullsOrdering) else { return then(.fail(.unsupportedFeature(.nullsOrdering))) }
            then(.write(" NULLS ")); then(.write(nulls.rawValue))
        } else if duckDB {
            // SQLite sorts NULL below every value. DuckDB's default is a setting.
            then(.write(direction == .descending ? " NULLS LAST" : " NULLS FIRST"))
        }
    }

    private mutating func planListSize(_ count: Int) {
        if count > limits.clauseItems { then(.fail(.limitExceeded(.clauseItems))) }
    }

    // MARK: Leaves

    private mutating func table(_ table: TableReference) throws(SQLError) {
        try visit()
        try qualified(table.name, role: .table)
        if let alias = table.alias { try write(" AS "); try identifier(alias) }
        if let index = table.index {
            if duckDB { throw .unsupportedInDuckDB(.feature(.tableIndex)) }
            guard profile.admits(.tableIndex) else { throw .unsupportedFeature(.tableIndex) }
            switch index {
            case .indexedBy(let name): try write(" INDEXED BY "); try identifier(name)
            case .notIndexed: try write(" NOT INDEXED")
            }
        }
    }

    private mutating func qualified(_ name: QualifiedName, role: SQLNameRole) throws(SQLError) {
        let maximum = role == .column ? 3 : 2
        guard !name.parts.isEmpty, name.parts.count <= maximum else {
            throw .invalidQualification(role, components: name.parts.count)
        }
        for (index, part) in name.parts.enumerated() {
            if index != 0 { try write(".") }
            try identifier(part)
        }
    }

    private mutating func identifier(_ name: Identifier) throws(SQLError) {
        try quoted(name.rawValue, quote: 34, nulError: .nulInIdentifier)
    }

    private mutating func bind(_ value: SQLValue) throws(SQLError) {
        guard !schemaDefinition else { throw .schemaBindingForbidden }
        guard bindings.count < limits.bindings else { throw .limitExceeded(.bindings) }
        let count: Int
        switch value {
        case .null: count = 0
        case .integer: count = 8
        case .real(let value):
            guard value.isFinite else { throw .nonFiniteReal }
            count = 8
        case .text(let value): count = value.utf8.count
        case .blob(let value): count = value.count
        }
        guard count <= limits.bindingBytes - bindingBytes else { throw .limitExceeded(.bindingBytes) }
        bindingBytes += count
        bindings.append(value)
        try write("?"); try write(String(bindings.count))
    }

    private mutating func literal(_ value: SQLValue) throws(SQLError) {
        switch value {
        case .null: try write("NULL")
        case .integer(let value): try write(String(value))
        case .real(let value):
            guard value.isFinite else { throw .nonFiniteReal }
            let digits = String(value)
            try write(digits)
            // DuckDB reads 1.5 as a decimal and 1.5e0 as a double.
            if duckDB, !digits.utf8.contains(UInt8(ascii: "e")) { try write("e0") }
        case .text(let value): try quoted(value, quote: 39, nulError: .nulInTextLiteral)
        case .blob(let value):
            // Count before allocating the hex representation; divide to avoid overflow.
            guard limits.sqlBytes - bytes.count >= 3,
                  value.count <= (limits.sqlBytes - bytes.count - 3) / 2 else {
                throw .limitExceeded(.sqlBytes)
            }
            try write("X'")
            let digits: [UInt8] = Array("0123456789ABCDEF".utf8)
            for byte in value {
                bytes.append(digits[Int(byte >> 4)])
                bytes.append(digits[Int(byte & 15)])
            }
            try write("'")
        }
    }

    private mutating func quoted(_ text: String, quote: UInt8, nulError: SQLError) throws(SQLError) {
        // Check the whole encoded size, including escaped quotes, before growing.
        var size = 2
        let remaining = limits.sqlBytes - bytes.count
        guard size <= remaining else { throw .limitExceeded(.sqlBytes) }
        for byte in text.utf8 {
            if byte == 0 { throw nulError }
            let addition = byte == quote ? 2 : 1
            guard addition <= remaining - size else { throw .limitExceeded(.sqlBytes) }
            size += addition
        }
        bytes.append(quote)
        for byte in text.utf8 {
            bytes.append(byte)
            if byte == quote { bytes.append(quote) }
        }
        bytes.append(quote)
    }

    private mutating func write(_ text: String) throws(SQLError) {
        guard text.utf8.count <= limits.sqlBytes - bytes.count else { throw .limitExceeded(.sqlBytes) }
        bytes.append(contentsOf: text.utf8)
    }

    private mutating func visit() throws(SQLError) {
        guard nodes < limits.nodes else { throw .limitExceeded(.nodes) }
        nodes += 1
    }

    private func listSize(_ count: Int) throws(SQLError) {
        guard count <= limits.clauseItems else { throw .limitExceeded(.clauseItems) }
    }
}
