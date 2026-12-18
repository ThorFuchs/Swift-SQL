import Dispatch
import Foundation
import SQL
#if ALLOCATION_WINDOW
import AllocationWindow
#endif

// A and C are the same independent reference builders used by the typecheck benchmark.
func makeQuery(_ variant: String, _ count: Int) throws -> Select {
    let shared = Literal(.integer(9)).subtracting(Literal(.integer(4)).subtracting(Literal(.integer(1))))
    switch variant {
    case "A-list":
        return try listSelect {
            for i in 0..<count {
                if i.isMultiple(of: 2) { Bind(.integer(Int64(i))) }
                else { shared.as("s") }
            }
        }
    case "B-pack":
        return Select {
            for i in 0..<count {
                if i.isMultiple(of: 2) { Bind(.integer(Int64(i))) }
                else { shared.as("s") }
            }
        }
    case "C-partial":
        return try partialSelect {
            for i in 0..<count {
                if i.isMultiple(of: 2) { Bind(.integer(Int64(i))) }
                else { shared.as("s") }
            }
        }
    default: fatalError("unknown variant")
    }
}

func checkLimit(_ variant: String) throws {
    let admitted = try makeQuery(variant, SyntaxLimits.maximumClauseItems)
    precondition(admitted.projection.count == SyntaxLimits.maximumClauseItems)
    let maximum = try admitted.emit(limits: SQLLimits(bindings: SyntaxLimits.maximumClauseItems))
    precondition(maximum.bindings.count == SyntaxLimits.maximumClauseItems / 2)
    do {
        let query = try makeQuery(variant, SyntaxLimits.maximumClauseItems + 1)
        _ = try query.emit()
        fatalError("expected clause limit")
    } catch let error as SQLError {
        precondition(error == .limitExceeded(.clauseItems))
    }
}

let args = CommandLine.arguments
precondition(args.count == 5 || (args.count == 6 && args[5] == "limit"))
let variant = args[1]
let count = Int(args[2])!
let iterations = Int(args[3])!
let mode = args[4]
precondition([20, 100, 500].contains(count) && iterations > 0)
precondition(mode == "construct-and-emit" || mode == "emit-reused")
let limitChecked = args.count == 6
if limitChecked { try checkLimit(variant) }
let referenceSQL = "SELECT " + (0..<count).map { i in
    i.isMultiple(of: 2) ? "?\(i / 2 + 1)" : "(9 - (4 - 1)) AS \"s\""
}.joined(separator: ", ")
let referenceBindings: [SQLValue] = (0..<count).filter { $0.isMultiple(of: 2) }.map { .integer(Int64($0)) }
let query = try makeQuery(variant, count)
let reference = try query.emit()
precondition(reference.sql == referenceSQL && reference.bindings == referenceBindings)
// Warm up the same query before measuring. No native SQLite execution is timed.
for _ in 0..<5 { _ = try query.emit() }
var checksum = 0
let start = DispatchTime.now().uptimeNanoseconds
#if ALLOCATION_WINDOW
precondition(swift_sql_window_begin() == 1)
#endif
for _ in 0..<iterations {
    let item = mode == "emit-reused" ? query : try makeQuery(variant, count)
    let rendered = try item.emit()
    checksum += rendered.sql.utf8.count + rendered.bindings.count
}
#if ALLOCATION_WINDOW
precondition(swift_sql_window_end() == 1)
#endif
let elapsed = DispatchTime.now().uptimeNanoseconds - start
precondition(checksum == iterations * (referenceSQL.utf8.count + referenceBindings.count))
let result: [String: Any] = ["variant": variant, "children": count, "iterations": iterations,
                             "mode": mode, "elapsedNanoseconds": elapsed, "checksum": checksum,
                             "sqlBytes": referenceSQL.utf8.count, "bindings": referenceBindings.count, "limitChecked": limitChecked]
let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
print(String(decoding: data, as: UTF8.self))
