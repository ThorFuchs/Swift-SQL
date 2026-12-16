/// Explicit dialect syntax profile, independent of engine availability or permissions.
public struct DialectProfile: Sendable, Hashable {
    public let sqliteVersionNumber: Int
    public init(sqliteVersionNumber: Int) { self.sqliteVersionNumber = sqliteVersionNumber }
    public static let sqlite35401 = Self(sqliteVersionNumber: 3_054_001)
}
public struct EmissionLimits: Sendable, Hashable {
    public let sqlBytes: Int, nodes: Int, depth: Int, binds: Int, bindBytes: Int
    public init(sqlBytes: Int = 1_000_000, nodes: Int = 20_000, depth: Int = 128, binds: Int = 999, bindBytes: Int = 16_000_000) {
        self.sqlBytes = sqlBytes; self.nodes = nodes; self.depth = depth; self.binds = binds; self.bindBytes = bindBytes
    }
}
public enum EmissionError: Error, Sendable, Equatable {
    case invalidLimits, sqlBytes, nodes, depth, binds, bindBytes
    case invalidIdentifier, invalidLiteral, nonFiniteReal, invalidArity, invalidOrdinal
    case emptyProjection, emptyGrouping, emptyOrdering, invalidJoin, offsetWithoutLimit
    case duplicateClause(Clause), unsupportedFeature(String)
}
public struct EmittedStatement: Sendable, Hashable {
    public let sql: String
    public let bindings: [SQLValue]
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.sql.utf8.elementsEqual(rhs.sql.utf8) && lhs.bindings == rhs.bindings
    }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(sql.utf8.count); for b in sql.utf8 { hasher.combine(b) }
        hasher.combine(bindings)
    }
}

extension Select {
    /// Emits one statement and its positional bind vector. No connection is opened.
    public func emit(profile: DialectProfile, limits: EmissionLimits = .init()) throws(EmissionError) -> EmittedStatement {
        guard limits.sqlBytes > 0, limits.nodes > 0, limits.depth > 0, limits.depth <= 256,
              limits.binds >= 0, limits.bindBytes >= 0 else { throw .invalidLimits }
        var emitter = Emitter(profile: profile, limits: limits)
        try emitter.select(self)
        return .init(sql: String(decoding: emitter.bytes, as: UTF8.self), bindings: emitter.bindings)
    }
}

private struct Emitter {
    let profile: DialectProfile, limits: EmissionLimits
    var bytes: [UInt8] = [], bindings: [SQLValue] = []
    var nodeCount = 0, boundBytes = 0
    mutating func write(_ value: String) throws(EmissionError) {
        guard value.utf8.count <= limits.sqlBytes - bytes.count else { throw .sqlBytes }
        bytes.append(contentsOf: value.utf8)
    }
    mutating func byte(_ value: UInt8) throws(EmissionError) {
        guard bytes.count < limits.sqlBytes else { throw .sqlBytes }; bytes.append(value)
    }
    mutating func node(_ depth: Int) throws(EmissionError) {
        guard depth <= limits.depth else { throw .depth }
        guard nodeCount < limits.nodes else { throw .nodes }; nodeCount += 1
    }
    mutating func identifier(_ value: Identifier) throws(EmissionError) {
        let source = value.text.bytes
        guard !source.isEmpty, !source.contains(0) else { throw .invalidIdentifier }
        try byte(34)
        for b in source { try byte(b); if b == 34 { try byte(b) } }
        try byte(34)
    }
    mutating func qualified(_ values: [Identifier]) throws(EmissionError) {
        guard (1...3).contains(values.count) else { throw .invalidIdentifier }
        for (i, v) in values.enumerated() { if i > 0 { try byte(46) }; try identifier(v) }
    }
    func validate(_ value: SQLValue) throws(EmissionError) {
        if case .realBits(let bits) = value, !Double(bitPattern: bits).isFinite { throw .nonFiniteReal }
    }
    mutating func binding(_ value: SQLValue) throws(EmissionError) {
        try validate(value)
        let length: Int = switch value { case .null: 0; case .integer, .realBits: 8; case .text(let s): s.bytes.count; case .blob(let b): b.count }
        guard bindings.count < limits.binds else { throw .binds }
        guard length <= limits.bindBytes - boundBytes else { throw .bindBytes }
        try byte(63); bindings.append(value); boundBytes += length
    }
    mutating func literal(_ value: SQLValue) throws(EmissionError) {
        try validate(value)
        switch value {
        case .null: try write("NULL")
        case .integer(let n): try write(String(n))
        case .realBits(let bits): try write(String(Double(bitPattern: bits)))
        case .text(let s):
            guard !s.bytes.contains(0) else { throw .invalidLiteral }
            try byte(39); for b in s.bytes { try byte(b); if b == 39 { try byte(b) } }; try byte(39)
        case .blob(let data):
            let digits: [UInt8] = Array("0123456789ABCDEF".utf8)
            try write("X'"); for b in data { try byte(digits[Int(b >> 4)]); try byte(digits[Int(b & 15)]) }; try byte(39)
        }
    }
    mutating func expr(_ e: Expr, _ depth: Int) throws(EmissionError) {
        try node(depth)
        switch e {
        case .column(let names): try qualified(names)
        case .bind(let value): try binding(value)
        case .literal(let value): try literal(value)
        case .binary(let op, let lhs, let rhs):
            try byte(40); try expr(lhs, depth + 1); try write(" " + op.rawValue + " "); try expr(rhs, depth + 1); try byte(41)
        case .unary(let op, let child):
            try byte(40)
            switch op {
            case .isNull, .isNotNull: try expr(child, depth + 1); try write(" " + op.rawValue)
            default: try write(op.rawValue + " "); try expr(child, depth + 1)
            }; try byte(41)
        case .between(let x, let low, let high, let negated):
            try byte(40); try expr(x, depth + 1); try write(negated ? " NOT BETWEEN " : " BETWEEN "); try expr(low, depth + 1); try write(" AND "); try expr(high, depth + 1); try byte(41)
        case .inList(let x, let list, let negated):
            try byte(40); try expr(x, depth + 1); try write(negated ? " NOT IN (" : " IN ("); try expressions(list, depth + 1); try write("))")
        case .call(let function, let args):
            guard function.arity.contains(args.count) else { throw .invalidArity }
            try write(function.rawValue + "("); try expressions(args, depth + 1); try byte(41)
        case .countAll: try write("COUNT(*)")
        }
    }
    mutating func expressions(_ list: [Expr], _ depth: Int) throws(EmissionError) {
        for (i, item) in list.enumerated() { if i > 0 { try write(", ") }; try expr(item, depth) }
    }
    mutating func table(_ t: Table) throws(EmissionError) {
        try node(1); if let schema = t.schema { try identifier(schema); try byte(46) }; try identifier(t.name)
        if let alias = t.alias { try write(" AS "); try identifier(alias) }
    }
    mutating func select(_ q: Select) throws(EmissionError) {
        if let d = q.duplicate { throw .duplicateClause(d) }
        guard !q.projection.isEmpty else { throw .emptyProjection }
        guard q.groups?.isEmpty != true else { throw .emptyGrouping }
        guard q.ordering?.isEmpty != true else { throw .emptyOrdering }
        guard q.rowOffset == nil || q.rowLimit != nil else { throw .offsetWithoutLimit }
        guard q.source != nil || q.joins.isEmpty else { throw .invalidJoin }
        try node(1); try write(q.isDistinct ? "SELECT DISTINCT " : "SELECT ")
        for (i, item) in q.projection.enumerated() {
            try node(2); if i > 0 { try write(", ") }
            switch item {
            case .expression(let e, let alias): try expr(e, 3); if let alias { try write(" AS "); try identifier(alias) }
            case .star(let qualifier): if let qualifier { try identifier(qualifier); try byte(46) }; try byte(42)
            }
        }
        if let source = q.source { try write(" FROM "); try table(source) }
        for join in q.joins {
            try node(2); try write(" " + join.kind.rawValue + " "); try table(join.table)
            switch (join.kind, join.constraint) {
            case (.cross, .none): break
            case (.inner, .on(let p)), (.left, .on(let p)): try write(" ON "); try expr(p, 3)
            case (.inner, .using(let names)), (.left, .using(let names)):
                guard !names.isEmpty else { throw .invalidJoin }; try write(" USING (")
                for (i, name) in names.enumerated() { try node(3); if i > 0 { try write(", ") }; try identifier(name) }; try byte(41)
            default: throw .invalidJoin
            }
        }
        if let p = q.predicate { try write(" WHERE "); try expr(p, 2) }
        if let g = q.groups { try write(" GROUP BY "); try expressions(g, 2) }
        if let p = q.havingPredicate { try write(" HAVING "); try expr(p, 2) }
        if let terms = q.ordering {
            try write(" ORDER BY ")
            for (i, term) in terms.enumerated() {
                try node(2); if i > 0 { try write(", ") }
                switch term.key {
                case .expression(let e): try expr(e, 3)
                case .ordinal(let n): guard n > 0 else { throw .invalidOrdinal }; try write(String(n))
                }
                try write(" " + term.direction.rawValue)
                if let nullOrder = term.nullOrder {
                    guard profile.sqliteVersionNumber >= 3_030_000 else { throw .unsupportedFeature("NULLS FIRST/LAST") }
                    try write(" " + nullOrder.rawValue)
                }
            }
        }
        if let limit = q.rowLimit { try write(" LIMIT "); try expr(limit, 2) }
        if let offset = q.rowOffset { try write(" OFFSET "); try expr(offset, 2) }
    }
}
