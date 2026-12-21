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
    let limits: SQLLimits
    private var bytes: [UInt8] = []
    private var bindings: [SQLValue] = []
    private var nodes = 0
    private var bindingBytes = 0
    private var schemaDefinition = false

    init(profile: SQLiteProfile, limits: SQLLimits) {
        self.profile = profile
        self.limits = limits
    }

    mutating func emit(_ statement: Select) throws(SQLError) -> RenderedSQL {
        try validateLimits()
        try select(statement, expressionDepth: 1)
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
                switch defaultValue { case .literal(let value): try literal(value) }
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
        try write(")")
        return RenderedSchema(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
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
        try visit(); try write("INSERT ")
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
        try visit(); try write("UPDATE ")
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
        try visit(); try write("DELETE FROM "); try visit(); try qualified(statement.table, role: .table)
        if let alias = statement.alias { try write(" AS "); try identifier(alias) }
        if let predicate = statement.predicate { try write(" WHERE "); try expression(predicate, depth: 1) }
        try returning(statement.returningItems)
        return RenderedMutation(sql: String(decoding: bytes, as: UTF8.self), bindings: bindings)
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

    private mutating func compoundQuery(_ compound: CompoundSelect, expressionDepth: Int) throws(SQLError) {
        if let error = compound.diagnostic { throw error }
        guard profile.admits(.compoundSelect) else { throw .unsupportedFeature(.compoundSelect) }
        guard !compound.contributions.isEmpty else { throw .invalidCompoundSelect }
        try listSize(compound.contributions.count + 1)
        try visit()
        let firstWidth: Int
        let hasWildcard: Bool
        if let first = compound.first {
            guard first.ordering == nil && first.rowLimit == nil else { throw .invalidCompoundSelect }
            firstWidth = first.projection.count
            hasWildcard = first.projection.contains { item in
                if case .wildcard = item { return true }
                return false
            }
            try select(first, expressionDepth: expressionDepth)
        } else if let values = compound.firstValues {
            firstWidth = values.columnCount; hasWildcard = false
            try valuesQuery(values, expressionDepth: expressionDepth)
        } else { throw .invalidCompoundSelect }
        for contribution in compound.contributions {
            switch contribution {
            case .select(let term):
                guard term.select.ordering == nil && term.select.rowLimit == nil else { throw .invalidCompoundSelect }
                try write(" "); try write(term.operation.rawValue); try write(" ")
                try select(term.select, expressionDepth: expressionDepth)
            case .values(let operation, let values):
                try write(" "); try write(operation.rawValue); try write(" ")
                try valuesQuery(values, expressionDepth: expressionDepth)
            }
        }
        if case .values = compound.contributions.last,
           compound.ordering != nil || compound.rowLimit != nil {
            throw .invalidCompoundSelect
        }
        if let ordering = compound.ordering {
            guard !ordering.isEmpty else { throw .emptyClause(.orderBy) }
            try listSize(ordering.count)
            try write(" ORDER BY ")
            for (index, term) in ordering.enumerated() {
                if index != 0 { try write(", ") }
                try visit()
                switch term.target {
                case .expression(let value): try expression(value, depth: expressionDepth)
                case .ordinal(let ordinal):
                    guard ordinal > 0, hasWildcard || ordinal <= firstWidth else {
                        throw .invalidOrderOrdinal
                    }
                    try write(String(ordinal))
                }
                if let direction = term.direction { try write(" "); try write(direction.rawValue) }
                if let nulls = term.nulls {
                    guard profile.admits(.nullsOrdering) else { throw .unsupportedFeature(.nullsOrdering) }
                    try write(" NULLS "); try write(nulls.rawValue)
                }
            }
        }
        if let limit = compound.rowLimit {
            try write(" LIMIT "); try expression(limit.count, depth: expressionDepth)
            if let offset = limit.offset { try write(" OFFSET "); try expression(offset, depth: expressionDepth) }
        }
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

    private mutating func withQuery(_ statement: WithSelect, expressionDepth: Int) throws(SQLError) {
        if let error = statement.diagnostic { throw error }
        guard profile.admits(.withSelect) else { throw .unsupportedFeature(.withSelect) }
        guard statement.body != nil || statement.queryBody != nil else { throw .emptyCTEList }
        try visit(); try listSize(statement.ctes.count)
        try write(statement.recursive ? "WITH RECURSIVE " : "WITH ")
        for (index, cte) in statement.ctes.enumerated() {
            if index != 0 { try write(", ") }
            try visit(); try identifier(cte.name)
            if let columns = cte.columns {
                try listSize(columns.count); try write(" (")
                for (columnIndex, column) in columns.enumerated() {
                    if columnIndex != 0 { try write(", ") }
                    try identifier(column)
                }
                try write(")")
            }
            try write(" AS ")
            if let materialization = cte.materialization { try write(materialization.rawValue); try write(" ") }
            guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
            guard let query = cte.body else { throw .emptyCTEList }
            try write("(")
            try queryBody(query, expressionDepth: expressionDepth + 1)
            try write(")")
        }
        try write(" ")
        if let body = statement.body { try select(body, expressionDepth: expressionDepth) }
        else if let body = statement.queryBody { try queryBody(body, expressionDepth: expressionDepth) }
    }

    private mutating func valuesQuery(_ values: ValuesQuery, expressionDepth: Int) throws(SQLError) {
        if let error = values.diagnostic { throw error }
        guard profile.admits(.valuesQuery) else { throw .unsupportedFeature(.valuesQuery) }
        try visit()
        try listSize(values.rows.count)
        try write("VALUES ")
        for (index, row) in values.rows.enumerated() {
            if index != 0 { try write(", ") }
            try visit(); try write("("); try expressionList(row, depth: expressionDepth); try write(")")
        }
    }

    private mutating func queryBody(_ query: Query, expressionDepth: Int) throws(SQLError) {
        switch query {
        case .select(let selectBody): try select(selectBody, expressionDepth: expressionDepth)
        case .compound(let compoundBody): try compoundQuery(compoundBody, expressionDepth: expressionDepth)
        case .values(let valuesBody): try valuesQuery(valuesBody, expressionDepth: expressionDepth)
        case .withSelect(let withBody): try withQuery(withBody, expressionDepth: expressionDepth)
        }
    }

    private func validateLimits() throws(SQLError) {
        guard limits.sqlBytes >= 0, limits.nodes >= 0, limits.depth > 0,
              limits.bindings >= 0, limits.bindingBytes >= 0, limits.clauseItems >= 0 else {
            throw .invalidLimits
        }
    }

    private mutating func select(_ statement: Select, expressionDepth: Int) throws(SQLError) {
        if let error = statement.diagnostic { throw error }
        try visit()
        guard !statement.projection.isEmpty else { throw .emptyClause(.projection) }
        try listSize(statement.projection.count)
        try write(statement.isDistinct ? "SELECT DISTINCT " : "SELECT ")
        for (index, item) in statement.projection.enumerated() {
            if index != 0 { try write(", ") }
            try visit()
            switch item {
            case .expression(let value, let alias):
                try expression(value, depth: expressionDepth)
                if let alias { try write(" AS "); try identifier(alias) }
            case .wildcard(let table):
                if let table { try identifier(table); try write(".") }
                try write("*")
            }
        }
        if let source = statement.source { try write(" FROM "); try table(source) }
        if let source = statement.derivedSource {
            guard profile.admits(.derivedSources) else { throw .unsupportedFeature(.derivedSources) }
            guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
            try visit()
            switch source {
            case .subquery(let query, let alias):
                try write(" FROM ("); try select(query, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .values(let values, let alias):
                try write(" FROM ("); try valuesQuery(values, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .query(let query, let alias):
                try write(" FROM ("); try queryBody(query, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .jsonTable(let function, let arguments, let alias):
                try write(" FROM "); try jsonTable(function, arguments: arguments, alias: alias, depth: expressionDepth + 1)
            case .fts5Table(let table, let query, let alias):
                try write(" FROM "); try fts5Table(table, query: query, alias: alias, depth: expressionDepth + 1)
            case .vectorScan(let scan, let alias):
                try write(" FROM "); try vectorScan(scan, alias: alias, depth: expressionDepth + 1)
            }
        }
        if !statement.joinContributions.isEmpty && statement.source == nil && statement.derivedSource == nil { throw .joinWithoutFrom }
        try listSize(statement.joinContributions.count)
        for contribution in statement.joinContributions {
            try visit()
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
            }
            switch kind {
            case .inner, .left, .cross: break
            default:
                guard profile.admits(.extendedJoins) else { throw .unsupportedFeature(.extendedJoins) }
            }
            switch (kind, constraint) {
            case (.cross, .none), (.inner, .on), (.inner, .using), (.left, .on), (.left, .using): break
            case (.leftOuter, .on), (.leftOuter, .using), (.right, .on), (.right, .using),
                 (.rightOuter, .on), (.rightOuter, .using), (.full, .on), (.full, .using),
                 (.fullOuter, .on), (.fullOuter, .using), (.natural, .none), (.naturalLeft, .none),
                 (.naturalRight, .none), (.naturalFull, .none): break
            default: throw .invalidJoinConstraint
            }
            try write(" ")
            try write(kind.rawValue)
            try write(" ")
            switch contribution {
            case .table(let join): try table(join.table)
            case .subquery(_, let query, let alias, _):
                guard profile.admits(.derivedSources) else { throw .unsupportedFeature(.derivedSources) }
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try write("("); try select(query, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .values(_, let values, let alias, _):
                guard profile.admits(.derivedSources) else { throw .unsupportedFeature(.derivedSources) }
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try write("("); try valuesQuery(values, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .query(_, let query, let alias, _):
                guard profile.admits(.derivedSources) else { throw .unsupportedFeature(.derivedSources) }
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try write("("); try queryBody(query, expressionDepth: expressionDepth + 1)
                try write(") AS "); try identifier(alias)
            case .jsonTable(_, let function, let arguments, let alias, _):
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try jsonTable(function, arguments: arguments, alias: alias, depth: expressionDepth + 1)
            case .fts5Table(_, let table, let query, let alias, _):
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try fts5Table(table, query: query, alias: alias, depth: expressionDepth + 1)
            case .vectorScan(_, let scan, let alias, _):
                guard expressionDepth < limits.depth else { throw .limitExceeded(.depth) }
                try visit(); try vectorScan(scan, alias: alias, depth: expressionDepth + 1)
            }
            switch constraint {
            case .none: break
            case .on(let condition): try write(" ON "); try expression(condition, depth: expressionDepth)
            case .using(let columns):
                guard !columns.isEmpty else { throw .invalidJoinConstraint }
                try listSize(columns.count)
                try write(" USING (")
                for (index, column) in columns.enumerated() {
                    if index != 0 { try write(", ") }
                    try identifier(column)
                }
                try write(")")
            }
        }
        if let predicate = statement.predicate { try write(" WHERE "); try expression(predicate, depth: expressionDepth) }
        if let grouping = statement.grouping {
            guard !grouping.isEmpty else { throw .emptyClause(.groupBy) }
            try write(" GROUP BY ")
            try expressionList(grouping, depth: expressionDepth)
        }
        if let having = statement.havingPredicate { try write(" HAVING "); try expression(having, depth: expressionDepth) }
        if let windows = statement.namedWindows {
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            guard !windows.isEmpty else { throw .emptyClause(.window) }
            try listSize(windows.count); try write(" WINDOW ")
            for (index, window) in windows.enumerated() {
                if index != 0 { try write(", ") }
                try visit(); try identifier(window.name); try write(" AS ")
                try windowSpec(window.specification, depth: expressionDepth)
            }
        }
        if let ordering = statement.ordering {
            guard !ordering.isEmpty else { throw .emptyClause(.orderBy) }
            try listSize(ordering.count)
            try write(" ORDER BY ")
            let hasWildcard = statement.projection.contains { item in
                if case .wildcard = item { return true }
                return false
            }
            for (index, term) in ordering.enumerated() {
                if index != 0 { try write(", ") }
                try visit()
                switch term.target {
                case .expression(let value): try expression(value, depth: expressionDepth)
                case .ordinal(let ordinal):
                    guard ordinal > 0, hasWildcard || ordinal <= statement.projection.count else {
                        throw .invalidOrderOrdinal
                    }
                    try write(String(ordinal))
                }
                if let direction = term.direction { try write(" "); try write(direction.rawValue) }
                if let nulls = term.nulls {
                    guard profile.admits(.nullsOrdering) else { throw .unsupportedFeature(.nullsOrdering) }
                    try write(" NULLS "); try write(nulls.rawValue)
                }
            }
        }
        if let limit = statement.rowLimit {
            try write(" LIMIT "); try expression(limit.count, depth: expressionDepth)
            if let offset = limit.offset { try write(" OFFSET "); try expression(offset, depth: expressionDepth) }
        }
    }

    private mutating func expression(_ value: Expression, depth: Int = 1) throws(SQLError) {
        guard depth <= limits.depth else { throw .limitExceeded(.depth) }
        try visit()
        switch value.syntax {
        case .invalid(let error): throw error
        case .column(let name): try qualified(name, role: .column)
        case .bind(let value): try bind(value)
        case .literal(let value): try literal(value)
        case .keyword(let keyword):
            guard profile.admits(.keywordExpressions) else { throw .unsupportedFeature(.keywordExpressions) }
            try write(keyword.rawValue)
        case .unary(let op, let child):
            try write("("); try write(op.rawValue); try write(" ")
            try expression(child, depth: depth + 1)
            try write(")")
        case .binary(let lhs, let op, let rhs):
            switch op {
            case .bitwiseAnd, .bitwiseOr, .shiftLeft, .shiftRight:
                guard profile.admits(.binaryBitwise) else { throw .unsupportedFeature(.binaryBitwise) }
            case .isDistinctFrom, .isNotDistinctFrom:
                guard profile.admits(.distinctComparison) else { throw .unsupportedFeature(.distinctComparison) }
            case .jsonText, .jsonValue:
                guard profile.admits(.jsonOperators) else { throw .unsupportedFeature(.jsonOperators) }
            case .regexp, .notRegexp:
                guard profile.admits(.regexpOperators) else { throw .unsupportedFeature(.regexpOperators) }
            case .match, .notMatch:
                guard profile.admits(.matchOperators) else { throw .unsupportedFeature(.matchOperators) }
            default: break
            }
            try write("("); try expression(lhs, depth: depth + 1)
            try write(" "); try write(op.rawValue); try write(" ")
            try expression(rhs, depth: depth + 1); try write(")")
        case .isNull(let child, let negated):
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " IS NOT NULL)" : " IS NULL)")
        case .inList(let child, let values, let negated):
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            try expressionList(values, depth: depth + 1); try write("))")
        case .between(let child, let lower, let upper, let negated):
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT BETWEEN " : " BETWEEN ")
            try expression(lower, depth: depth + 1); try write(" AND ")
            try expression(upper, depth: depth + 1); try write(")")
        case .like(let child, let pattern, let escape, let negated):
            guard profile.admits(.likeExpression) else { throw .unsupportedFeature(.likeExpression) }
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT LIKE " : " LIKE ")
            try expression(pattern, depth: depth + 1)
            if let escape { try write(" ESCAPE "); try expression(escape, depth: depth + 1) }
            try write(")")
        case .glob(let child, let pattern, let negated):
            guard profile.admits(.globExpression) else { throw .unsupportedFeature(.globExpression) }
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT GLOB " : " GLOB ")
            try expression(pattern, depth: depth + 1); try write(")")
        case .caseExpression(let base, let arms, let otherwise):
            guard profile.admits(.caseExpression) else { throw .unsupportedFeature(.caseExpression) }
            guard !arms.isEmpty else { throw .emptyCase }
            try listSize(arms.count)
            try write("(CASE")
            if let base { try write(" "); try expression(base, depth: depth + 1) }
            for arm in arms {
                try visit()
                try write(" WHEN "); try expression(arm.condition, depth: depth + 1)
                try write(" THEN "); try expression(arm.result, depth: depth + 1)
            }
            if let otherwise { try write(" ELSE "); try expression(otherwise, depth: depth + 1) }
            try write(" END)")
        case .cast(let child, let type):
            guard profile.admits(.castExpression) else { throw .unsupportedFeature(.castExpression) }
            try write("CAST("); try expression(child, depth: depth + 1)
            try write(" AS "); try write(type.rawValue); try write(")")
        case .rowComparison(let lhs, let op, let rhs):
            guard profile.admits(.rowComparisons) else { throw .unsupportedFeature(.rowComparisons) }
            try write("(")
            try row(lhs, depth: depth + 1)
            try write(" "); try write(op.rawValue); try write(" ")
            try row(rhs, depth: depth + 1)
            try write(")")
        case .rowMembership(let lhs, let values, let negated):
            guard profile.admits(.rowMembership) else { throw .unsupportedFeature(.rowMembership) }
            try listSize(values.count)
            try write("("); try row(lhs, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            for (index, value) in values.enumerated() {
                if index != 0 { try write(", ") }
                try row(value, depth: depth + 1)
            }
            try write("))")
        case .rowBetween(let value, let lower, let upper, let negated):
            guard profile.admits(.rowBetween) else { throw .unsupportedFeature(.rowBetween) }
            try write("("); try row(value, depth: depth + 1)
            try write(negated ? " NOT BETWEEN " : " BETWEEN ")
            try row(lower, depth: depth + 1); try write(" AND ")
            try row(upper, depth: depth + 1); try write(")")
        case .scalarSubquery(let query):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try select(query, expressionDepth: depth + 2); try write(")")
        case .exists(let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write(negated ? "NOT EXISTS (" : "EXISTS (")
            try select(query, expressionDepth: depth + 2); try write(")")
        case .inSubquery(let child, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            try select(query, expressionDepth: depth + 2); try write("))")
        case .rowInSubquery(let value, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try row(value, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            try select(query, expressionDepth: depth + 2); try write("))")
        case .queryScalar(let query):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try queryBody(query, expressionDepth: depth + 2); try write(")")
        case .queryExists(let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write(negated ? "NOT EXISTS (" : "EXISTS (")
            try queryBody(query, expressionDepth: depth + 2); try write(")")
        case .queryMembership(let child, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try expression(child, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            try queryBody(query, expressionDepth: depth + 2); try write("))")
        case .queryRowMembership(let value, let query, let negated):
            guard profile.admits(.expressionSubqueries) else { throw .unsupportedFeature(.expressionSubqueries) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try write("("); try row(value, depth: depth + 1)
            try write(negated ? " NOT IN (" : " IN (")
            try queryBody(query, expressionDepth: depth + 2); try write("))")
        case .collate(let child, let collation):
            try write("("); try expression(child, depth: depth + 1)
            try write(" COLLATE "); try identifier(collation); try write(")")
        case .function(let function, let arguments, let distinct):
            if function.requiresF2A && !profile.admits(.scalarFunctions) {
                throw .unsupportedFeature(.scalarFunctions)
            }
            guard function.accepts(arguments.count) else { throw .invalidFunctionArity(function) }
            if distinct && (!function.admitsDistinct || arguments.count != 1) {
                throw .invalidDistinctFunction(function)
            }
            if function == .likelihood {
                guard case .literal(.real(let probability)) = arguments[1].syntax,
                      probability.isFinite, probability.sign != .minus,
                      probability >= 0.0, probability <= 1.0 else {
                    throw .invalidLikelihoodProbability
                }
            }
            try write(function.sqlName); try write("(")
            if distinct { try write("DISTINCT ") }
            try expressionList(arguments, depth: depth + 1); try write(")")
        case .registeredFunction(let function, let arguments):
            guard profile.admits(.registeredScalarFunctions) else { throw .unsupportedFeature(.registeredScalarFunctions) }
            guard function.minimumArguments >= 0,
                  function.maximumArguments.map({ $0 >= function.minimumArguments }) ?? true else {
                throw .invalidRegisteredFunctionSignature
            }
            guard arguments.count >= function.minimumArguments,
                  function.maximumArguments.map({ arguments.count <= $0 }) ?? true else {
                throw .invalidRegisteredFunctionArity
            }
            try identifier(function.name); try write("(")
            try expressionList(arguments, depth: depth + 1); try write(")")
        case .jsonFunction(let function, let arguments):
            guard profile.admits(.jsonFunctions) else { throw .unsupportedFeature(.jsonFunctions) }
            guard function.accepts(arguments.count) else { throw .invalidJSONFunctionArity(function) }
            try write(function.rawValue); try write("("); try expressionList(arguments, depth: depth + 1); try write(")")
        case .fts5Function(let function, let table, let arguments):
            guard profile.admits(.fts5Functions) else { throw .unsupportedFeature(.fts5Functions) }
            guard function.accepts(arguments.count) else { throw .invalidFTS5FunctionArity(function) }
            try write(function.rawValue); try write("("); try identifier(table)
            if !arguments.isEmpty { try write(", "); try expressionList(arguments, depth: depth + 1) }
            try write(")")
        case .jsonAggregate(let function, let arguments, let distinct):
            guard profile.admits(.jsonAggregates) else { throw .unsupportedFeature(.jsonAggregates) }
            try write(function.rawValue); try write("(")
            if distinct { try write("DISTINCT ") }
            try expressionList(arguments, depth: depth + 1); try write(")")
        case .mathFunction(let function, let arguments):
            guard profile.admits(.mathFunctions) else { throw .unsupportedFeature(.mathFunctions) }
            guard function.accepts(arguments.count) else { throw .invalidMathFunctionArity(function) }
            try write(function.rawValue); try write("("); try expressionList(arguments, depth: depth + 1); try write(")")
        case .percentileAggregate(let function, let arguments):
            guard profile.admits(.percentileAggregates) else { throw .unsupportedFeature(.percentileAggregates) }
            try write(function.rawValue); try write("("); try expressionList(arguments, depth: depth + 1); try write(")")
        case .stringAggregate(let function, let arguments, let distinct):
            guard profile.admits(.stringAggregates) else { throw .unsupportedFeature(.stringAggregates) }
            try write(function.rawValue); try write("(")
            if distinct { try write("DISTINCT ") }
            try expressionList(arguments, depth: depth + 1); try write(")")
        case .orderedAggregate(let aggregate, let terms):
            guard profile.admits(.aggregateOrdering) else { throw .unsupportedFeature(.aggregateOrdering) }
            guard depth < limits.depth else { throw .limitExceeded(.depth) }
            try visit()
            let name: String
            let arguments: [Expression]
            let distinct: Bool
            switch aggregate.syntax {
            case .function(let function, let values, let requestedDistinct):
                guard function.accepts(values.count) else { throw .invalidFunctionArity(function) }
                if requestedDistinct && (!function.admitsDistinct || values.count != 1) { throw .invalidDistinctFunction(function) }
                name = function.sqlName; arguments = values; distinct = requestedDistinct
            case .stringAggregate(let function, let values, let requestedDistinct):
                guard profile.admits(.stringAggregates) else { throw .unsupportedFeature(.stringAggregates) }
                name = function.rawValue; arguments = values; distinct = requestedDistinct
            case .jsonAggregate(let function, let values, let requestedDistinct):
                guard profile.admits(.jsonAggregates) else { throw .unsupportedFeature(.jsonAggregates) }
                name = function.rawValue; arguments = values; distinct = requestedDistinct
            default: throw .invalidAggregateOrdering
            }
            try write(name); try write("(")
            if distinct { try write("DISTINCT ") }
            try expressionList(arguments, depth: depth + 2)
            try listSize(terms.count); try write(" ORDER BY ")
            for (index, term) in terms.enumerated() {
                if index != 0 { try write(", ") }
                try visit(); try expression(term.expression, depth: depth + 1)
                if let direction = term.direction { try write(" "); try write(direction.rawValue) }
                if let nulls = term.nulls {
                    guard profile.admits(.nullsOrdering) else { throw .unsupportedFeature(.nullsOrdering) }
                    try write(" NULLS "); try write(nulls.rawValue)
                }
            }
            try write(")")
        case .aggregateFilter(let aggregate, let predicate):
            guard profile.admits(.aggregateFilter) else { throw .unsupportedFeature(.aggregateFilter) }
            try write("("); try expression(aggregate, depth: depth + 1)
            try write(" FILTER (WHERE "); try expression(predicate, depth: depth + 1); try write("))")
        case .windowFunction(let function, let spec):
            guard profile.admits(.inlineWindows) else { throw .unsupportedFeature(.inlineWindows) }
            try write("("); try write(function.rawValue); try write("() OVER ")
            try windowSpec(spec, depth: depth + 1); try write(")")
        case .windowNtile(let buckets, let spec):
            guard profile.admits(.inlineWindows) else { throw .unsupportedFeature(.inlineWindows) }
            try write("(ntile("); try expression(buckets, depth: depth + 1); try write(") OVER ")
            try windowSpec(spec, depth: depth + 1); try write(")")
        case .windowValue(let call, let spec):
            guard profile.admits(.inlineWindows) else { throw .unsupportedFeature(.inlineWindows) }
            try write("("); try write(call.sqlName); try write("(")
            try expressionList(call.arguments, depth: depth + 1); try write(") OVER ")
            try windowSpec(spec, depth: depth + 1); try write(")")
        case .aggregateWindow(let aggregate, let predicate, let spec):
            guard profile.admits(.inlineWindows) else { throw .unsupportedFeature(.inlineWindows) }
            try write("("); try expression(aggregate, depth: depth + 1)
            if let predicate {
                guard profile.admits(.aggregateFilter) else { throw .unsupportedFeature(.aggregateFilter) }
                try write(" FILTER (WHERE "); try expression(predicate, depth: depth + 1); try write(")")
            }
            try write(" OVER "); try windowSpec(spec, depth: depth + 1); try write(")")
        case .namedWindowFunction(let function, let name):
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            try write("("); try write(function.rawValue); try write("() OVER ")
            try windowName(name, depth: depth + 1); try write(")")
        case .namedWindowNtile(let buckets, let name):
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            try write("(ntile("); try expression(buckets, depth: depth + 1); try write(") OVER ")
            try windowName(name, depth: depth + 1); try write(")")
        case .namedWindowValue(let call, let name):
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            try write("("); try write(call.sqlName); try write("("); try expressionList(call.arguments, depth: depth + 1)
            try write(") OVER "); try windowName(name, depth: depth + 1); try write(")")
        case .namedAggregateWindow(let aggregate, let predicate, let name):
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            try write("("); try expression(aggregate, depth: depth + 1)
            if let predicate {
                guard profile.admits(.aggregateFilter) else { throw .unsupportedFeature(.aggregateFilter) }
                try write(" FILTER (WHERE "); try expression(predicate, depth: depth + 1); try write(")")
            }
            try write(" OVER "); try windowName(name, depth: depth + 1); try write(")")
        case .countAll: try write("count(*)")
        case .grouped(let child):
            try write("("); try expression(child, depth: depth + 1); try write(")")
        }
    }

    private mutating func expressionList(_ values: [Expression], depth: Int = 1) throws(SQLError) {
        try listSize(values.count)
        for (index, value) in values.enumerated() {
            if index != 0 { try write(", ") }
            try expression(value, depth: depth)
        }
    }

    private mutating func jsonTable(_ function: JSONTableFunction, arguments: [Expression], alias: Identifier, depth: Int) throws(SQLError) {
        guard profile.admits(.jsonTableFunctions) else { throw .unsupportedFeature(.jsonTableFunctions) }
        guard function.accepts(arguments.count) else { throw .invalidJSONTableFunctionArity(function) }
        try write(function.rawValue); try write("("); try expressionList(arguments, depth: depth)
        try write(") AS "); try identifier(alias)
    }

    private mutating func fts5Table(_ table: QualifiedName, query: Expression, alias: Identifier, depth: Int) throws(SQLError) {
        guard profile.admits(.fts5TableQuery) else { throw .unsupportedFeature(.fts5TableQuery) }
        try qualified(table, role: .table); try write("("); try expression(query, depth: depth)
        try write(") AS "); try identifier(alias)
    }

    /// Table and column are provider name arguments: SQL text, never bindings.
    private mutating func vectorScan(_ scan: SQLiteVectorScan, alias: Identifier, depth: Int) throws(SQLError) {
        guard profile.admits(.sqliteVectorScan) else { throw .unsupportedFeature(.sqliteVectorScan) }
        try write(scan.function.rawValue); try write("(")
        try quoted(scan.table.rawValue, quote: 39, nulError: .nulInIdentifier); try write(", ")
        try quoted(scan.column.rawValue, quote: 39, nulError: .nulInIdentifier); try write(", ")
        try expressionList(scan.arguments, depth: depth)
        try write(") AS "); try identifier(alias)
    }

    private mutating func row(_ value: RowValue, depth: Int) throws(SQLError) {
        guard depth <= limits.depth else { throw .limitExceeded(.depth) }
        try visit()
        try listSize(value.elements.count)
        try write("(")
        try expressionList(value.elements, depth: depth + 1)
        try write(")")
    }

    private mutating func windowSpec(_ spec: WindowSpec, depth: Int) throws(SQLError) {
        guard depth <= limits.depth else { throw .limitExceeded(.depth) }
        try visit(); try write("(")
        if let base = spec.base {
            guard profile.admits(.namedWindows) else { throw .unsupportedFeature(.namedWindows) }
            try identifier(base)
        }
        if !spec.partitionBy.isEmpty {
            if spec.base != nil { try write(" ") }
            try write("PARTITION BY "); try expressionList(spec.partitionBy, depth: depth + 1)
        }
        if !spec.orderBy.isEmpty {
            if spec.base != nil || !spec.partitionBy.isEmpty { try write(" ") }
            try listSize(spec.orderBy.count); try write("ORDER BY ")
            for (index, term) in spec.orderBy.enumerated() {
                if index != 0 { try write(", ") }
                try visit(); try expression(term.expression, depth: depth + 1)
                if let direction = term.direction { try write(" "); try write(direction.rawValue) }
                if let nulls = term.nulls {
                    guard profile.admits(.nullsOrdering) else { throw .unsupportedFeature(.nullsOrdering) }
                    try write(" NULLS "); try write(nulls.rawValue)
                }
            }
        }
        if let frame = spec.frame {
            guard profile.admits(.windowFrames) else { throw .unsupportedFeature(.windowFrames) }
            if spec.base != nil || !spec.partitionBy.isEmpty || !spec.orderBy.isEmpty { try write(" ") }
            try windowFrame(frame, depth: depth + 1)
        }
        try write(")")
    }

    private mutating func windowName(_ name: Identifier, depth: Int) throws(SQLError) {
        guard depth <= limits.depth else { throw .limitExceeded(.depth) }
        try visit(); try identifier(name)
    }

    private mutating func windowFrame(_ frame: WindowFrame, depth: Int) throws(SQLError) {
        guard depth <= limits.depth else { throw .limitExceeded(.depth) }
        try visit(); try write(frame.unit.rawValue); try write(" ")
        if let end = frame.end {
            try write("BETWEEN "); try windowBoundary(frame.start, depth: depth)
            try write(" AND "); try windowBoundary(end, depth: depth)
        } else {
            try windowBoundary(frame.start, depth: depth)
        }
        if let exclusion = frame.exclusion { try write(" EXCLUDE "); try write(exclusion.rawValue) }
    }

    private mutating func windowBoundary(_ boundary: WindowFrameBoundary, depth: Int) throws(SQLError) {
        try visit()
        switch boundary {
        case .unboundedPreceding: try write("UNBOUNDED PRECEDING")
        case .preceding(let offset): try expression(offset, depth: depth + 1); try write(" PRECEDING")
        case .currentRow: try write("CURRENT ROW")
        case .following(let offset): try expression(offset, depth: depth + 1); try write(" FOLLOWING")
        case .unboundedFollowing: try write("UNBOUNDED FOLLOWING")
        }
    }

    private mutating func table(_ table: TableReference) throws(SQLError) {
        try visit()
        try qualified(table.name, role: .table)
        if let alias = table.alias { try write(" AS "); try identifier(alias) }
        if let index = table.index {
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
            try write(String(value))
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
