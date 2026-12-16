import SQL
import Testing

@Test func aggregation() throws {
    let d = Table("docs").aliased(as: "d")
    let q = Select { d.column("category"); countAll().aliased(as: "n"); sum(d.column("sz")) }
        .from(d).where { d.column("status").eq(Bind("active")) }.groupBy { d.column("category") }
        .having { countAll().gt(Bind(Int64(1))) }.orderBy { d.column("category").asc() }
    let r = try q.emit(profile: .sqlite35401)
    #expect(r.sql == "SELECT \"d\".\"category\", COUNT(*) AS \"n\", SUM(\"d\".\"sz\") FROM \"docs\" AS \"d\" WHERE (\"d\".\"status\" = ?) GROUP BY \"d\".\"category\" HAVING (COUNT(*) > ?) ORDER BY \"d\".\"category\" ASC")
    #expect(r.bindings == [.text("active"), .integer(1)])
}
@Test func builderComposition() throws {
    let t = Table("x")
    for flag in [true, false] {
        for names in [[], ["a", "b"]] {
            let q = Select {
                t.column("id")
                if flag { countAll() } else { t.star }
                if flag { Bind("x") }
                for n in names { t.column(n) }
            }
            let expected: [SelectionItem] = [.expression(t.column("id"), alias: nil), flag ? .expression(.countAll, alias: nil) : t.star] + (flag ? [.expression(.bind(.text("x")), alias: nil)] : []) + names.map { .expression(t.column($0), alias: nil) }
            #expect(q == Select(items: expected))
            #expect(try q.emit(profile: .sqlite35401) == Select(items: expected).emit(profile: .sqlite35401))
        }
    }
}
@Test func exactIdentity() throws {
    #expect(Identifier("é") != Identifier("e\u{301}"))
    #expect(SQLValue.text("é") != .text("e\u{301}"))
    #expect(SQLValue.real(-0.0) != .real(0.0))
    let q = Select { Bind("a\0b"); Expr.literal(.text("O'Brien")); Expr.literal(.blob([0,255])); Expr.column([Identifier("a.b"), Identifier("a\"b")]) }
    let r = try q.emit(profile: .sqlite35401)
    #expect(r.sql == "SELECT ?, 'O''Brien', X'00FF', \"a.b\".\"a\"\"b\"")
    #expect(r.bindings == [.text("a\0b")])
}
@Test func explicitSemantics() throws {
    let n = Expr.literal(.null)
    let q = Select { n.eq(n); n.isNull(); Expr.inList(n, [], negated: true); Expr.binary(.multiply, .binary(.add, .literal(.integer(2)), .literal(.integer(3))), .literal(.integer(4))) }
    #expect(try q.emit(profile: .sqlite35401).sql == "SELECT (NULL = NULL), (NULL IS NULL), (NULL NOT IN ()), ((2 + 3) * 4)")
}
@Test func typedFieldsAndJoin() throws {
    struct Docs: Sendable { let id = Field<Int64>("id"); let title = Field<String>("title") }
    let d = TableRef(Table("docs"), fields: Docs()).aliased(as: "d")
    let n = Table("notes").aliased(as: "n")
    let id: ColumnRef<Int64> = d.id
    let q = Select { id; d.title }.from(d).join(.init(n, kind: .left, constraint: .on(id.eq(n.column("doc_id")))))
        .where { n.column("body").eq(Bind("keep")) }
    #expect(try q.emit(profile: .sqlite35401).sql == "SELECT \"d\".\"id\", \"d\".\"title\" FROM \"docs\" AS \"d\" LEFT JOIN \"notes\" AS \"n\" ON (\"d\".\"id\" = \"n\".\"doc_id\") WHERE (\"n\".\"body\" = ?)")
}
@Test func failures() throws {
    let q = Select { Bind(Int64(1)) }
    #expect(throws: EmissionError.emptyProjection) { try Select {}.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.duplicateClause(.where)) { try q.where { Bind(Int64(1)) }.where { Bind(Int64(2)) }.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.offsetWithoutLimit) { try q.offset(Bind(Int64(2))).emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.invalidIdentifier) { try Select { Expr.column([Identifier("bad\0name")]) }.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.invalidLiteral) { try Select { Expr.literal(.text("a\0b")) }.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.nonFiniteReal) { try Select { Bind(Double.nan) }.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.invalidArity) { try Select { Expr.call(.sum, []) }.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.invalidJoin) { try q.join(.init(Table("x"), kind: .left, constraint: .none)).emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.emptyGrouping) { try q.groupBy {}.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.emptyOrdering) { try q.orderBy {}.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.unsupportedFeature("NULLS FIRST/LAST")) { try q.orderBy { Expr.literal(.null).asc().nullsLast() }.emit(profile: .init(sqliteVersionNumber: 3_029_000)) }
}
@Test func boundedEmission() throws {
    let q = Select { Bind("abc") }
    #expect(throws: EmissionError.sqlBytes) { try q.emit(profile: .sqlite35401, limits: .init(sqlBytes: 7)) }
    #expect(throws: EmissionError.binds) { try q.emit(profile: .sqlite35401, limits: .init(binds: 0)) }
    #expect(throws: EmissionError.bindBytes) { try q.emit(profile: .sqlite35401, limits: .init(bindBytes: 2)) }
    #expect(throws: EmissionError.nodes) { try q.emit(profile: .sqlite35401, limits: .init(nodes: 2)) }
    var e = Expr.literal(.integer(1)); for _ in 0..<300 { e = .unary(.negative, e) }
    let deep = Select(items: [.expression(e, alias: nil)])
    #expect(throws: EmissionError.depth) { try deep.emit(profile: .sqlite35401) }
    #expect(throws: EmissionError.invalidLimits) { try q.emit(profile: .sqlite35401, limits: .init(depth: Int.max)) }
}
