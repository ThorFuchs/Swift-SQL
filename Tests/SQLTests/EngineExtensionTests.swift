import SQL
import Testing

@Test
func mathFunctionsCheckArityAndProfile() throws {
    let x = Expression.bind(.real(16))
    let query = Select {
        Expression.call(.sqrt, [x])
        Expression.call(.log, [.literal(.integer(2)), .literal(.integer(8))])
        Expression.call(.pi, [])
    }
    let result = try query.emit(profile: .engineExtensions)
    #expect(result.sql == "SELECT sqrt(?1), log(2, 8), pi()")
    #expect(result.bindings == [.real(16)])
    #expect(throws: SQLError.unsupportedFeature(.mathFunctions)) { try query.emit(profile: .f3c) }
    #expect(try query.emit(profile: .sqliteVector).sql == result.sql)
    for function in MathFunction.allCases {
        let arity = function == .pi ? 0 : [.atan2, .mod, .pow, .power, .log].contains(function) ? 2 : 1
        let arguments = Array(repeating: Expression.literal(.integer(1)), count: arity)
        #expect(try Select { Expression.call(function, arguments) }.emit(profile: .engineExtensions).sql.hasPrefix("SELECT \(function.rawValue)("))
        #expect(throws: SQLError.invalidMathFunctionArity(function)) {
            try Select { Expression.call(function, arguments + [.literal(.integer(1))]) }.emit(profile: .engineExtensions)
        }
    }
    #expect(throws: SQLError.invalidMathFunctionArity(.sqrt)) { try Select { Expression.call(.sqrt, []) }.emit(profile: .engineExtensions) }
}

@Test
func percentileAggregatesComposeWithFilterAndWindows() throws {
    let value = Expression.column(QualifiedName("v"))
    let median = AggregateCall.median(value)
    let query = Select {
        median
        AggregateCall.percentile(.percentile, value, .bind(.integer(25)))
        AggregateCall.percentile(.continuous, value, .literal(.real(0.5))).filter(value.eq(Expression.literal(.integer(1))))
        AggregateCall.percentile(.discrete, value, .literal(.real(0.5))).over(WindowSpec())
    }.from(TableReference(QualifiedName("t")))
    let result = try query.emit(profile: .engineExtensions)
    #expect(result.sql == "SELECT median(\"v\"), percentile(\"v\", ?1), (percentile_cont(\"v\", 0.5) FILTER (WHERE (\"v\" = 1))), (percentile_disc(\"v\", 0.5) OVER ()) FROM \"t\"")
    #expect(result.bindings == [.integer(25)])
    #expect(throws: SQLError.unsupportedFeature(.percentileAggregates)) { try Select { median }.emit(profile: .f3c) }
    #expect(throws: SQLError.invalidAggregateOrdering) {
        try Select { median.ordered(by: [WindowOrdering(value)]) }.emit(profile: .engineExtensions)
    }
}

@Test
func rtreeTablesCheckShapeRolesAndProfile() throws {
    let dimensions = [
        RTreeDimension(minimum: Identifier("min_x"), maximum: Identifier("max_x")),
        RTreeDimension(minimum: Identifier("min\"y"), maximum: Identifier("max_y")),
    ]
    let table = SchemaVirtualTable(QualifiedName([Identifier("main"), Identifier("boxes")]),
                                   using: .rtree(id: Identifier("id"), dimensions: dimensions, auxiliary: [Identifier("label")]),
                                   ifNotExists: true)
    let result = try table.emit(profile: .engineExtensions)
    #expect(result.sql == "CREATE VIRTUAL TABLE IF NOT EXISTS \"main\".\"boxes\" USING rtree(\"id\", \"min_x\", \"max_x\", \"min\"\"y\", \"max_y\", +\"label\")")
    #expect(result.bindings.isEmpty)
    // One node each for the statement, the name, the id, four bounds and one auxiliary column.
    #expect(throws: Never.self) { try table.emit(profile: .engineExtensions, limits: SQLLimits(nodes: 8)) }
    #expect(throws: SQLError.limitExceeded(.nodes)) { try table.emit(profile: .engineExtensions, limits: SQLLimits(nodes: 7)) }
    #expect(throws: SQLError.limitExceeded(.clauseItems)) { try table.emit(profile: .engineExtensions, limits: SQLLimits(clauseItems: 5)) }
    #expect(throws: SQLError.unsupportedFeature(.schemaVirtualTableRTree)) { try table.emit(profile: .f3c) }

    let integer = SchemaVirtualTable(QualifiedName("tiles"), using: .rtree(id: Identifier("id"), dimensions: [dimensions[0]], coordinates: .int32))
    #expect(try integer.emit(profile: .engineExtensions).sql == "CREATE VIRTUAL TABLE \"tiles\" USING rtree_i32(\"id\", \"min_x\", \"max_x\")")

    let six = Array(repeating: dimensions[0], count: 6)
    #expect(throws: SQLError.invalidRTreeShape) { try SchemaVirtualTable(QualifiedName("t"), using: .rtree(id: Identifier("id"), dimensions: [])).emit(profile: .engineExtensions) }
    #expect(throws: SQLError.invalidRTreeShape) { try SchemaVirtualTable(QualifiedName("t"), using: .rtree(id: Identifier("id"), dimensions: six)).emit(profile: .engineExtensions) }
    let auxiliary = (0..<97).map { Identifier("a\($0)") }
    #expect(throws: Never.self) { try SchemaVirtualTable(QualifiedName("t"), using: .rtree(id: Identifier("id"), dimensions: [dimensions[0]], auxiliary: auxiliary)).emit(profile: .engineExtensions) }
    #expect(throws: SQLError.invalidRTreeShape) { try SchemaVirtualTable(QualifiedName("t"), using: .rtree(id: Identifier("id"), dimensions: [dimensions[0]], auxiliary: auxiliary + [Identifier("z")])).emit(profile: .engineExtensions) }
    #expect(throws: SQLError.nulInIdentifier) { try SchemaVirtualTable(QualifiedName("t"), using: .rtree(id: Identifier("i\0d"), dimensions: [dimensions[0]])).emit(profile: .engineExtensions) }
}
