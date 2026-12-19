import Dispatch
import Foundation
import SQL

// Reuse one bound expression in every projection and again in WHERE. All
// variants feed the same SQL surface; only the projection builder differs.
func makeQuery(_ variant: String, _ count: Int) throws -> Select {
    let n = Expression.column(QualifiedName("n"))
    let shared = Expression.binary(
        .binary(.bind(.integer(3)), .add, n), .multiply,
        .binary(.bind(.integer(9)), .subtract, n))
    let projected: Select
    switch variant {
    case "A-list":
        projected = try listSelect { for _ in 0..<count { shared.as("calc") } }
    case "B-pack":
        projected = Select { for _ in 0..<count { shared.as("calc") } }
    case "C-partial":
        projected = try partialSelect { for _ in 0..<count { shared.as("calc") } }
    default: fatalError("unknown variant")
    }
    return projected.from(TableReference(QualifiedName("bench")))
        .where(.binary(shared, .greaterThan, .bind(.integer(25))))
        .orderBy([n.asc()])
}

let args = CommandLine.arguments
precondition(args.count == 5)
let variant = args[1]
let count = Int(args[2])!
let iterations = Int(args[3])!
let mode = args[4]
precondition([20, 100, 300].contains(count) && iterations > 0)
precondition(["construct-and-emit", "emit-reused", "fixture"].contains(mode))
let fragments = (0..<count).map { i in
    "((?\(2 * i + 1) + \"n\") * (?\(2 * i + 2) - \"n\")) AS \"calc\""
}
let predicate = "(((?\(2 * count + 1) + \"n\") * (?\(2 * count + 2) - \"n\")) > ?\(2 * count + 3))"
let expectedSQL = "SELECT " + fragments.joined(separator: ", ") + " FROM \"bench\" WHERE " + predicate + " ORDER BY \"n\" ASC"
let expectedBindings: [SQLValue] = Array(repeating: [.integer(3), .integer(9)], count: count + 1).flatMap { $0 } + [.integer(25)]
let query = try makeQuery(variant, count)
let verified = try query.emit()
precondition(verified.sql == expectedSQL && verified.bindings == expectedBindings)
if mode == "fixture" {
    let nativeBindings = verified.bindings.map { value -> Int64 in
        guard case .integer(let number) = value else { fatalError("unexpected binding") }
        return number
    }
    let fixture: [String: Any] = ["variant": variant, "children": count, "sql": verified.sql, "bindings": nativeBindings]
    print(String(decoding: try JSONSerialization.data(withJSONObject: fixture, options: [.sortedKeys]), as: UTF8.self))
} else {
    for _ in 0..<5 { _ = try query.emit() }
    var checksum = 0
    let start = DispatchTime.now().uptimeNanoseconds
    for _ in 0..<iterations {
        let item = mode == "emit-reused" ? query : try makeQuery(variant, count)
        let rendered = try item.emit()
        checksum += rendered.sql.utf8.count + rendered.bindings.count
    }
    let elapsed = DispatchTime.now().uptimeNanoseconds - start
    precondition(checksum == iterations * (expectedSQL.utf8.count + expectedBindings.count))
    let result: [String: Any] = ["variant": variant, "children": count, "iterations": iterations,
        "mode": mode, "elapsedNanoseconds": elapsed, "checksum": checksum,
        "sqlBytes": expectedSQL.utf8.count, "bindings": expectedBindings.count]
    print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), as: UTF8.self))
}
