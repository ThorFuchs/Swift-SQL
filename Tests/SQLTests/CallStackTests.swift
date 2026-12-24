import class Foundation.Thread
import SQL
import Testing

/// Runs `body` on a thread with the 512 KiB stack that worker threads have on Apple
/// platforms, so that a regression shows on every platform. An overflow ends the process.
private func onWorkerSizedStack(_ body: @escaping @Sendable () -> Void) async {
    await withCheckedContinuation { done in
        let thread = Thread {
            body()
            done.resume()
        }
        thread.stackSize = 512 * 1024
        thread.start()
    }
}

/// One way to nest an expression in another.
private enum Shape: String, CaseIterable {
    case grouped, binary, function, caseBase, list, row, window, scalarSubquery, queryExists, derivedSource, commonTable

    func wrap(_ inner: Expression) -> Expression {
        let one = Expression.literal(.integer(1))
        let select = Select([.expression(inner, alias: nil)])
        switch self {
        case .grouped: return .grouped(inner)
        case .binary: return .binary(inner, .add, one)
        case .function: return .call(.coalesce, [inner, one])
        case .caseBase: return .caseExpression(base: inner, arms: [CaseArm(one, then: one)])
        case .list: return .inList(one, [inner])
        case .row: return .compareRows(RowValue([inner, one]), .equal, RowValue([one, one]))
        case .window: return .window(.rowNumber, over: WindowSpec(partitionBy: [inner]))
        case .scalarSubquery: return .scalarSubquery(select)
        case .queryExists: return .exists(.select(select))
        case .derivedSource: return .scalarSubquery(Select([.wildcard(table: nil)]).from(select, as: Identifier("d")))
        case .commonTable:
            let table = CommonTableExpression(Identifier("c"), body: .select(select))
            return .scalarSubquery(.withSelect(WithSelect([table], body: Select([.expression(one, alias: nil)]))))
        }
    }
}

@Test(arguments: Shape.allCases)
private func theDeepestAdmittedNestingFitsAWorkerThread(_ shape: Shape) async {
    await onWorkerSizedStack {
        let name = shape.rawValue
        var expression = Expression.literal(.integer(1))
        var levels = 0
        while levels < SyntaxLimits.maximumDepth {
            let next = shape.wrap(expression)
            if case .invalid(let error) = next.syntax {
                #expect(error == .limitExceeded(.depth), "\(name)")
                break
            }
            expression = next
            levels += 1
        }
        #expect(expression.depth > SyntaxLimits.maximumDepth - 5, "\(name) stopped at depth \(expression.depth)")
        do {
            let output = try Select([.expression(expression, alias: nil)]).emit(profile: .f2d)
            #expect(output.sql.utf8.count > levels, "\(name)")
        } catch {
            Issue.record("\(name): \(error)")
        }
    }
}
