import Foundation
import SQL
import Testing

private struct FunctionLedger: Decodable {
    struct Entry: Decodable {
        let `case`: String
        let sql: String
        let min: Int
        let max: Int?
        let distinct: Bool
        let secondArgument: String?
    }
    struct SpecialForm: Decodable {
        let sql: String
        let factory: String
        let expressionArguments: Int
    }
    let functions: [Entry]
    let specialForms: [SpecialForm]
}

private struct F2AFunctionLedger: Decodable {
    let functions: [FunctionLedger.Entry]
}

@Test
func f2aFunctionSignaturesMatchRegisteredArityAndProfile() throws {
    let functions: [String: SQLFunction] = [
        "ifNull": .ifNull, "substring": .substring, "octetLength": .octetLength,
        "instr": .instr, "replace": .replace, "trim": .trim, "leftTrim": .leftTrim,
        "rightTrim": .rightTrim, "unicode": .unicode, "unhex": .unhex, "quote": .quote,
        "character": .character, "format": .format, "concat": .concat, "concatWS": .concatWS,
        "round": .round, "sign": .sign, "iif": .iif, "ifFunction": .ifFunction,
        "randomValue": .randomValue, "randomBlob": .randomBlob, "zeroBlob": .zeroBlob,
        "changes": .changes, "totalChanges": .totalChanges, "lastInsertRowID": .lastInsertRowID,
        "sqliteVersion": .sqliteVersion, "sqliteSourceID": .sqliteSourceID,
        "sqliteCompileOptionGet": .sqliteCompileOptionGet, "sqliteCompileOptionUsed": .sqliteCompileOptionUsed,
        "date": .date, "time": .time, "dateTime": .dateTime, "julianDay": .julianDay,
        "unixEpoch": .unixEpoch, "strftime": .strftime, "timeDiff": .timeDiff,
        "likelihood": .likelihood, "likely": .likely, "unlikely": .unlikely,
    ]
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Specification/F2A-FUNCTIONS.json"))
    let entries = try JSONDecoder().decode(F2AFunctionLedger.self, from: data).functions
    #expect(Set(entries.map(\.case)) == Set(functions.keys))
    #expect(entries.count == functions.count)
    let one = SQL.Expression.literal(.integer(1))
    for entry in entries {
        guard let function = functions[entry.case], entry.min >= 0,
              entry.min < SyntaxLimits.maximumClauseItems,
              entry.max == nil || (entry.max! >= entry.min && entry.max! < SyntaxLimits.maximumClauseItems) else {
            Issue.record("Invalid F2A function registration: \(entry.case)")
            continue
        }
        #expect(!entry.distinct)
        if entry.case == "likelihood" {
            #expect(entry.secondArgument == "nonnegative finite REAL literal from 0.0 through 1.0")
        } else {
            #expect(entry.secondArgument == nil)
        }
        #expect(function.sqlName == entry.sql)
        var counts = Set([0, 1, 2, 3, 4, entry.min])
        if entry.min > 0 { counts.insert(entry.min - 1) }
        if let maximum = entry.max {
            counts.insert(maximum)
            counts.insert(maximum + 1)
        } else {
            counts.insert(16)
            counts.insert(SyntaxLimits.maximumClauseItems)
        }
        for count in counts.sorted() {
            var args = Array(repeating: one, count: count)
            if entry.case == "likelihood" && count >= 2 { args[1] = .literal(.real(0.5)) }
            let valid = count >= entry.min && (entry.max == nil || count <= entry.max!)
            let query = Select([.expression(.call(function, args), alias: nil)])
            #expect(throws: SQLError.unsupportedFeature(.scalarFunctions)) { try query.emit() }
            if valid {
                var spellings = Array(repeating: "1", count: count)
                if entry.case == "likelihood" && count >= 2 { spellings[1] = "0.5" }
                let expected = spellings.joined(separator: ", ")
                #expect(try query.emit(profile: .f2a).sql == "SELECT \(entry.sql)(\(expected))")
                let distinct = Select([.expression(.call(function, args, distinct: true), alias: nil)])
                #expect(throws: SQLError.invalidDistinctFunction(function)) { try distinct.emit(profile: .f2a) }
            } else {
                #expect(throws: SQLError.invalidFunctionArity(function)) { try query.emit(profile: .f2a) }
            }
        }
    }
}

@Test
func f1FunctionSignaturesMatchRegisteredArityAndDistinctBehavior() throws {
    let functions: [String: SQLFunction] = [
        "count": .count, "sum": .sum, "total": .total, "average": .average,
        "minimum": .minimum, "maximum": .maximum, "length": .length,
        "lower": .lower, "upper": .upper, "absolute": .absolute,
        "coalesce": .coalesce, "nullIf": .nullIf, "typeOf": .typeOf, "hex": .hex,
    ]
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Specification/F1-FUNCTIONS.json"))
    let ledger = try JSONDecoder().decode(FunctionLedger.self, from: data)
    let entries = ledger.functions
    #expect(Set(entries.map(\.case)) == Set(functions.keys))
    #expect(entries.count == functions.count)
    let one = SQL.Expression.literal(.integer(1))
    for entry in entries {
        guard let function = functions[entry.case] else {
            Issue.record("Unknown registered function: \(entry.case)")
            continue
        }
        guard entry.min >= 1, entry.min < SyntaxLimits.maximumClauseItems,
              entry.max == nil || (entry.max! >= entry.min && entry.max! < SyntaxLimits.maximumClauseItems) else {
            Issue.record("Invalid signature bounds: \(entry.case)")
            continue
        }
        #expect(function.sqlName == entry.sql)
        var counts = Set([0, 1, 2, 3, entry.min - 1, entry.min])
        if let maximum = entry.max {
            counts.insert(maximum)
            counts.insert(maximum + 1)
        } else {
            counts.insert(16)
            counts.insert(SyntaxLimits.maximumClauseItems)
        }
        for count in counts.sorted() {
            let args = Array(repeating: one, count: count)
            let valid = count >= entry.min && (entry.max == nil || count <= entry.max!)
            let query = Select([.expression(.call(function, args), alias: nil)])
            if valid {
                let expected = Array(repeating: "1", count: count).joined(separator: ", ")
                #expect(try query.emit().sql == "SELECT \(entry.sql)(\(expected))")
            } else {
                #expect(throws: SQLError.invalidFunctionArity(function)) { try query.emit() }
            }
            let distinct = Select([.expression(.call(function, args, distinct: true), alias: nil)])
            if !valid {
                #expect(throws: SQLError.invalidFunctionArity(function)) { try distinct.emit() }
            } else if entry.distinct && count == 1 {
                #expect(try distinct.emit().sql == "SELECT \(entry.sql)(DISTINCT 1)")
            } else {
                #expect(throws: SQLError.invalidDistinctFunction(function)) { try distinct.emit() }
            }
        }
    }
    #expect(ledger.specialForms.count == 1)
    if let special = ledger.specialForms.first {
        #expect(special.factory == "Expression.countAll")
        #expect(special.expressionArguments == 0)
        #expect(try Select([.expression(.countAll(), alias: nil)]).emit().sql == "SELECT \(special.sql)")
    }
}
