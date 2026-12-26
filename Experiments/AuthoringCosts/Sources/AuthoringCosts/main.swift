import CAllocations
import SQL

/// Counters around one call. Nothing else runs in this process.
func counted<Result>(_ body: () throws -> Result) rethrows -> (Result, AllocationCounts) {
    let before = allocations_now()
    let result = try body()
    let after = allocations_now()
    return (result, AllocationCounts(
        requests: after.requests - before.requests, bytes: after.bytes - before.bytes,
        inUse: after.inUse &- before.inUse))
}

/// Nanoseconds per call, median, fastest and slowest of the rounds.
func timed(_ body: () throws -> Void) rethrows -> (median: Double, fastest: Double, slowest: Double) {
    let clock = ContinuousClock()
    func nanoseconds(_ calls: Int) throws -> Double {
        let duration = try clock.measure { for _ in 0..<calls { try body() } }
        return Double(duration.components.seconds) * 1e9 + Double(duration.components.attoseconds) / 1e9
    }
    // Enough calls for about five milliseconds per round.
    var calls = 1
    while try nanoseconds(calls) < 5e6 { calls *= 2 }
    let rounds = try (0..<7).map { _ in try nanoseconds(calls) / Double(calls) }.sorted()
    return (rounds[3], rounds[0], rounds[6])
}

/// Unlike `precondition`, it names the shape in an optimized build too.
func require(_ condition: Bool, _ message: @autoclosure () -> String = "a shape changed between two calls") {
    if !condition { fatalError(message()) }
}

func tenths(_ value: Double) -> Double { Double(Int(value * 10 + 0.5)) / 10 }

@inline(never) func keep<Value>(_ value: borrowing Value) {}

var first = true
var reference: [String: String] = [:]

/// Measures one shape. `sameAs` names an earlier shape that has to emit the same statement.
@MainActor func record<S: Statement>(
    _ name: String, _ size: Int = 1, bindings: Int, sameAs: String? = nil, _ make: () throws -> S
) throws {
    // The first use of a type or a lazy table allocates once per process; that isn't the shape's cost.
    let expected = try make().output()
    require(expected.bindings.count == bindings, "\(name): \(expected.bindings.count) bindings")
    if let sameAs { require(reference[sameAs] == expected.sql, "\(name) differs from \(sameAs)") }
    reference["\(name)/\(size)"] = expected.sql

    let (statement, built) = try counted(make)
    let (output, emitted) = try counted { try statement.output() }
    require(output.sql == expected.sql && output.bindings == expected.bindings)
    let again = try counted(make).1
    // An array can grow once more or less: its capacity follows the block the allocator returns.
    require(max(again.requests, built.requests) - min(again.requests, built.requests) <= 2, "\(name): counts vary")

    let build = try timed { keep(try make()) }
    let emit = try timed { keep(try statement.output()) }
    func times(_ value: (median: Double, fastest: Double, slowest: Double)) -> String {
        "{\"median\": \(tenths(value.median)), \"fastest\": \(tenths(value.fastest)), \"slowest\": \(tenths(value.slowest))}"
    }
    #if os(macOS)
        let held = "null"
    #else
        let held = String(built.inUse)
    #endif
    print(first ? "" : ",", terminator: "\n")
    first = false
    print("""
          {"shape": "\(name)", "size": \(size), "sqlBytes": \(output.sql.utf8.count), "bindings": \(bindings),
           "build": {"allocations": \(built.requests), "bytes": \(built.bytes), "held": \(held), "nanoseconds": \(times(build))},
           "emit": {"allocations": \(emitted.requests), "bytes": \(emitted.bytes), "nanoseconds": \(times(emit))}}
        """, terminator: "")
}

/// A statement over a limit has to fail without doing the whole work first.
@MainActor func recordRefusal(_ name: String, _ size: Int, _ expected: SQLError, _ make: () -> Select, limits: SQLLimits) {
    func attempt() {
        do {
            _ = try make().emit(limits: limits)
            fatalError("\(name) was accepted")
        } catch {
            require(error == expected, "\(name): \(error)")
        }
    }
    attempt()
    let cost = counted(attempt).1
    print(",")
    print("""
          {"shape": "\(name)", "size": \(size), "refused": "\(expected)",
           "total": {"allocations": \(cost.requests), "bytes": \(cost.bytes), "nanoseconds": {"median": \(tenths(timed(attempt).median))}}}
        """, terminator: "")
}

allocations_start()
print("[", terminator: "")
try record("lookup by id", bindings: 1, lookupByID)
try record("filtered list", bindings: 3, filteredList)
try record("report with CTE and window", bindings: 1, report)

try record("static columns, B pack", 20, bindings: 5, staticPack)
try record("static columns, A list", 20, bindings: 5, sameAs: "static columns, B pack/20", staticList)
try record("static columns, C partial", 20, bindings: 5, sameAs: "static columns, B pack/20", staticPartial)

for size in [20, 100, 500] {
    let pack = "loop, B pack/\(size)"
    try record("loop, B pack", size, bindings: size) { dynamicPack(size) }
    try record("loop, A list", size, bindings: size, sameAs: pack) { try dynamicList(size) }
    try record("loop, C partial", size, bindings: size, sameAs: pack) { try dynamicPartial(size) }
    try record("array without a builder", size, bindings: size, sameAs: pack) { directArray(size) }
    try record("IN list", size, bindings: size) { membership(size) }
    try record("shared expression", size / 2, bindings: size / 2 * 2) { sharedExpression(size / 2) }
    try record("rebuilt expression", size / 2, bindings: size / 2 * 2, sameAs: "shared expression/\(size / 2)") {
        rebuiltExpression(size / 2)
    }
}
for size in [10, 100, 300] { try record("insert rows", size, bindings: size * 3) { insertRows(size) } }
for size in [10, 50, 100] { try record("nested expression", size, bindings: 0) { nested(size) } }

recordRefusal("too many bindings", 1_000, .limitExceeded(.bindings), { dynamicPack(1_000) }, limits: .default)
recordRefusal("too many bindings, limit 10", 1_000, .limitExceeded(.bindings), { dynamicPack(1_000) },
              limits: SQLLimits(bindings: 10))
print("\n]")
