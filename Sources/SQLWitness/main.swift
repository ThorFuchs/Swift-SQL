import Foundation
import SQL

struct BindRecord: Encodable {
    let kind: String
    let integer: Int64?
    let bits: UInt64?
    let bytes: [UInt8]?
    init(_ value: SQLValue) {
        switch value {
        case .null: kind = "null"; integer = nil; bits = nil; bytes = nil
        case .integer(let n): kind = "integer"; integer = n; bits = nil; bytes = nil
        case .realBits(let b): kind = "real"; integer = nil; bits = b; bytes = nil
        case .text(let s): kind = "text"; integer = nil; bits = nil; bytes = s.bytes
        case .blob(let b): kind = "blob"; integer = nil; bits = nil; bytes = b
        }
    }
}
struct Record: Encodable { let id: String; let sql: String; let binds: [BindRecord] }
var records: [Record] = []
@MainActor func record(_ id: String, _ q: Select) throws {
    let r = try q.emit(profile: .sqlite35401)
    records.append(.init(id: id, sql: r.sql, binds: r.bindings.map(BindRecord.init)))
}
let d = Table("docs").aliased(as: "d"), n = Table("notes").aliased(as: "n")
let id = d.column("id"), body = n.column("body"), category = d.column("category")
let joinPredicate = id.eq(n.column("doc_id"))
let null = Expr.literal(.null)
try record("aggregation", Select { category; countAll().aliased(as: "n"); sum(d.column("sz")).aliased(as: "bytes") }
    .from(d).where { d.column("status").eq(Bind("active")) }.groupBy { category }
    .having { countAll().gt(Bind(1)) }.orderBy { category.asc() })
try record("join_on", Select { id; body }.from(d)
    .join(.init(n, kind: .left, constraint: .on(and(joinPredicate, body.eq(Bind("keep")))))).orderBy { id.asc() })
try record("join_where", Select { id; body }.from(d)
    .join(.init(n, kind: .left, constraint: .on(joinPredicate))).where { body.eq(Bind("keep")) }.orderBy { id.asc() })
try record("null", Select { null.eq(null); null.isNull(); Expr.inList(null, [], negated: true); Expr.inList(.literal(.integer(3)), [.literal(.integer(1)), null], negated: true) })
try record("arithmetic", Select {
    Expr.binary(.multiply, .binary(.add, .literal(.integer(2)), .literal(.integer(3))), .literal(.integer(4)))
    Expr.binary(.divide, .literal(.integer(7)), .literal(.integer(2)))
    Expr.binary(.divide, .literal(.integer(7)), .literal(.real(2.0)))
    Expr.literal(.integer(Int64.min)); Expr.literal(.real(-0.0))
})
try record("hostile", Select { id }.from(d).where { d.column("status").eq(Bind("' OR 1=1 --")) })
try record("quoted", Select { Table("a.b").column("a\"b") }.from(Table("a.b")))
try record("storage_classes", Select { Bind(.null); Bind(Int64.min); Bind(1.25); Bind("a\0b"); Bind(.blob([0,255])); Expr.literal(.text("O'Brien")); Expr.literal(.blob([0,255])) })
try record("limit_offset", Select { id }.from(d).orderBy { id.asc() }.offset(Bind(1)).limit(Bind(2)))
try record("null_order", Select { id }.from(d).orderBy { d.column("status").asc().nullsFirst(); id.desc() })
let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
print(String(decoding: try encoder.encode(records), as: UTF8.self))
