import Foundation
import SQL

// This producer contains only concrete AST inputs and emitted results. The
// independent reference SQL and expected native rows live in sqlite_oracle.py.
private struct WireBinding: Encodable {
    let kind: String
    var integer: String? = nil
    var realBits: String? = nil
    var text: String? = nil
    var bytes: [UInt8]? = nil

    init(_ value: SQLValue) {
        switch value {
        case .null:
            kind = "null"
        case .integer(let value):
            kind = "integer"
            integer = String(value)
        case .real(let value):
            kind = "real"
            realBits = String(value.bitPattern, radix: 16)
        case .text(let value):
            kind = "text"
            text = value
        case .blob(let value):
            kind = "blob"
            bytes = value
        }
    }
}

/// Checked by Tools/duckdb_oracle.py against the rows that SQLite returned.
private struct DuckDBOutput: Encodable {
    var sql: String?
    var bindings: [WireBinding]?
    var refused: String?

    init(_ emit: () throws -> RenderedDuckDBSQL) {
        do {
            let output = try emit()
            sql = output.sql
            bindings = output.bindings.map(WireBinding.init)
        } catch {
            refused = "\(error)"
        }
    }
}

private struct Fixture: Encodable {
    let id: String
    let sql: String
    let bindings: [WireBinding]
    /// The same query under the DuckDB rules. Statements that are not queries have none.
    var duckDB: DuckDBOutput?

    init(_ id: String, _ query: Select, profile: SQLiteProfile = .baseline) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
        duckDB = DuckDBOutput { try query.emit(profile: .duckDB2) }
    }
    init(_ id: String, _ statement: SchemaVirtualTable, profile: SQLiteProfile = .f3c) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaAlter, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaIndex, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaTable, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaTableAs, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaView, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: SchemaDrop, profile: SQLiteProfile = .f3b) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ statement: Explain, profile: SQLiteProfile = .f3a) throws {
        self.id = id
        let output = try statement.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ query: Insert, profile: SQLiteProfile = .f3a) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ query: Update, profile: SQLiteProfile = .f3a) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ query: Delete, profile: SQLiteProfile = .f3a) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
    }
    init(_ id: String, _ query: CompoundSelect, profile: SQLiteProfile = .f2b) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
        duckDB = DuckDBOutput { try query.emit(profile: .duckDB2) }
    }
    init(_ id: String, _ query: ValuesQuery, profile: SQLiteProfile = .f2b) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
        duckDB = DuckDBOutput { try query.emit(profile: .duckDB2) }
    }
    init(_ id: String, _ query: WithSelect, profile: SQLiteProfile = .f2b) throws {
        self.id = id
        let output = try query.emit(profile: profile)
        sql = output.sql
        bindings = output.bindings.map(WireBinding.init)
        duckDB = DuckDBOutput { try query.emit(profile: .duckDB2) }
    }
}

private struct Document: Encodable {
    let format = "swift-sql-native-oracle-v1"
    let input = "concrete SQL AST; independent reference SQL resides in Python"
    let fixtures: [Fixture]
}

/// Little-endian FLOAT32 [1, 0].
private let vectorQuery: [UInt8] = [0, 0, 128, 63, 0, 0, 0, 0]

private func column(_ name: String) -> SQL.Expression {
    .column(QualifiedName(name))
}

private func column(_ qualifier: String, _ name: String) -> SQL.Expression {
    .column(QualifiedName([Identifier(qualifier), Identifier(name)]))
}

private func integer(_ value: Int64) -> SQL.Expression { .literal(.integer(value)) }
private func item(_ expression: SQL.Expression, as alias: String? = nil) -> Selection {
    .expression(expression, alias: alias.map(Identifier.init))
}
private let duckTexts = ValuesQuery(["Swift", "Éé", "A%b", " aB ", ""].map { [.bind(.text($0))] } + [[.literal(.null)]])
private let duckNumbers = ValuesQuery([5, -7, 0, 1, 9_007_199_254_740_993].map { [.bind(.integer($0))] } + [[.literal(.null)]])
private let duckDates = ValuesQuery([
    "2024-01-31", "2024-02-29 23:59", "1999-12-31T23:59:59.999", "1969-12-31 00:00:01", "2024-01-01 12:30:00",
].map { [.bind(.text($0))] } + [[.literal(.null)]])
private func table(_ name: String, as alias: String? = nil) -> TableReference {
    TableReference(QualifiedName(name), alias: alias.map(Identifier.init))
}

private func key(_ name: String) -> SchemaKeyColumn { SchemaKeyColumn(Identifier(name)) }

private func constrained(b: SQLDeclaredType? = .text, _ constraints: [SchemaTableConstraint], withoutRowID: Bool = false, strict: Bool = false) -> SchemaTable {
    SchemaTable(QualifiedName("tc"), columns: [SchemaColumn(Identifier("a"), type: .integer), SchemaColumn(Identifier("b"), type: b)],
                constraints: constraints, withoutRowID: withoutRowID, strict: strict)
}

private func labelled(_ n: Int64, _ label: String) -> CommonTableExpression {
    CommonTableExpression(Identifier("x"), columns: [Identifier("n"), Identifier("l")], body: .values(ValuesQuery([[.bind(.integer(n)), .bind(.text(label))]])))
}

/// Not optimized: the optimizer needs minutes for one function with this many nested values.
@_optimize(none)
private func fixtures() throws -> [Fixture] {
    let null = SQL.Expression.literal(.null)
    let a = column("a")
    let n = column("n")
    let x = column("x")
    let y = column("y")
    let textOne = SQL.Expression.bind(.text("1"))
    let nfc = "\u{E9}"
    let nfd = "e\u{301}"
    let noCase = Identifier("NOCASE")
    let binary = Identifier("BINARY")
    let collationLeft = SQL.Expression.collate(.literal(.text("a")), noCase)
    let collationRight = SQL.Expression.collate(.literal(.text("A")), binary)

    let dOwner = column("d", "owner_id")
    let oID = column("o", "id")
    let oName = column("o", "name")
    let dSize = column("d", "size")
    let dCategory = column("d", "category")
    let realistic = Select([
        item(oName, as: "owner"),
        item(.countAll(), as: "documents"),
        item(.call(.sum, [dSize]), as: "total_size"),
    ])
    .from(table("documents", as: "d"))
    .join(Join(.inner, table("owners", as: "o"),
               constraint: .on(.binary(dOwner, .equal, oID))))
    .where(.binary(
        .binary(dSize, .greaterThan, .bind(.integer(10))),
        .and,
        .inList(dCategory, [.bind(.text("work")), .bind(.text("personal"))])
    ))
    .groupBy([oName])
    .having(.binary(.countAll(), .greaterThanOrEqual, .bind(.integer(2))))
    .orderBy([
        OrderingTerm(.expression(column("total_size")), direction: .descending),
        OrderingTerm(.expression(column("owner")), direction: .ascending),
    ])
    .limit(.bind(.integer(2)), offset: .bind(.integer(0)))

    let invalidFrame = WindowFrame(.rows, start: .preceding(.literal(.integer(-1))))
    let baseWindow = Identifier("base")
    let rankWindow = Identifier("ranked")
    let runningWindow = Identifier("running")
    let rankDefinition = NamedWindow(rankWindow, WindowSpec(base: baseWindow, orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))
    let partitionDefinition = NamedWindow(baseWindow, WindowSpec(partitionBy: [column("grp")]))
    let sortedNumbers = Select([item(column("n"))]).from(table("sort_numbers")).orderBy([OrderingTerm(.expression(column("n")))])
    return try [
        Fixture("f3a-update-query-tuple", Update(QualifiedName("mut_items"), contributions: [
            .queryTuple(QueryTupleAssignment([Identifier("id"), Identifier("label")], query: .select(Select([item(.bind(.integer(2))), item(.bind(.text("new")))]))))
        ]).where(.binary(column("id"), .equal, .bind(.integer(1))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-update-query-correlated", Update(QualifiedName("mut_items"), contributions: [
            .queryTuple(QueryTupleAssignment([Identifier("id"), Identifier("label")], query: .select(
                Select([item(column("s", "id")), item(column("s", "newlabel"))]).from(table("mut_source", as: "s"))
                    .where(.binary(column("s", "id"), .equal, column("mut_items", "id")))
            )))
        ])),
        Fixture("f3a-update-query-width", Update(QualifiedName("mut_items"), contributions: [
            .queryTuple(QueryTupleAssignment([Identifier("id"), Identifier("label")], query: .select(Select([item(.bind(.integer(2)))]))))
        ])),
        Fixture("f3a-update-query-single", Update(QualifiedName("mut_items"), contributions: [
            .queryTuple(QueryTupleAssignment([Identifier("label")], query: .select(Select([item(.bind(.text("single")))]))))
        ]).where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-tuple", Update(QualifiedName("mut_items"), contributions: [
            .column(Assignment(Identifier("label"), value: .bind(.text("first")))),
            .tuple(TupleAssignment([Identifier("id"), Identifier("label")], row: RowValue([.bind(.integer(2)), .bind(.text("new"))]))),
        ]).where(.binary(column("id"), .equal, .bind(.integer(1))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-update-from", Update(QualifiedName("mut_items"), alias: Identifier("m"), assignments: [Assignment(Identifier("label"), value: column("s", "newlabel"))])
            .from(table("mut_source", as: "s"))
            .where(.binary(.binary(column("m", "id"), .equal, column("s", "id")), .and, .binary(column("m", "id"), .greaterThan, .bind(.integer(1)))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil), .expression(.bind(.integer(99)), alias: nil)])),
        Fixture("f3a-update-from-index", Update(QualifiedName("mut_items"), alias: Identifier("m"), assignments: [Assignment(Identifier("label"), value: column("s", "newlabel"))])
            .from(TableReference(QualifiedName("mut_source"), alias: Identifier("s"), index: .indexedBy(Identifier("mut_source_idx"))))
            .where(.binary(column("m", "id"), .equal, column("s", "id")))),
        Fixture("f3a-update-returning", Update(QualifiedName("mut_items"), alias: Identifier("m"), assignments: [Assignment(Identifier("label"), value: .bind(.text("changed")))])
            .where(.binary(column("m", "id"), .equal, .bind(.integer(1))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-update-duplicate", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .bind(.text("first"))), Assignment(Identifier("label"), value: .bind(.text("last")))])
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-ignore", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .literal(.null))], conflict: .ignore)
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-abort", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .literal(.null))], conflict: .abort)
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-fail", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .literal(.null))], conflict: .fail)
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-rollback", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .literal(.null))], conflict: .rollback)
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-update-replace", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .literal(.null))], conflict: .replace)
            .where(.binary(column("id"), .equal, .bind(.integer(1))))),
        Fixture("f3a-delete-returning", Delete(from: QualifiedName("mut_items"), alias: Identifier("m"))
            .where(.binary(column("m", "id"), .equal, .bind(.integer(5))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-with-insert", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(Select([item(column("n")), item(column("l"))]).from(table("x"))))
            .returning([.expression(column("id"), alias: nil), .expression(.bind(.text("last")), alias: nil)]).with([labelled(2, "a")])),
        Fixture("f3a-with-insert-nested", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .withSelect(WithSelect([
            CommonTableExpression(Identifier("y"), body: .select(Select([.wildcard(table: nil)]).from(table("x")))),
        ], body: Select([item(column("n")), item(column("l"))]).from(table("y"))))).with([labelled(2, "a")])),
        Fixture("f3a-with-upsert", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(Select([item(column("n")), item(column("l"))]).from(table("x")).where(.literal(.integer(1)))))
            .onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("label"), value: column("excluded", "label"))]).with([labelled(1, "a")])),
        Fixture("f3a-with-update-from", Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .binary(column("l"), .concatenate, .bind(.text("!"))))])
            .from(table("x")).where(.binary(column("id"), .equal, column("n"))).with([labelled(5, "a")])),
        Fixture("f3a-with-delete-recursive", Delete(from: QualifiedName("mut_items")).where(.inSubquery(column("id"), Select([item(column("n"))]).from(table("c"))))
            .returning([.expression(column("id"), alias: nil)]).with([
                CommonTableExpression(Identifier("c"), columns: [Identifier("n")], body: .compound(CompoundSelect(Select([item(.bind(.integer(1)))]))
                    .appending(.unionAll, Select([item(.binary(column("n"), .add, .literal(.integer(1))))]).from(table("c")).where(.binary(column("n"), .lessThan, .bind(.integer(4))))))),
            ], recursive: true)),
        Fixture("f3a-with-returning", Delete(from: QualifiedName("mut_items")).where(.binary(column("id"), .equal, .literal(.integer(5))))
            .returning([.expression(.scalarSubquery(Select([item(column("l"))]).from(table("x"))), alias: nil)]).with([labelled(5, "a")])),
        Fixture("f3a-with-target", Delete(from: QualifiedName("x")).with([labelled(5, "a")])),
        Fixture("f2b-explain-plan-index", Explain(.query(.select(Select([item(column("newlabel"))]).from(table("mut_source")).where(.binary(column("newlabel"), .equal, .bind(.text("from-one"))))))), profile: .f2b),
        Fixture("f2b-explain-program", Explain(.query(.select(Select([item(column("label"))]).from(table("mut_items")))), .program), profile: .f2b),
        Fixture("f2b-explain-insert", Explain(.insert(Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("a"))]]))), .program)),
        Fixture("f2b-explain-update", Explain(.update(Update(QualifiedName("mut_items"), assignments: [Assignment(Identifier("label"), value: .bind(.text("changed")))])
            .where(.binary(column("id"), .equal, .bind(.integer(1))))))),
        Fixture("f2b-explain-delete", Explain(.delete(Delete(from: QualifiedName("mut_items"))), .program)),
        Fixture("f2b-explain-missing-table", Explain(.query(.select(Select([item(column("n"))]).from(table("missing"))))), profile: .f2b),
        Fixture("f3a-delete-all", Delete(from: QualifiedName("mut_items"))),
        Fixture("f3a-insert-select", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(Select([item(.bind(.integer(2))), item(.bind(.text("a")))])))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-insert-compound", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .compound(CompoundSelect(Select([item(.bind(.integer(2))), item(.bind(.text("a")))]))
            .appending(.unionAll, Select([item(.bind(.integer(3))), item(.bind(.text("b")))]))))),
        Fixture("f3a-insert-select-width", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id")], query: .select(Select([item(.bind(.integer(2))), item(.bind(.text("a")))])))),
        Fixture("f3a-insert-values-query", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .values(ValuesQuery([[.bind(.integer(2)), .bind(.text("a"))]])))),
        Fixture("f3a-insert-with-query", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .withSelect(WithSelect([
            CommonTableExpression(Identifier("x"), columns: [Identifier("n"), Identifier("label")], body: .values(ValuesQuery([[.bind(.integer(2)), .bind(.text("a"))]]))),
        ], body: Select([item(column("n")), item(column("label"))]).from(table("x")))))),
        Fixture("gext-math-scalars", Select([
            item(.call(MathFunction.sqrt, [.bind(.real(16))])), item(.call(MathFunction.pow, [integer(2), integer(10)])),
            item(.call(MathFunction.floor, [.literal(.real(-1.5))])), item(.call(SQLFunction.round, [.call(MathFunction.pi, []), integer(5)])),
            item(.call(MathFunction.trunc, [.literal(.real(-2.7))])), item(.call(MathFunction.mod, [integer(7), integer(3)])),
        ]), profile: .engineExtensions),
        Fixture("gext-math-logarithms", Select([
            item(.call(MathFunction.log, [integer(2), integer(8)])), item(.call(MathFunction.ln, [integer(1)])),
            item(.call(MathFunction.log10, [integer(100)])), item(.call(MathFunction.log2, [integer(8)])), item(.call(MathFunction.log, [integer(1000)])),
        ]), profile: .engineExtensions),
        Fixture("gext-math-domain", Select([
            item(.call(MathFunction.sqrt, [integer(-1)])), item(.call(MathFunction.ln, [integer(0)])), item(.call(MathFunction.acos, [integer(2)])),
        ]), profile: .engineExtensions),
        Fixture("gext-percentile-group", Select([
            item(column("grp")), item(AggregateCall.median(column("v")).sqlExpression),
            item(AggregateCall.percentile(.percentile, column("v"), .bind(.integer(25))).sqlExpression),
            item(AggregateCall.percentile(.continuous, column("v"), .literal(.real(0.25))).sqlExpression),
            item(AggregateCall.percentile(.discrete, column("v"), .literal(.real(0.5))).sqlExpression),
        ]).from(table("ext_values")).groupBy([column("grp")]).orderBy([OrderingTerm(.expression(column("grp")))]), profile: .engineExtensions),
        Fixture("gext-percentile-filter-window", Select([
            item(column("id")),
            item(AggregateCall.median(column("v")).over(WindowSpec(partitionBy: [column("grp")]), filter: column("id").lessThan(integer(4)))),
        ]).from(table("ext_values")).where(column("grp").eq(SQL.Expression.literal(.text("a")))).orderBy([OrderingTerm(.expression(column("id")))]), profile: .engineExtensions),
        Fixture("gext-percentile-range", Select([
            item(AggregateCall.percentile(.percentile, column("v"), .bind(.integer(101))).sqlExpression),
        ]).from(table("ext_values")), profile: .engineExtensions),
        Fixture("gext-percentile-varying", Select([
            item(AggregateCall.percentile(.continuous, column("v"), .binary(column("id"), .divide, .literal(.real(10)))).sqlExpression),
        ]).from(table("ext_values")), profile: .engineExtensions),
        Fixture("gext-rtree-real", SchemaVirtualTable(QualifiedName([Identifier("main"), Identifier("ext_boxes")]), using: .rtree(
            id: Identifier("id"),
            dimensions: [RTreeDimension(minimum: Identifier("min_x"), maximum: Identifier("max_x")), RTreeDimension(minimum: Identifier("min\"y"), maximum: Identifier("max_y"))],
            auxiliary: [Identifier("label")])), profile: .engineExtensions),
        Fixture("gext-rtree-int32", SchemaVirtualTable(QualifiedName("ext_tiles"), using: .rtree(
            id: Identifier("id"), dimensions: [RTreeDimension(minimum: Identifier("x0"), maximum: Identifier("x1"))], coordinates: .int32)), profile: .engineExtensions),
        Fixture("gext-rtree-five-dimensions", SchemaVirtualTable(QualifiedName("ext_space"), using: .rtree(
            id: Identifier("id"), dimensions: ["a", "b", "c", "d", "e"].map { RTreeDimension(minimum: Identifier($0 + "0"), maximum: Identifier($0 + "1")) })), profile: .engineExtensions),
        Fixture("gext-rtree-if-not-exists", SchemaVirtualTable(QualifiedName("ext_existing"), using: .rtree(
            id: Identifier("id"), dimensions: [RTreeDimension(minimum: Identifier("y0"), maximum: Identifier("y1"))]), ifNotExists: true), profile: .engineExtensions),
        Fixture("gext-rtree-duplicate", SchemaVirtualTable(QualifiedName("ext_existing"), using: .rtree(
            id: Identifier("id"), dimensions: [RTreeDimension(minimum: Identifier("y0"), maximum: Identifier("y1"))])), profile: .engineExtensions),
        Fixture("gext-vector-full-topk", Select([item(column("v", "id")), item(column("v", "distance"))])
            .from(SQLiteVectorScan(.full, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob(vectorQuery)), count: .bind(.integer(2))), as: Identifier("v"))
            .orderBy([OrderingTerm(.expression(column("v", "distance")))]), profile: .sqliteVector),
        Fixture("gext-vector-full-stream-join", Select([item(column("d", "label"))])
            .from(TableReference(QualifiedName("vec_docs"), alias: Identifier("d")))
            .join(.inner, SQLiteVectorScan(.full, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob(vectorQuery))), as: Identifier("v"),
                  constraint: .on(.binary(column("d", "id"), .equal, column("v", "id"))))
            .where(.binary(column("v", "distance"), .lessThan, .bind(.real(1.5))))
            .orderBy([OrderingTerm(.expression(column("d", "id")))]), profile: .sqliteVector),
        Fixture("gext-vector-full-stream", Select([item(column("v", "id")), item(column("v", "distance"))])
            .from(SQLiteVectorScan(.full, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob(vectorQuery))), as: Identifier("v"))
            .orderBy([OrderingTerm(.expression(column("v", "id")))]), profile: .sqliteVector),
        Fixture("gext-vector-quantize-topk", Select([item(column("v", "id"))])
            .from(SQLiteVectorScan(.quantized, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob(vectorQuery)), count: .bind(.integer(2))), as: Identifier("v"))
            .orderBy([OrderingTerm(.expression(column("v", "distance")))]), profile: .sqliteVector),
        Fixture("gext-vector-quantize-missing", Select([item(column("v", "id"))])
            .from(SQLiteVectorScan(.quantized, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob(vectorQuery)), count: .bind(.integer(1))), as: Identifier("v")), profile: .sqliteVector),
        Fixture("gext-vector-unprepared", Select([item(column("v", "id"))])
            .from(SQLiteVectorScan(.full, table: Identifier("vec_plain"), column: Identifier("emb"), query: .bind(.blob(vectorQuery)), count: .bind(.integer(1))), as: Identifier("v")), profile: .sqliteVector),
        Fixture("gext-vector-dimension", Select([item(column("v", "id"))])
            .from(SQLiteVectorScan(.full, table: Identifier("vec_docs"), column: Identifier("emb"), query: .bind(.blob([0, 0, 128, 63, 0, 0, 0, 0, 0, 0, 0, 0])), count: .bind(.integer(1))), as: Identifier("v")), profile: .sqliteVector),
        Fixture("f3c-fts5-basic", SchemaVirtualTable(QualifiedName("vt_basic"), using: .fts5(columns: [FTS5Column(Identifier("title")), FTS5Column(Identifier("body"))]))),
        Fixture("f3c-fts5-porter-prefix", SchemaVirtualTable(QualifiedName([Identifier("main"), Identifier("vt_porter")]), using: .fts5(
            columns: [FTS5Column(Identifier("title")), FTS5Column(Identifier("body"))],
            options: FTS5TableOptions(tokenizer: .porter(.unicode61(removeDiacritics: .complete, tokenCharacters: "-")), prefixLengths: [2, 3])))),
        Fixture("f3c-fts5-external-content", SchemaVirtualTable(QualifiedName("vt_external"), using: .fts5(
            columns: [FTS5Column(Identifier("ti\"tle")), FTS5Column(Identifier("body"), unindexed: true)],
            options: FTS5TableOptions(content: .external(Identifier("fts'src"), rowid: Identifier("id")), columnSize: false, detail: .columns)))),
        Fixture("f3c-fts5-contentless-trigram", SchemaVirtualTable(QualifiedName("vt_trigram"), using: .fts5(
            columns: [FTS5Column(Identifier("body"))],
            options: FTS5TableOptions(tokenizer: .trigram(caseSensitive: false, removeDiacritics: true), content: .contentless(delete: true))))),
        Fixture("f3c-fts5-ascii-locale", SchemaVirtualTable(QualifiedName("vt_ascii"), using: .fts5(
            columns: [FTS5Column(Identifier("body"))],
            options: FTS5TableOptions(tokenizer: .ascii(separators: "."), locale: true, tokenData: false)), ifNotExists: true)),
        Fixture("f3c-fts5-if-not-exists", SchemaVirtualTable(QualifiedName("fts_existing"), using: .fts5(columns: [FTS5Column(Identifier("other"))]), ifNotExists: true)),
        Fixture("f3c-fts5-duplicate", SchemaVirtualTable(QualifiedName("fts_existing"), using: .fts5(columns: [FTS5Column(Identifier("other"))]))),
        Fixture("f3c-fts5-reserved-column", SchemaVirtualTable(QualifiedName("vt_reserved"), using: .fts5(columns: [FTS5Column(Identifier("rank"))]))),
        Fixture("f3c-fts5-contentless-delete-columnsize", SchemaVirtualTable(QualifiedName("vt_bad_delete"), using: .fts5(
            columns: [FTS5Column(Identifier("a"))], options: FTS5TableOptions(content: .contentless(delete: true), columnSize: false)))),
        Fixture("f3c-fts5-external-missing", SchemaVirtualTable(QualifiedName("vt_missing"), using: .fts5(
            columns: [FTS5Column(Identifier("a"))], options: FTS5TableOptions(content: .external(Identifier("fts_absent")))))),
        Fixture("f3b-alter-rename-table", SchemaAlter(QualifiedName([Identifier("main"), Identifier("alt_source")]), operation: .renameTable(Identifier("alt_renamed")))),
        Fixture("f3b-alter-rename-column", SchemaAlter(QualifiedName("alt_source"), operation: .renameColumn(from: Identifier("label"), to: Identifier("title")))),
        Fixture("f3b-alter-drop-column", SchemaAlter(QualifiedName("alt_source"), operation: .dropColumn(Identifier("extra")))),
        Fixture("f3b-alter-add-column", SchemaAlter(QualifiedName("alt_source"), operation: .addColumn(
            SchemaColumn(Identifier("state"), type: .text, defaultValue: .literal(.text("new")), constraints: [.notNull])))),
        Fixture("f3b-alter-add-unique", SchemaAlter(QualifiedName("alt_source"), operation: .addColumn(
            SchemaColumn(Identifier("state"), type: .text, constraints: [.unique])))),
        Fixture("f3b-alter-add-changing-default", SchemaAlter(QualifiedName("alt_source"), operation: .addColumn(
            SchemaColumn(Identifier("made"), type: .text, defaultValue: .expression(.keyword(.currentTimestamp)))))),
        Fixture("f3b-alter-drop-primary", SchemaAlter(QualifiedName("alt_source"), operation: .dropColumn(Identifier("id")))),
        Fixture("f3b-alter-missing-column", SchemaAlter(QualifiedName("alt_source"), operation: .renameColumn(from: Identifier("missing"), to: Identifier("x")))),
        Fixture("f3b-alter-duplicate-name", SchemaAlter(QualifiedName("alt_source"), operation: .renameTable(Identifier("alt_existing")))),
        Fixture("f3b-index-json-partial", SchemaIndex(QualifiedName("idx_positive"), on: Identifier("idx_docs"), terms: [
            SchemaIndexTerm(.call(JSONFunction.extract, [column("doc"), .literal(.text("$.n"))]), direction: .descending)
        ], predicate: SchemaIndexPredicate(.binary(.call(JSONFunction.extract, [column("doc"), .literal(.text("$.n"))]), .greaterThan, .literal(.integer(0)))))),
        Fixture("f3b-index-unique-collation", SchemaIndex(QualifiedName("idx_labels"), on: Identifier("idx_docs"), terms: [
            SchemaIndexTerm(column("label"), collation: Identifier("NOCASE"), direction: .descending)
        ], unique: true)),
        Fixture("f3b-index-if-not-exists", SchemaIndex(QualifiedName("idx_existing"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(column("doc"))], ifNotExists: true)),
        Fixture("f3b-index-duplicate", SchemaIndex(QualifiedName("idx_existing"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(column("doc"))])),
        Fixture("f3b-index-subquery", SchemaIndex(QualifiedName("idx_invalid"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(.scalarSubquery(.select(Select([item(.literal(.integer(1)))]))))])),
        Fixture("f3b-index-nondeterministic", SchemaIndex(QualifiedName("idx_invalid"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(.call(.randomValue, []))])),
        Fixture("f3b-index-where-subquery", SchemaIndex(QualifiedName("idx_invalid"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(column("label"))], predicate: SchemaIndexPredicate(.scalarSubquery(.select(Select([item(.literal(.integer(1)))])))))),
        Fixture("f3b-index-where-nondeterministic", SchemaIndex(QualifiedName("idx_invalid"), on: Identifier("idx_docs"), terms: [SchemaIndexTerm(column("label"))], predicate: SchemaIndexPredicate(.binary(.call(.randomValue, []), .greaterThan, .literal(.integer(0)))))),
        Fixture("f3b-json-generated-virtual", SchemaTable(QualifiedName("st_json"), columns: [
            SchemaColumn(Identifier("doc"), type: .text), SchemaColumn(Identifier("n"), type: .integer, generated: SchemaGenerated(.call(JSONFunction.extract, [column("doc"), .literal(.text("$.n"))]), storage: .virtual))
        ])),
        Fixture("f3b-json-generated-stored", SchemaTable(QualifiedName("st_json"), columns: [
            SchemaColumn(Identifier("doc"), type: .text), SchemaColumn(Identifier("n"), type: .integer, generated: SchemaGenerated(.call(JSONFunction.extract, [column("doc"), .literal(.text("$.n"))]), storage: .stored))
        ])),
        Fixture("f3b-generated-virtual", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("n"), type: .integer), SchemaColumn(Identifier("g"), type: .integer, generated: SchemaGenerated(.binary(column("n"), .multiply, .literal(.integer(2))), storage: .virtual))
        ])),
        Fixture("f3b-generated-stored", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("n"), type: .integer), SchemaColumn(Identifier("g"), type: .integer, generated: SchemaGenerated(.binary(column("n"), .multiply, .literal(.integer(2))), storage: .stored))
        ])),
        Fixture("f3b-generated-subquery", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("n")), SchemaColumn(Identifier("g"), generated: SchemaGenerated(.scalarSubquery(.select(Select([item(.literal(.integer(1)))]))), storage: .virtual))
        ])),
        Fixture("f3b-generated-nondeterministic", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("n")), SchemaColumn(Identifier("g"), generated: SchemaGenerated(.call(.randomValue, []), storage: .stored))
        ])),
        Fixture("f3b-generated-default", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("n"), type: .integer), SchemaColumn(Identifier("g"), type: .integer, defaultValue: .literal(.integer(0)), generated: SchemaGenerated(.binary(column("n"), .multiply, .literal(.integer(2))), storage: .stored))
        ])),
        Fixture("f3b-generated-only", SchemaTable(QualifiedName("st_generated"), columns: [
            SchemaColumn(Identifier("g"), type: .integer, generated: SchemaGenerated(.literal(.integer(1)), storage: .virtual))
        ])),
        Fixture("f3b-constraint-primary-key", constrained([.primaryKey([key("a"), key("b")])])),
        Fixture("f3b-constraint-unique", constrained([.unique([key("a"), SchemaKeyColumn(Identifier("b"), collation: Identifier("NOCASE"), direction: .descending)], name: Identifier("pair"))])),
        Fixture("f3b-constraint-check", constrained([.check(SchemaCheck(.binary(column("a"), .lessThan, .call(.length, [column("b")])), name: Identifier("shorter")))])),
        Fixture("f3b-constraint-check-subquery", constrained([.check(SchemaCheck(.scalarSubquery(.select(Select([item(.literal(.integer(1)))])))))])),
        Fixture("f3b-constraint-foreign-key", constrained([.foreignKey(SchemaForeignKey([Identifier("a"), Identifier("b")], references: Identifier("tc_parent"), columns: [Identifier("x"), Identifier("y")], onDelete: .cascade, onUpdate: .cascade), name: Identifier("parent"))])),
        Fixture("f3b-constraint-foreign-key-implicit", constrained([.foreignKey(SchemaForeignKey([Identifier("a"), Identifier("b")], references: Identifier("tc_parent")))])),
        Fixture("f3b-constraint-foreign-key-deferred", constrained([.foreignKey(SchemaForeignKey([Identifier("a"), Identifier("b")], references: Identifier("tc_parent"), initiallyDeferred: true))])),
        Fixture("f3b-constraint-missing-column", constrained([.primaryKey([key("missing")])])),
        Fixture("f3b-constraint-two-primary-keys", constrained([.primaryKey([key("a")]), .primaryKey([key("b")])])),
        Fixture("f3b-option-without-rowid", constrained([.primaryKey([key("a"), key("b")])], withoutRowID: true)),
        Fixture("f3b-option-without-rowid-no-key", constrained([], withoutRowID: true)),
        Fixture("f3b-option-strict", constrained(b: .any, [], strict: true)),
        Fixture("f3b-option-strict-untyped", constrained(b: nil, [], strict: true)),
        Fixture("f3b-option-strict-numeric", constrained(b: .numeric, [], strict: true)),
        Fixture("f3b-option-both", constrained([.primaryKey([key("a")])], withoutRowID: true, strict: true)),
        Fixture("f3b-option-any-not-strict", constrained(b: .any, [])),
        Fixture("f3b-check-named", SchemaTable(QualifiedName("st_checked"), columns: [
            SchemaColumn(Identifier("n"), type: .integer, check: SchemaCheck(.binary(column("n"), .greaterThan, .literal(.integer(0))), name: Identifier("positive")))
        ])),
        Fixture("f3b-check-unnamed", SchemaTable(QualifiedName("st_unnamed"), columns: [
            SchemaColumn(Identifier("n"), type: .integer, check: SchemaCheck(.binary(column("n"), .greaterThan, .literal(.integer(0)))))
        ])),
        Fixture("f3b-check-subquery", SchemaTable(QualifiedName("st_check_subquery"), columns: [
            SchemaColumn(Identifier("n"), check: SchemaCheck(.scalarSubquery(.select(Select([item(.literal(.integer(1)))])))))
        ])),
        Fixture("f3b-reference-update-no-action", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onUpdate: .noAction))
        ])),
        Fixture("f3b-reference-update-restrict", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onUpdate: .restrict))
        ])),
        Fixture("f3b-reference-update-set-null", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onUpdate: .setNull))
        ])),
        Fixture("f3b-reference-update-set-default", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onUpdate: .setDefault))
        ])),
        Fixture("f3b-reference-no-action", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onDelete: .noAction, onUpdate: .cascade))
        ])),
        Fixture("f3b-reference-restrict", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onDelete: .restrict, onUpdate: .cascade))
        ])),
        Fixture("f3b-reference-set-null", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onDelete: .setNull, onUpdate: .cascade))
        ])),
        Fixture("f3b-reference-set-default", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onDelete: .setDefault, onUpdate: .cascade))
        ])),
        Fixture("f3b-reference-cascade", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), column: Identifier("id"), onDelete: .cascade, onUpdate: .cascade))
        ])),
        Fixture("f3b-reference-implicit", SchemaTable(QualifiedName("fk_child"), columns: [
            SchemaColumn(Identifier("parent_id"), type: .integer, defaultValue: .literal(.integer(9)), reference: SchemaReference(Identifier("fk_parent"), onDelete: .cascade, onUpdate: .cascade))
        ])),
        Fixture("f3b-column-defaults", SchemaTable(QualifiedName("st_defaults"), columns: [
            SchemaColumn(Identifier("n"), type: .integer, defaultValue: .literal(.integer(-7))),
            SchemaColumn(Identifier("r"), type: .real, defaultValue: .literal(.real(1.5))),
            SchemaColumn(Identifier("t"), type: .text, defaultValue: .literal(.text("O'Brien")), collation: Identifier("NOCASE"), constraints: [.unique]),
            SchemaColumn(Identifier("b"), type: .blob, defaultValue: .literal(.blob([0, 255]))),
            SchemaColumn(Identifier("z"), type: .text, defaultValue: .literal(.null))
        ])),
        Fixture("f3b-column-default-expressions", SchemaTable(QualifiedName("st_clock"), columns: [
            SchemaColumn(Identifier("n"), type: .integer),
            SchemaColumn(Identifier("made"), type: .text, defaultValue: .expression(.keyword(.currentTimestamp)), constraints: [.notNull]),
            SchemaColumn(Identifier("total"), type: .integer, defaultValue: .expression(.binary(.literal(.integer(1)), .add, .literal(.integer(2)))))
        ])),
        Fixture("f3b-column-default-column", SchemaTable(QualifiedName("st_refused"), columns: [
            SchemaColumn(Identifier("a"), type: .integer),
            SchemaColumn(Identifier("b"), type: .integer, defaultValue: .expression(.column(QualifiedName("a"))))
        ])),
        Fixture("f3b-column-autoincrement", SchemaTable(QualifiedName("st_sequence"), columns: [
            SchemaColumn(Identifier("id"), type: .integer, constraints: [.autoincrementPrimaryKey])
        ])),
        Fixture("f3b-column-autoincrement-text", SchemaTable(QualifiedName("st_refused"), columns: [
            SchemaColumn(Identifier("id"), type: .text, constraints: [.autoincrementPrimaryKey])
        ])),
        Fixture("f3b-column-collation-missing", SchemaTable(QualifiedName("st_unavailable"), columns: [
            SchemaColumn(Identifier("a"), type: .text, collation: Identifier("missing_collation"))
        ])),
        Fixture("f3b-table-constraints", SchemaTable(QualifiedName("st_created"), columns: [
            SchemaColumn(Identifier("id"), type: .integer, constraints: [.primaryKey]),
            SchemaColumn(Identifier("label"), type: .text, constraints: [.notNull, .unique])
        ])),
        Fixture("f3b-table-types", SchemaTable(QualifiedName("st_types"), columns: [
            SchemaColumn(Identifier("i"), type: .integer), SchemaColumn(Identifier("r"), type: .real),
            SchemaColumn(Identifier("t"), type: .text), SchemaColumn(Identifier("b"), type: .blob),
            SchemaColumn(Identifier("n"), type: .numeric), SchemaColumn(Identifier("x"))
        ])),
        Fixture("f3b-table-temp", SchemaTable(QualifiedName("st_temp"), columns: [SchemaColumn(Identifier("data"), type: .blob)], temporary: true)),
        Fixture("f3b-table-if-not-exists", SchemaTable(QualifiedName("st_existing"), columns: [SchemaColumn(Identifier("ignored"), type: .text)], ifNotExists: true)),
        Fixture("f3b-table-duplicate", SchemaTable(QualifiedName("st_existing"), columns: [SchemaColumn(Identifier("ignored"), type: .text)])),
        Fixture("f3b-ctas-bound", SchemaTableAs(QualifiedName("ct_created"), query: .select(Select([
            .expression(.cast(.bind(.text("42")), as: .integer), alias: Identifier("n")),
            .expression(.bind(.text("x")), alias: Identifier("tag"))
        ])))),
        Fixture("f3b-ctas-temp", SchemaTableAs(QualifiedName("ct_temp"), temporary: true, query: .select(Select([.expression(.bind(.integer(7)), alias: Identifier("n"))])))),
        Fixture("f3b-ctas-values", SchemaTableAs(QualifiedName("ct_values"), query: .values(ValuesQuery([[.bind(.integer(8))]])))),
        Fixture("f3b-ctas-if-not-exists", SchemaTableAs(QualifiedName("ct_existing"), ifNotExists: true, query: .select(Select([.expression(.bind(.integer(99)), alias: Identifier("n"))])))),
        Fixture("f3b-ctas-duplicate", SchemaTableAs(QualifiedName("ct_existing"), query: .select(Select([.expression(.bind(.integer(99)), alias: Identifier("n"))])))),
        Fixture("f3b-create-view", SchemaView(QualifiedName("view_created"), columns: [Identifier("answer")], query: .select(Select([item(column("n"))]).from(table("view_source"))))),
        Fixture("f3b-create-temp-view", SchemaView(QualifiedName("view_temp"), columns: [Identifier("x")], temporary: true, query: .select(Select([item(.literal(.integer(7)))])))),
        Fixture("f3b-create-values-view", SchemaView(QualifiedName("view_values"), columns: [Identifier("v")], query: .values(ValuesQuery([[.literal(.integer(7))]])))),
        Fixture("f3b-create-view-if-not-exists", SchemaView(QualifiedName("view_existing"), ifNotExists: true, query: .select(Select([item(.literal(.integer(999)))])))),
        Fixture("f3b-create-view-duplicate", SchemaView(QualifiedName("view_existing"), query: .select(Select([item(.literal(.integer(999)))])))),
        Fixture("f3b-drop-table", SchemaDrop(.table, name: QualifiedName([Identifier("main"), Identifier("drop_table")]))),
        Fixture("f3b-drop-index", SchemaDrop(.index, name: QualifiedName("drop_index"))),
        Fixture("f3b-drop-view", SchemaDrop(.view, name: QualifiedName("drop_view"))),
        Fixture("f3b-drop-trigger", SchemaDrop(.trigger, name: QualifiedName("drop_trigger"))),
        Fixture("f3b-drop-if-exists", SchemaDrop(.table, name: QualifiedName("missing"), ifExists: true)),
        Fixture("f3b-drop-index-if-exists", SchemaDrop(.index, name: QualifiedName("missing"), ifExists: true)),
        Fixture("f3b-drop-view-if-exists", SchemaDrop(.view, name: QualifiedName("missing"), ifExists: true)),
        Fixture("f3b-drop-trigger-if-exists", SchemaDrop(.trigger, name: QualifiedName("missing"), ifExists: true)),
        Fixture("f3b-drop-missing", SchemaDrop(.table, name: QualifiedName("missing"))),
        Fixture("f3a-upsert-update-tuple", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]))
            .onConflictDoUpdate(target: [Identifier("id")], contributions: [
                .column(Assignment(Identifier("label"), value: .bind(.text("first")))),
                .tuple(TupleAssignment([Identifier("id"), Identifier("label")], row: RowValue([column("excluded", "id"), column("excluded", "label")])))
            ]).returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-upsert-update-query-tuple", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("query"))]]))
            .onConflictDoUpdate(target: [Identifier("id")], contributions: [
                .queryTuple(QueryTupleAssignment([Identifier("id"), Identifier("label")], query: .select(Select([item(column("excluded", "id")), item(column("excluded", "label"))]))))
            ])),
        Fixture("f3a-upsert-update", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))], [.bind(.integer(2)), .bind(.text("insert"))]]))
            .onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("label"), value: column("excluded", "label"))], predicate: .binary(column("excluded", "label"), .equal, .bind(.text("new"))))
            .returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-upsert-update-filtered", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]))
            .onConflictDoUpdate(assignments: [Assignment(Identifier("label"), value: column("excluded", "label"))], predicate: .binary(column("excluded", "label"), .equal, .bind(.text("different"))))),
        Fixture("f3a-upsert-update-abort", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("insert"))], [.bind(.integer(1)), .bind(.text("new"))]]), conflict: .ignore)
            .onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("label"), value: .literal(.null))])),
        Fixture("f3a-upsert-nothing", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("dupe"))], [.bind(.integer(2)), .bind(.text("new"))]]))
            .onConflictDoNothing().returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-upsert-query", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(
            Select([item(.bind(.integer(2))), item(.bind(.text("query")))]).from(table("mut_source", as: "s"))
                .where(.binary(column("s", "id"), .equal, .bind(.integer(1))))
        )).onConflictDoNothing()),
        Fixture("f3a-upsert-query-ambiguous", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], query: .select(
            Select([item(.bind(.integer(2))), item(.bind(.text("query")))]).from(table("mut_source"))
        )).onConflictDoNothing()),
        Fixture("f3a-upsert-target", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("dupe"))]]))
            .onConflictDoNothing(target: [Identifier("id")])),
        Fixture("f3a-upsert-target-missing", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("new"))]]))
            .onConflictDoNothing(target: [Identifier("label")])),
        Fixture("f3a-upsert-not-null", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .literal(.null)]]))
            .onConflictDoNothing()),
        Fixture("f3a-insert-values", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("a"))], [.bind(.integer(3)), .bind(.text("b"))]]))),
        Fixture("f3a-insert-returning", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("a"))], [.bind(.integer(3)), .bind(.text("b"))]])).returning([.expression(column("id"), alias: nil), .expression(column("label"), alias: nil)])),
        Fixture("f3a-insert-default", Insert(defaultValuesInto: QualifiedName("mut_items")).returning([.wildcard(table: nil)])),
        Fixture("f3a-insert-duplicate-columns", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("first")), .bind(.text("second"))]]))),
        Fixture("f3a-insert-ignore", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("new"))], [.bind(.integer(1)), .bind(.text("dupe"))], [.bind(.integer(3)), .bind(.text("later"))]]), conflict: .ignore)),
        Fixture("f3a-insert-replace", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("new"))]]), conflict: .replace)),
        Fixture("f3a-insert-abort", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("new"))], [.bind(.integer(1)), .bind(.text("dupe"))]]), conflict: .abort)),
        Fixture("f3a-insert-fail", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("new"))], [.bind(.integer(1)), .bind(.text("dupe"))]]), conflict: .fail)),
        Fixture("f3a-insert-rollback", Insert(into: QualifiedName("mut_items"), columns: [Identifier("id"), Identifier("label")], values: ValuesQuery([[.bind(.integer(2)), .bind(.text("new"))], [.bind(.integer(1)), .bind(.text("dupe"))]]), conflict: .rollback)),
        Fixture("f2d-fts5-table-query", Select([
            item(column("f", "body")), item(.fts5(.bm25, table: Identifier("docs_fts"), arguments: [.bind(.real(2.0))])),
        ]).fromFTS5(QualifiedName([Identifier("main"), Identifier("docs_fts")]), query: .bind(.text("red")), as: Identifier("f"))
            .orderBy([OrderingTerm(.expression(column("f", "rowid")))]), profile: .f2d),
        Fixture("f2d-fts5-table-join", Select([item(column("t", "n")), item(column("f", "body"))])
            .from(table("sort_numbers", as: "t"))
            .joinFTS5(.cross, QualifiedName("docs_fts"), query: .bind(.text("red")), as: Identifier("f"), constraint: .none)
            .orderBy([OrderingTerm(.expression(column("t", "n")))]), profile: .f2d),
        Fixture("f2d-fts5-equality", Select([item(column("body"))]).from(table("docs_fts"))
            .where(.binary(column("docs_fts"), .equal, .bind(.text("red")))), profile: .f2d),
        Fixture("f2d-fts5-rank", Select([item(column("rank"))])
            .fromFTS5(QualifiedName("docs_fts"), query: .bind(.text("red")), as: Identifier("f")), profile: .f2d),
        Fixture("f2d-fts5-query-invalid", Select([item(column("f", "body"))])
            .fromFTS5(QualifiedName("docs_fts"), query: .bind(.text("red AND")), as: Identifier("f")), profile: .f2d),
        Fixture("f2d-fts5-auxiliary", Select([
            item(column("rowid")),
            item(.fts5(.bm25, table: Identifier("docs_fts"), arguments: [.bind(.real(2.0))])),
            item(.fts5(.highlight, table: Identifier("docs_fts"), arguments: [.literal(.integer(0)), .bind(.text("[")), .bind(.text("]"))])),
            item(.fts5(.snippet, table: Identifier("docs_fts"), arguments: [.literal(.integer(0)), .bind(.text("<")), .bind(.text(">")), .bind(.text("...")), .literal(.integer(5))])),
            item(.fts5(.getLocale, table: Identifier("docs_fts"), arguments: [.literal(.integer(0))])),
        ]).from(table("docs_fts")).where(.binary(column("docs_fts"), .match, .bind(.text("red"))))
            .orderBy([OrderingTerm(.expression(column("rowid")))]), profile: .f2d),
        Fixture("f2d-fts5-auxiliary-missing", Select([item(.fts5(.bm25, table: Identifier("missing")))]).from(table("docs_fts")), profile: .f2d),
        Fixture("f2d-json-each", Select([item(column("j", "key")), item(column("j", "type")), item(column("j", "value"))])
            .from(JSONTableFunction.each, arguments: [.bind(.text("{\"a\":1,\"b\":[2,3]}"))], as: Identifier("j"))
            .orderBy([OrderingTerm(.expression(column("j", "key")))]), profile: .f2d),
        Fixture("f2d-jsonb-each", Select([item(column("j", "key")), item(column("j", "type")), item(column("j", "value"))])
            .from(JSONTableFunction.binaryEach, arguments: [.bind(.text("{\"a\":1,\"b\":[2,3]}"))], as: Identifier("j"))
            .orderBy([OrderingTerm(.expression(column("j", "key")))]), profile: .f2d),
        Fixture("f2d-json-tree", Select([item(column("j", "key")), item(column("j", "atom")), item(column("j", "fullkey"))])
            .from(JSONTableFunction.tree, arguments: [.bind(.text("{\"a\":1,\"b\":[2,3]}")), .bind(.text("$.b"))], as: Identifier("j"))
            .where(.binary(column("j", "type"), .equal, .literal(.text("integer"))))
            .orderBy([OrderingTerm(.expression(column("j", "key")))]), profile: .f2d),
        Fixture("f2d-jsonb-tree", Select([item(column("j", "key")), item(column("j", "type")), item(column("j", "value"))])
            .from(JSONTableFunction.binaryTree, arguments: [.bind(.text("{\"a\":1,\"b\":[2,3]}")), .bind(.text("$.b"))], as: Identifier("j"))
            .orderBy([OrderingTerm(.expression(column("j", "id")))]), profile: .f2d),
        Fixture("f2d-json-each-join", Select([item(column("t", "n")), item(column("j", "value"))])
            .from(table("sort_numbers", as: "t"))
            .join(.cross, JSONTableFunction.each, arguments: [.call(JSONFunction.array, [column("t", "n"), .binary(column("t", "n"), .add, .bind(.integer(10)))])], as: Identifier("j"), constraint: .none)
            .orderBy([OrderingTerm(.expression(column("t", "n"))), OrderingTerm(.expression(column("j", "key")))]), profile: .f2d),
        Fixture("f2d-json-table-invalid", Select([item(column("j", "value"))]).from(JSONTableFunction.each, arguments: [.bind(.text("{"))], as: Identifier("j")), profile: .f2d),
        Fixture("f2d-json-aggregates", Select([
            item(AggregateCall.jsonGroupArray(column("n")).ordered(by: [WindowOrdering(column("n"))]).sqlExpression),
            item(AggregateCall.jsonbGroupArray(column("n")).ordered(by: [WindowOrdering(column("n"))]).sqlExpression),
            item(AggregateCall.jsonGroupObject(.cast(column("n"), as: .text), value: column("n")).ordered(by: [WindowOrdering(column("n"))]).sqlExpression),
            item(AggregateCall.jsonbGroupObject(.cast(column("n"), as: .text), value: column("n")).ordered(by: [WindowOrdering(column("n"))]).sqlExpression),
        ]).from(table("sort_numbers")), profile: .f2d),
        Fixture("f2d-json-aggregates-empty", Select([
            item(AggregateCall.jsonGroupArray(column("n")).sqlExpression), item(AggregateCall.jsonbGroupArray(column("n")).sqlExpression),
            item(AggregateCall.jsonGroupObject(.literal(.text("k")), value: column("n")).sqlExpression), item(AggregateCall.jsonbGroupObject(.literal(.text("k")), value: column("n")).sqlExpression),
        ]).from(table("sort_numbers")).where(.literal(.integer(0))), profile: .f2d),
        Fixture("f2d-json-aggregates-window", Select([
            item(column("n")), item(AggregateCall.jsonGroupArray(column("n")).over(WindowSpec(orderBy: [WindowOrdering(column("n"))]))),
            item(AggregateCall.jsonbGroupArray(column("n")).over(Identifier("w"))),
        ]).from(table("sort_numbers")).windows([NamedWindow(Identifier("w"), WindowSpec(orderBy: [WindowOrdering(column("n"))]))]).orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2d),
        Fixture("f2d-json-aggregates-provenance", Select([
            item(AggregateCall.jsonGroupArray(.bind(.text("[1]"))).sqlExpression),
            item(AggregateCall.jsonGroupArray(.call(JSONFunction.json, [.bind(.text("[1]"))])).sqlExpression),
        ]), profile: .f2d),
        Fixture("f2d-json-aggregates-distinct-filter", Select([
            item(AggregateCall.jsonGroupArray(column("val"), distinct: true).ordered(by: [WindowOrdering(column("val"))]).filter(SQL.Expression.binary(column("grp"), .equal, .bind(.text("a"))))),
            item(.call(JSONFunction.json, [AggregateCall.jsonbGroupArray(column("val"), distinct: true).ordered(by: [WindowOrdering(column("val"))]).filter(SQL.Expression.binary(column("grp"), .equal, .bind(.text("a"))))])),
        ]).from(table("window_data")), profile: .f2d),
        Fixture("f2d-json-mutation-arity-boundaries", Select([
            item(.call(JSONFunction.insert, [.literal(.text("{}"))])), item(.call(JSONFunction.set, [.literal(.text("{}"))])),
            item(.call(JSONFunction.jsonReplace, [.literal(.text("{}"))])), item(.call(JSONFunction.binaryInsert, [.literal(.text("{}"))])),
            item(.call(JSONFunction.binarySet, [.literal(.text("{}"))])), item(.call(JSONFunction.binaryReplace, [.literal(.text("{}"))])),
            item(.call(JSONFunction.remove, [.literal(.text("{}"))])), item(.call(JSONFunction.binaryRemove, [.literal(.text("{}"))])),
            item(.call(JSONFunction.type, [.literal(.text("{}"))])), item(.call(JSONFunction.arrayLength, [.literal(.text("[]"))])),
            item(.call(JSONFunction.pretty, [.literal(.text("{}"))])), item(.call(JSONFunction.jsonQuote, [.literal(.null)])),
        ]), profile: .f2d),
        Fixture("f2d-json-insert-set-replace", Select([
            item(.call(JSONFunction.insert, [.literal(.text("{}")), .bind(.text("$.a")), .bind(.integer(1))])),
            item(.call(JSONFunction.set, [.literal(.text("{\"a\":1}")), .literal(.text("$.a")), .literal(.integer(2))])),
            item(.call(JSONFunction.jsonReplace, [.literal(.text("{\"a\":1}")), .literal(.text("$.a")), .literal(.integer(2))])),
            item(.call(JSONFunction.binaryInsert, [.literal(.text("{}")), .literal(.text("$.a")), .literal(.integer(1))])),
            item(.call(JSONFunction.binarySet, [.literal(.text("{\"a\":1}")), .literal(.text("$.a")), .literal(.integer(2))])),
            item(.call(JSONFunction.binaryReplace, [.literal(.text("{\"a\":1}")), .literal(.text("$.a")), .literal(.integer(2))])),
        ]), profile: .f2d),
        Fixture("f2d-json-remove-patch", Select([
            item(.call(JSONFunction.remove, [.literal(.text("{\"a\":1,\"b\":2}")), .literal(.text("$.a"))])),
            item(.call(JSONFunction.binaryRemove, [.literal(.text("{\"a\":1,\"b\":2}")), .literal(.text("$.a"))])),
            item(.call(JSONFunction.patch, [.literal(.text("{\"a\":1}")), .literal(.text("{\"b\":2}"))])),
            item(.call(JSONFunction.binaryPatch, [.literal(.text("{\"a\":1}")), .literal(.text("{\"b\":2}"))])),
        ]), profile: .f2d),
        Fixture("f2d-json-inspection", Select([
            item(.call(JSONFunction.type, [.literal(.text("{\"a\":null}")), .literal(.text("$.a"))])),
            item(.call(JSONFunction.type, [.literal(.text("{}")), .literal(.text("$.a"))])),
            item(.call(JSONFunction.arrayLength, [.literal(.text("{\"a\":[1,2]}")), .literal(.text("$.a"))])),
            item(.call(JSONFunction.jsonQuote, [.bind(.text("[1]"))])),
            item(.call(JSONFunction.pretty, [.literal(.text("{\"a\":1}")), .literal(.text("."))])),
        ]), profile: .f2d),
        Fixture("f2d-json-value-provenance", Select([
            item(.call(JSONFunction.set, [.literal(.text("{}")), .literal(.text("$.a")), .bind(.text("[1]"))])),
            item(.call(JSONFunction.set, [.literal(.text("{}")), .literal(.text("$.a")), .call(JSONFunction.json, [.bind(.text("[1]"))])])),
            item(.call(JSONFunction.extract, [.literal(.text("{\"a.b\":3}")), .bind(.text("$.\"a.b\""))])),
        ]), profile: .f2d),
        Fixture("f2d-json-conversion-validation", Select([
            item(.call(JSONFunction.json, [.bind(.text(" {\"a\":1} "))])),
            item(.call(JSONFunction.jsonb, [.bind(.text("{\"a\":1}"))])),
            item(.call(JSONFunction.valid, [.bind(.text("{a:1}")), .literal(.integer(1))])),
            item(.call(JSONFunction.valid, [.bind(.text("{a:1}")), .literal(.integer(2))])),
            item(.call(JSONFunction.errorPosition, [.bind(.text("{"))])),
        ]), profile: .f2d),
        Fixture("f2d-json-arity-boundaries", Select([
            item(.call(JSONFunction.valid, [.literal(.text("{}"))])),
            item(.call(JSONFunction.extract, [.literal(.text("{}"))])),
            item(.call(JSONFunction.binaryExtract, [.literal(.text("{}"))])),
            item(.call(JSONFunction.array, [])), item(.call(JSONFunction.object, [])),
            item(.call(JSONFunction.binaryArray, [])), item(.call(JSONFunction.binaryObject, [])),
        ]), profile: .f2d),
        Fixture("f2d-json-extraction", Select([
            item(.call(JSONFunction.extract, [.bind(.text("{\"a\":1,\"n\":null}")), .bind(.text("$.a"))])),
            item(.call(JSONFunction.extract, [.bind(.text("{\"a\":1,\"n\":null}")), .bind(.text("$.n"))])),
            item(.call(JSONFunction.extract, [.bind(.text("{\"a\":1,\"n\":null}")), .bind(.text("$.missing"))])),
            item(.call(JSONFunction.extract, [.bind(.text("{}"))])),
            item(.call(JSONFunction.extract, [.bind(.text("{\"a\":1}")), .bind(.text("$.a")), .bind(.text("$.missing"))])),
            item(.call(JSONFunction.binaryExtract, [.bind(.text("{\"a\":{\"b\":2}}")), .bind(.text("$.a"))])),
        ]), profile: .f2d),
        Fixture("f2d-json-constructors", Select([
            item(.call(JSONFunction.array, [.bind(.text("[1]")), .call(JSONFunction.json, [.bind(.text("[1]"))])])),
            item(.call(JSONFunction.object, [.bind(.text("k")), .bind(.text("[1]"))])),
            item(.call(JSONFunction.binaryArray, [.literal(.integer(1))])),
            item(.call(JSONFunction.binaryObject, [.bind(.text("a")), .literal(.integer(1))])),
        ]), profile: .f2d),
        Fixture("f2d-json-invalid", Select([item(.call(JSONFunction.json, [.bind(.text("{"))]))]), profile: .f2d),
        Fixture("f2d-json-invalid-path", Select([item(.call(JSONFunction.extract, [.bind(.text("[1]")), .bind(.text("$["))]))]), profile: .f2d),
        Fixture("f2c-aggregate-ordering", Select([
            item(AggregateCall.groupConcat(column("n")).ordered(by: [WindowOrdering(column("n"), direction: .descending)]).sqlExpression),
            item(AggregateCall.groupConcat(column("n"), separator: .bind(.text("|"))).ordered(by: [WindowOrdering(column("n"), direction: .descending)]).sqlExpression),
            item(AggregateCall.stringAggregate(column("n"), separator: .bind(.text("/"))).ordered(by: [WindowOrdering(column("n"), direction: .ascending)]).sqlExpression),
            item(AggregateCall(.sum, column("n")).ordered(by: [WindowOrdering(column("n"))]).sqlExpression),
            item(AggregateCall.groupConcat(column("n"), distinct: true).ordered(by: [WindowOrdering(column("n"), direction: .descending)]).filter(SQL.Expression.binary(column("n"), .greaterThan, .bind(.integer(0))))),
        ]).from(table("sort_numbers")), profile: .f2c),
        Fixture("f2c-aggregate-ordering-null", Select([
            item(column("grp")),
            item(AggregateCall.groupConcat(column("val"), separator: .literal(.text("|"))).ordered(by: [WindowOrdering(column("val"), direction: .descending, nulls: .last)]).sqlExpression),
        ]).from(table("window_data")).groupBy([column("grp")]).orderBy([OrderingTerm(.expression(column("grp")))]), profile: .f2c),
        Fixture("f2c-string-aggregates", Select([
            item(AggregateCall.groupConcat(column("n")).sqlExpression),
            item(AggregateCall.groupConcat(column("n"), separator: .bind(.text("|"))).sqlExpression),
            item(AggregateCall.stringAggregate(column("n"), separator: .bind(.text("/"))).sqlExpression),
            item(AggregateCall.groupConcat(column("n"), distinct: true).sqlExpression),
            item(AggregateCall.groupConcat(column("n"), separator: .bind(.text("!"))).filter(SQL.Expression.binary(column("n"), .greaterThan, .bind(.integer(1))))),
        ]).from(sortedNumbers, as: Identifier("s")), profile: .f2c),
        Fixture("f2c-string-aggregate-windows", Select([
            item(column("n")),
            item(AggregateCall.groupConcat(column("n"), separator: .literal(.text("|"))).over(WindowSpec(orderBy: [WindowOrdering(column("n"))]))),
            item(AggregateCall.stringAggregate(column("n"), separator: .literal(.text("/"))).over(WindowSpec(orderBy: [WindowOrdering(column("n"))]))),
            item(AggregateCall.groupConcat(column("n")).over(Identifier("w"))),
        ]).from(table("sort_numbers")).windows([NamedWindow(Identifier("w"), WindowSpec(orderBy: [WindowOrdering(column("n"))]))]).orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2c),
        Fixture("f2c-named-windows", Select([
            item(column("id")),
            item(.window(.rowNumber, over: rankWindow)),
            item(.window(.lagDefault(column("val"), .literal(.integer(1)), .literal(.integer(-1))), over: rankWindow)),
            item(.ntile(.literal(.integer(2)), over: rankWindow)),
            item(AggregateCall.countAll().over(rankWindow)),
            item(AggregateCall(.sum, column("val")).over(runningWindow, filter: SQL.Expression.binary(column("val"), .greaterThan, .bind(.integer(10))))),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(base: rankWindow, frame: WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .currentRow)))),
        ]).from(table("window_data")).windows([
            partitionDefinition, rankDefinition,
            NamedWindow(runningWindow, WindowSpec(base: rankWindow, frame: WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .currentRow))),
        ]).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-named-window-missing", Select([item(.window(.rowNumber, over: Identifier("missing")))]), profile: .f2c),
        Fixture("f2c-named-window-override", Select([item(.window(.rowNumber, over: rankWindow))]).windows([
            NamedWindow(baseWindow, WindowSpec(partitionBy: [.literal(.integer(1))])), NamedWindow(rankWindow, WindowSpec(base: baseWindow, partitionBy: [.literal(.integer(2))])),
        ]), profile: .f2c),
        Fixture("f2c-window-frames", Select([
            item(column("id")),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))], frame: WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .following(.bind(.integer(1))))))),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.range, start: .preceding(.bind(.integer(5))), end: .currentRow)))),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.groups, start: .currentRow, end: .currentRow, exclusion: .currentRow)))),
        ]).from(table("window_data")).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-frame-exclusions", Select([
            item(column("id")),
            item(AggregateCall.countAll().over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.rows, start: .unboundedPreceding, end: .unboundedFollowing, exclusion: .noOthers)))),
            item(AggregateCall.countAll().over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.rows, start: .unboundedPreceding, end: .unboundedFollowing, exclusion: .currentRow)))),
            item(AggregateCall.countAll().over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.rows, start: .unboundedPreceding, end: .unboundedFollowing, exclusion: .group)))),
            item(AggregateCall.countAll().over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))], frame: WindowFrame(.rows, start: .unboundedPreceding, end: .unboundedFollowing, exclusion: .ties)))),
        ]).from(table("window_data")).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-frame-invalid-offset", Select([item(AggregateCall.countAll().over(WindowSpec(orderBy: [WindowOrdering(column("val"))], frame: invalidFrame)))]).from(table("window_data")), profile: .f2c),
        Fixture("f2c-window-values", Select([
            item(column("id")),
            item(.window(.lagDefault(column("val"), .bind(.integer(1)), .bind(.integer(-1))), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.leadDefault(column("val"), .literal(.integer(1)), .literal(.integer(-1))), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.firstValue(column("val")), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.lastValue(column("val")), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.nthValue(column("val"), .bind(.integer(2))), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
        ]).from(table("window_data")).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-window-offset-arities", Select([
            item(column("id")),
            item(.window(.lag(column("val")), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.lagOffset(column("val"), .literal(.integer(1))), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.lead(column("val")), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.leadOffset(column("val"), .literal(.integer(1))), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
        ]).from(table("window_data")).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-nth-invalid", Select([item(.window(.nthValue(column("val"), .literal(.integer(0))), over: WindowSpec()))]).from(table("window_data")), profile: .f2c),
        Fixture("f2c-inline-windows", Select([
            item(column("id")),
            item(.window(.rowNumber, over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(.window(.rank, over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))]))),
            item(.window(.denseRank, over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))]))),
            item(.window(.percentRank, over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))]))),
            item(.window(.cumulativeDistribution, over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val"))]))),
            item(.ntile(.bind(.integer(2)), over: WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]))),
            item(AggregateCall(.sum, column("val")).over(WindowSpec(partitionBy: [column("grp")], orderBy: [WindowOrdering(column("val")), WindowOrdering(column("id"))]), filter: SQL.Expression.binary(column("val"), .greaterThan, .bind(.integer(10))))),
        ]).from(table("window_data")).orderBy([OrderingTerm(.expression(column("id")))]), profile: .f2c),
        Fixture("f2c-ntile-invalid", Select([item(.ntile(.literal(.integer(0)), over: WindowSpec()))]).from(table("window_data")), profile: .f2c),
        Fixture("f2c-aggregate-filter", Select([
            item(AggregateCall.countAll().filter(SQL.Expression.binary(column("category"), .equal, .bind(.text("work"))))),
            item(AggregateCall(.sum, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .bind(.text("work"))))),
            item(AggregateCall(.count, column("owner_id"), distinct: true).filter(SQL.Expression.binary(column("category"), .equal, .bind(.text("work"))))),
            item(AggregateCall(.sum, column("size")).filter(integer(0))),
            item(AggregateCall.countAll().filter(null)),
        ]).from(table("documents")), profile: .f2c),
        Fixture("f2c-aggregate-filter-signatures", Select([
            item(AggregateCall(.count, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
            item(AggregateCall(.sum, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
            item(AggregateCall(.total, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
            item(AggregateCall(.average, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
            item(AggregateCall(.minimum, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
            item(AggregateCall(.maximum, column("size")).filter(SQL.Expression.binary(column("category"), .equal, .literal(.text("work"))))),
        ]).from(table("documents")), profile: .f2c),
        Fixture("f2b-with-compound-main", WithSelect([
            CommonTableExpression(Identifier("x"), columns: [Identifier("n")], body: .values(ValuesQuery([[.bind(.integer(1))]]))),
        ], body: .compound(CompoundSelect(Select([item(column("n"))]).from(table("x")))
            .appending(.unionAll, Select([item(.bind(.integer(2)))]))
            .orderBy([OrderingTerm(.ordinal(1), direction: .descending)])))),
        Fixture("f2b-with-values-main", WithSelect([
            CommonTableExpression(Identifier("x"), columns: [Identifier("n")], body: .values(ValuesQuery([[.bind(.integer(1))]]))),
        ], body: .values(ValuesQuery([[.bind(.integer(2))]])))),
        Fixture("f2b-nested-with-scalar", Select([
            item(.bind(.integer(9))),
            item(.scalarSubquery(.withSelect(WithSelect([
                CommonTableExpression(Identifier("x"), columns: [Identifier("n")], body: .values(ValuesQuery([[.bind(.integer(7))]]))),
            ], body: Select([item(column("n"))]).from(table("x")))))),
        ]), profile: .f2b),
        Fixture("f2b-nested-with-from", Select([item(column("q", "n"))])
            .from(.withSelect(WithSelect([
                CommonTableExpression(Identifier("x"), columns: [Identifier("n")], body: .values(ValuesQuery([[.bind(.integer(7))]]))),
            ], body: Select([item(column("n"))]).from(table("x")))), as: Identifier("q")), profile: .f2b),
        Fixture("f2b-query-compound-in", Select([
            item(.inSubquery(.bind(.integer(2)), .compound(CompoundSelect(Select([item(.bind(.integer(1)))]))
                .appending(.union, Select([item(.bind(.integer(2)))]))))),
            item(.exists(.values(ValuesQuery([[integer(1)]])))),
            item(RowValue([.bind(.integer(1)), .bind(.integer(2))]).inSubquery(
                .values(ValuesQuery([[.bind(.integer(1)), .bind(.integer(2))]])))),
        ]), profile: .f2b),
        Fixture("f2b-query-compound-scalar", Select([
            item(.scalarSubquery(.compound(CompoundSelect(Select([item(.bind(.integer(7)))]))
                .appending(.unionAll, Select([item(.bind(.integer(8)))]))))),
        ]), profile: .f2b),
        Fixture("f2b-query-compound-from", Select([item(column("q", "n"))])
            .from(.compound(CompoundSelect(Select([item(.bind(.integer(1)), as: "n")]))
                .appending(.unionAll, Select([item(.bind(.integer(2)))]))), as: Identifier("q"))
            .orderBy([OrderingTerm(.expression(column("q", "n")))]), profile: .f2b),
        Fixture("f2b-query-compound-join", Select([item(column("q", "n"))])
            .from(Select([item(integer(0))]), as: Identifier("t"))
            .join(.cross, .compound(CompoundSelect(Select([item(.bind(.integer(1)), as: "n")]))
                .appending(.unionAll, Select([item(.bind(.integer(2)))]))), as: Identifier("q"), constraint: .none)
            .orderBy([OrderingTerm(.expression(column("q", "n")))]), profile: .f2b),
        Fixture("f2b-recursive-cte", WithSelect([
            CommonTableExpression(Identifier("cnt"), columns: [Identifier("n")], body: .compound(
                CompoundSelect(Select([item(.bind(.integer(1)))])).appending(.unionAll,
                    Select([item(.binary(column("n"), .add, integer(1)))]).from(table("cnt"))
                        .where(.binary(column("n"), .lessThan, .bind(.integer(5))))))),
        ], recursive: true, body: Select([item(column("n"))]).from(table("cnt"))
            .orderBy([OrderingTerm(.expression(column("n")))]))),
        Fixture("f2b-cte-materialization", WithSelect([
            CommonTableExpression(Identifier("numbers"), columns: [Identifier("n")], materialization: .materialized,
                                  body: .values(ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]]))),
            CommonTableExpression(Identifier("filtered"), materialization: .notMaterialized,
                                  body: .select(Select([item(column("n"))]).from(table("numbers"))
                                    .where(.binary(column("n"), .greaterThan, .bind(.integer(1)))))),
        ], body: Select([item(column("n"))]).from(table("filtered"))
            .orderBy([OrderingTerm(.expression(column("n")))]))),
        Fixture("f2b-compound-values-first", CompoundSelect(ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]]))
            .appending(.unionAll, Select([item(.bind(.integer(3)))]))
            .orderBy([OrderingTerm(.ordinal(1), direction: .descending)]).limit(.bind(.integer(2)))),
        Fixture("f2b-compound-values-last", CompoundSelect(Select([item(.bind(.integer(1)))]))
            .appending(.unionAll, ValuesQuery([[.bind(.integer(2))], [.bind(.integer(3))]]))),
        Fixture("f2b-values-join", Select([item(column("a", "n")), item(column("v", "column1"))])
            .from(table("sort_numbers", as: "a"))
            .join(.left, ValuesQuery([[.bind(.integer(2))], [.bind(.integer(3))]]), as: Identifier("v"),
                  constraint: .on(.binary(column("a", "n"), .equal, column("v", "column1"))))
            .orderBy([OrderingTerm(.expression(column("a", "n")))]), profile: .f2b),
        Fixture("f2b-values-from", Select([item(.bind(.integer(9))), item(column("v", "column1")), item(column("v", "column2"))])
            .from(ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))], [.bind(.integer(2)), .bind(.text("y"))]]), as: Identifier("v"))
            .orderBy([OrderingTerm(.expression(column("v", "column1")))]), profile: .f2b),
        Fixture("f2b-values", ValuesQuery([
            [.bind(.integer(1)), .bind(.text("x"))],
            [.bind(.integer(2)), .bind(.text("y"))],
        ])),
        Fixture("f2b-values-null", ValuesQuery([[null], [integer(1)]])),
        Fixture("f2b-compound-order-limit", CompoundSelect(Select([item(.bind(.integer(1)))]))
            .appending(.unionAll, Select([item(.bind(.integer(2)))]))
            .orderBy([OrderingTerm(.ordinal(1), direction: .descending)])
            .limit(.bind(.integer(1)), offset: .bind(.integer(0)))),
        Fixture("f2b-compound-invalid-order", CompoundSelect(Select([item(integer(1))]))
            .appending(.unionAll, Select([item(integer(2))]))
            .orderBy([OrderingTerm(.expression(.binary(integer(1), .add, integer(1))))])),
        Fixture("f2b-union", CompoundSelect(Select([item(.bind(.integer(1)))])).appending(.union, Select([item(.bind(.integer(1)))]))),
        Fixture("f2b-union-all", CompoundSelect(Select([item(.bind(.integer(1)))])).appending(.unionAll, Select([item(.bind(.integer(1)))]))),
        Fixture("f2b-intersect", CompoundSelect(Select([item(.bind(.integer(1)))])).appending(.intersect, Select([item(.bind(.integer(1)))]))),
        Fixture("f2b-except", CompoundSelect(Select([item(.bind(.integer(1)))])).appending(.except, Select([item(.bind(.integer(2)))]))),
        Fixture("f2b-compound-order", CompoundSelect(Select([item(integer(1))])).appending(.union, Select([item(integer(2))])).appending(.except, Select([item(integer(1))]))),
        Fixture("f2b-compound-null", CompoundSelect(Select([item(null)])).appending(.union, Select([item(null)]))),
        Fixture("f2b-compound-wrong-width", CompoundSelect(Select([item(integer(1))]))
            .appending(.union, Select([item(integer(1)), item(integer(2))]))),
        Fixture("f2b-derived-join", Select([item(.bind(.integer(9))), item(column("a", "n")), item(column("q", "n"))])
            .from(table("sort_numbers", as: "a"))
            .join(.left, Select([item(.bind(.integer(2)), as: "n")]), as: Identifier("q"),
                  constraint: .on(.binary(column("a", "n"), .equal, column("q", "n"))))
            .orderBy([OrderingTerm(.expression(column("a", "n")))]), profile: .f2b),
        Fixture("f2a-registered-scalar", Select([
            item(.call(RegisteredScalarFunction(Identifier("fixture\"sum"), minimumArguments: 2, maximumArguments: 2),
                       [.bind(.integer(2)), .bind(.integer(3))])),
            item(.call(RegisteredScalarFunction(Identifier("fixture\"sum"), minimumArguments: 2, maximumArguments: 2),
                       [null, integer(3)])),
        ]), profile: .f2a),
        Fixture("f2a-registered-missing", Select([
            item(.call(RegisteredScalarFunction(Identifier("fixture_missing"), minimumArguments: 0, maximumArguments: 0), [])),
        ]), profile: .f2a),
        Fixture("f2b-derived-source", Select([item(.bind(.integer(3))), item(column("q", "n"))])
            .from(Select([item(.bind(.integer(7)), as: "n")]), as: Identifier("q"))
            .where(.binary(column("q", "n"), .greaterThan, .bind(.integer(5)))), profile: .f2b),
        Fixture("f2b-row-in-subquery", Select([
            item(RowValue([.bind(.integer(1)), .bind(.integer(2))]).inSubquery(
                Select([item(.bind(.integer(1))), item(.bind(.integer(2)))]))),
            item(RowValue([integer(1), null]).inSubquery(Select([item(integer(1)), item(integer(2))]))),
            item(RowValue([integer(1), integer(2)]).notInSubquery(Select([item(integer(1)), item(integer(3))]))),
            item(RowValue([null, integer(2)]).notInSubquery(Select([item(integer(1)), item(integer(2))]).where(integer(0)))),
        ]), profile: .f2b),
        Fixture("f2b-row-in-wrong-width", Select([
            item(RowValue([integer(1), integer(2)]).inSubquery(Select([item(integer(1))]))),
        ]), profile: .f2b),
        Fixture("f2b-row-in-wildcard", Select([
            item(RowValue([integer(1), integer(2)]).inSubquery(
                Select([.wildcard(table: nil)]).from(table("expression_data"))
                    .where(.binary(column("x"), .equal, integer(1))))),
        ]), profile: .f2b),
        Fixture("f2b-in-subquery", Select([
            item(.inSubquery(.bind(.integer(2)), Select([item(column("n"))]).from(table("sort_numbers")))),
            item(.inSubquery(.bind(.integer(3)), Select([item(column("n"))]).from(table("sort_numbers")), negated: true)),
            item(.inSubquery(null, Select([item(column("n"))]).from(table("sort_numbers")))),
            item(.inSubquery(integer(3), Select([item(column("a"))]).from(table("typed")), negated: true)),
            item(.inSubquery(null, Select([item(integer(1))]).where(integer(0)), negated: true)),
        ]), profile: .f2b),
        Fixture("f2b-in-wrong-width", Select([
            item(.inSubquery(integer(1), Select([item(integer(1)), item(integer(2))]))),
        ]), profile: .f2b),
        Fixture("f2b-scalar-subquery", Select([
            item(.bind(.integer(3))),
            item(.scalarSubquery(Select([item(.bind(.integer(7)))])
                .where(.binary(.bind(.integer(1)), .equal, .bind(.integer(1)))))),
            item(.bind(.integer(9))),
            item(.scalarSubquery(Select([item(integer(42))]).where(integer(0)))),
            item(.exists(Select([item(integer(1))]).where(integer(0)), negated: true)),
        ]), profile: .f2b),
        Fixture("f2b-scalar-wrong-width", Select([
            item(.scalarSubquery(Select([item(integer(1)), item(integer(2))]))),
        ]), profile: .f2b),
        Fixture("f2b-correlated-exists", Select([
            item(column("o", "name")),
            item(.exists(Select([item(integer(1))]).from(table("documents", as: "d"))
                .where(.binary(.binary(column("d", "owner_id"), .equal, column("o", "id")),
                               .and, .binary(column("d", "size"), .greaterThan, .bind(.integer(100))))))),
        ]).from(table("owners", as: "o"))
          .orderBy([OrderingTerm(.expression(column("o", "id")))]), profile: .f2b),
        Fixture("f2b-correlated-scalar", Select([
            item(column("o", "name")),
            item(.scalarSubquery(Select([item(.call(.maximum, [column("d", "size")]))])
                .from(table("documents", as: "d"))
                .where(.binary(column("d", "owner_id"), .equal, column("o", "id"))))),
        ]).from(table("owners", as: "o"))
          .orderBy([OrderingTerm(.expression(column("o", "id")))]), profile: .f2b),
        Fixture("f2b-left-outer", Select([item(column("l", "n")), item(column("r", "n"))])
            .from(table("sort_numbers", as: "l"))
            .join(Join(.leftOuter, table("join_numbers", as: "r"),
                       constraint: .on(.binary(column("l", "n"), .equal, column("r", "n")))))
            .orderBy([OrderingTerm(.expression(column("l", "n")))]), profile: .f2b),
        Fixture("f2b-natural-inner", Select([item(column("n"))]).from(table("sort_numbers"))
            .join(Join(.natural, table("join_numbers"), constraint: .none))
            .orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2b),
        Fixture("f2b-natural-left", Select([item(column("n"))]).from(table("sort_numbers"))
            .join(Join(.naturalLeft, table("join_numbers"), constraint: .none))
            .orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2b),
        Fixture("f2b-natural-right", Select([item(column("n"))]).from(table("sort_numbers"))
            .join(Join(.naturalRight, table("join_numbers"), constraint: .none))
            .orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2b),
        Fixture("f2b-right-join", Select([item(column("l", "n")), item(column("r", "n"))])
            .from(table("sort_numbers", as: "l"))
            .join(Join(.rightOuter, table("join_numbers", as: "r"),
                       constraint: .on(.binary(column("l", "n"), .equal, column("r", "n")))))
            .orderBy([OrderingTerm(.expression(column("r", "n")))]), profile: .f2b),
        Fixture("f2b-full-using", Select([item(column("n"))])
            .from(table("sort_numbers"))
            .join(Join(.full, table("join_numbers"), constraint: .using([Identifier("n")])))
            .orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2b),
        Fixture("f2b-natural-full", Select([item(column("n"))])
            .from(table("sort_numbers"))
            .join(Join(.naturalFull, table("join_numbers"), constraint: .none))
            .orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2b),
        Fixture("f2b-comma-from", Select([item(column("l", "n")), item(column("r", "n"))])
            .from(table("sort_numbers", as: "l"))
            .join(Join(.comma, table("join_numbers", as: "r"), constraint: .none))
            .where(.binary(column("l", "n"), .lessThan, column("r", "n")))
            .orderBy([OrderingTerm(.expression(column("l", "n"))), OrderingTerm(.expression(column("r", "n")))]), profile: .f2b),
        Fixture("f2b-comma-left-join", Select([item(column("l", "n")), item(column("r", "n")), item(column("x", "n"))])
            .from(table("sort_numbers", as: "l"))
            .join(Join(.comma, table("join_numbers", as: "r"), constraint: .none))
            .join(Join(.left, table("join_numbers", as: "x"),
                       constraint: .on(.binary(column("x", "n"), .equal, column("l", "n")))))
            .orderBy([OrderingTerm(.expression(column("l", "n"))), OrderingTerm(.expression(column("r", "n")))]), profile: .f2b),
        Fixture("f2b-comma-right-join", Select([item(column("l", "n")), item(column("r", "n")), item(column("x", "n"))])
            .from(table("sort_numbers", as: "l"))
            .join(Join(.comma, table("join_numbers", as: "r"), constraint: .none))
            .join(Join(.right, table("join_numbers", as: "x"),
                       constraint: .on(.binary(column("x", "n"), .equal, column("l", "n")))))
            .orderBy([OrderingTerm(.expression(column("x", "n"))), OrderingTerm(.expression(column("r", "n")))]), profile: .f2b),
        Fixture("f2b-group-left-join", Select([.wildcard(table: nil)])
            .from(table("sort_numbers", as: "l"))
            .join(.left, JoinGroup(table("join_numbers", as: "r"))
                .join(Join(.inner, table("sort_numbers", as: "x"), constraint: .on(.binary(column("x", "n"), .equal, column("r", "n"))))),
                constraint: .on(.binary(column("r", "n"), .equal, column("l", "n"))))
            .orderBy([OrderingTerm(.expression(column("l", "n")))]), profile: .f2b),
        Fixture("f2b-group-comma", Select([item(column("l", "n")), item(column("r", "n")), item(column("v", "m"))])
            .from(table("sort_numbers", as: "l"))
            .join(.left, JoinGroup(.select(Select([item(.bind(.integer(9)), as: "m")])), as: Identifier("v"))
                .join(Join(.comma, table("join_numbers", as: "r"), constraint: .none)),
                constraint: .on(.binary(column("r", "n"), .equal, column("l", "n"))))
            .orderBy([OrderingTerm(.expression(column("l", "n")))]), profile: .f2b),
        Fixture("f2b-group-nested", Select([.wildcard(table: nil)])
            .from(table("sort_numbers", as: "l"))
            .join(.full, JoinGroup(table("join_numbers", as: "r"))
                .join(.right, JoinGroup(table("sort_numbers", as: "x")).join(Join(.natural, table("sort_numbers", as: "y"), constraint: .none)),
                      constraint: .using([Identifier("n")])), constraint: .using([Identifier("n")]))
            .orderBy([OrderingTerm(.ordinal(1))]), profile: .f2b),
        Fixture("f2b-comma-derived", Select([item(column("t", "n")), item(column("q", "m"))])
            .from(table("sort_numbers", as: "t"))
            .join(.comma, Select([item(.bind(.integer(9)), as: "m")]), as: Identifier("q"), constraint: .none)
            .where(.binary(column("t", "n"), .equal, .bind(.integer(2)))), profile: .f2b),
        Fixture("f2b-comma-json-each", Select([item(column("t", "n")), item(column("j", "value"))])
            .from(table("sort_numbers", as: "t"))
            .join(.comma, JSONTableFunction.each, arguments: [.call(JSONFunction.array, [column("t", "n"), .binary(column("t", "n"), .add, .bind(.integer(10)))])], as: Identifier("j"), constraint: .none)
            .orderBy([OrderingTerm(.expression(column("t", "n"))), OrderingTerm(.expression(column("j", "key")))]), profile: .f2d),
        Fixture("f2b-indexed-by", Select([item(column("e", "x"))])
            .from(TableReference(QualifiedName("expression_data"), alias: Identifier("e"), index: .indexedBy(Identifier("expression_xy"))))
            .where(.binary(.binary(column("e", "x"), .add, column("e", "y")), .equal, .bind(.integer(3))))
            .orderBy([OrderingTerm(.expression(column("e", "x")))]), profile: .f2b),
        Fixture("f2b-not-indexed", Select([item(column("x"))])
            .from(TableReference(QualifiedName("expression_data"), index: .notIndexed))
            .where(.binary(.binary(column("x"), .add, column("y")), .equal, .bind(.integer(3))))
            .orderBy([OrderingTerm(.expression(column("x")))]), profile: .f2b),
        Fixture("f2b-missing-index", Select([item(column("x"))])
            .from(TableReference(QualifiedName("expression_data"), index: .indexedBy(Identifier("missing_index")))), profile: .f2b),
        Fixture("f2a-row-between", Select([
            item(RowValue([.bind(.integer(1)), .bind(.integer(2))]).between(
                RowValue([.bind(.integer(1)), .bind(.integer(1))]),
                and: RowValue([.bind(.integer(1)), .bind(.integer(3))]))),
            item(RowValue([integer(1), null]).between(RowValue([integer(1), integer(1)]),
                                                     and: RowValue([integer(1), integer(3)]))),
            item(RowValue([integer(1), integer(2)]).notBetween(RowValue([integer(1), integer(3)]),
                                                            and: RowValue([integer(1), integer(4)]))),
            item(RowValue([integer(1), null]).compared(.isDistinctFrom, to: RowValue([integer(1), null]))),
            item(RowValue([integer(1), null]).compared(.isNotDistinctFrom, to: RowValue([integer(1), null]))),
        ]), profile: .f2a),
        Fixture("f2a-row-membership", Select([
            item(RowValue([.bind(.integer(1)), .bind(.integer(2))]).inRows([
                RowValue([.bind(.integer(1)), .bind(.integer(2))]),
                RowValue([.bind(.integer(3)), .bind(.integer(4))]),
            ])),
            item(RowValue([integer(1), null]).inRows([RowValue([integer(1), integer(2)])])),
            item(RowValue([integer(1), integer(2)]).notInRows([])),
        ]), profile: .f2a),
        Fixture("f2a-row-comparisons", Select([
            item(RowValue([.bind(.integer(1)), .bind(.integer(2))]).compared(.lessThan,
                 to: RowValue([.bind(.integer(1)), .bind(.integer(3))]))),
            item(RowValue([integer(1), null]).compared(.equal, to: RowValue([integer(1), null]))),
            item(RowValue([integer(1), null]).compared(.is, to: RowValue([integer(1), null]))),
            item(RowValue([integer(2), integer(1)]).compared(.greaterThan, to: RowValue([integer(1), integer(9)]))),
        ]), profile: .f2a),
        Fixture("f2a-match-table", Select([item(column("body"))])
            .from(table("docs_fts"))
            .where(.binary(column("docs_fts"), .match, .bind(.text("apple")))), profile: .f2a),
        Fixture("f2a-match-column", Select([item(column("body"))])
            .from(table("docs_fts"))
            .where(.binary(column("body"), .match, .bind(.text("apple")))), profile: .f2a),
        Fixture("f2a-not-match-fts", Select([item(column("body"))])
            .from(table("docs_fts"))
            .where(.binary(column("docs_fts"), .notMatch, .bind(.text("apple")))), profile: .f2a),
        Fixture("f2a-match-invalid-context", Select([
            item(.binary(.bind(.text("abc")), .match, .bind(.text("abc")))),
        ]), profile: .f2a),
        Fixture("f2a-regexp", Select([
            item(.binary(.bind(.text("abc")), .regexp, .bind(.text("^a")))),
            item(.binary(.bind(.text("xyz")), .notRegexp, .bind(.text("^a")))),
            item(.binary(null, .regexp, .bind(.text("^a")))),
        ]), profile: .f2a),
        Fixture("f2a-likelihood", Select([
            item(.call(.likelihood, [.bind(.integer(7)), .literal(.real(0.25))])),
            item(.call(.likely, [null])),
            item(.call(.unlikely, [integer(3)])),
        ]), profile: .f2a),
        Fixture("f2a-date-time", Select([
            item(.call(.date, [.bind(.text("2024-01-02 03:04:05"))])),
            item(.call(.time, [.literal(.text("2024-01-02 03:04:05"))])),
            item(.call(.dateTime, [.literal(.text("2024-01-02 03:04:05"))])),
            item(.call(.julianDay, [.literal(.text("2000-01-01"))])),
            item(.call(.unixEpoch, [.literal(.text("1970-01-01"))])),
            item(.call(.strftime, [.literal(.text("%Y-%m-%d")), .literal(.text("2024-01-02"))])),
            item(.call(.timeDiff, [.literal(.text("2024-01-02")), .literal(.text("2024-01-01"))])),
            item(.call(.strftime, [])),
        ]), profile: .f2a),
        Fixture("f2a-sqlite-utilities", Select([
            item(.call(.typeOf, [.call(.randomValue, [])])),
            item(.call(.length, [.call(.randomBlob, [.bind(.integer(4))])])),
            item(.call(.hex, [.call(.zeroBlob, [integer(2)])])),
            item(.call(.typeOf, [.call(.changes, [])])),
            item(.call(.typeOf, [.call(.totalChanges, [])])),
            item(.call(.typeOf, [.call(.lastInsertRowID, [])])),
            item(.call(.typeOf, [.call(.sqliteVersion, [])])),
            item(.call(.typeOf, [.call(.sqliteSourceID, [])])),
            item(.call(.sqliteCompileOptionGet, [integer(-1)])),
            item(.call(.sqliteCompileOptionUsed, [null])),
        ]), profile: .f2a),
        Fixture("f2a-numeric-conditional", Select([
            item(.call(.round, [.bind(.real(2.345)), integer(2)])),
            item(.call(.sign, [integer(-5)])),
            item(.call(.sign, [.literal(.text("not-a-number"))])),
            item(.call(.iif, [integer(0), .literal(.text("first")), integer(1), .bind(.text("second")), .literal(.text("fallback"))])),
            item(.call(.ifFunction, [integer(0), .literal(.text("unused"))])),
            item(.call(.iif, [integer(1), integer(7), .call(.absolute, [.literal(.integer(Int64.min))])])),
        ]), profile: .f2a),
        Fixture("f2a-variadic-text", Select([
            item(.call(.character, [integer(65), integer(128_512)])),
            item(.call(.character, [])),
            item(.call(.format, [.literal(.text("%s-%d")), .bind(.text("x")), integer(7)])),
            item(.call(.format, [])),
            item(.call(.concat, [.literal(.text("a")), null, .literal(.text("b"))])),
            item(.call(.concatWS, [.literal(.text("-")), .literal(.text("a")), null, .literal(.text("b"))])),
        ]), profile: .f2a),
        Fixture("f2a-text-functions", Select([
            item(.call(.instr, [.literal(.text("abca")), .literal(.text("bc"))])),
            item(.call(.replace, [.literal(.text("a-b-a")), .literal(.text("-")), .literal(.text("/"))])),
            item(.call(.trim, [.literal(.text("..ab..")), .literal(.text("."))])),
            item(.call(.leftTrim, [.literal(.text("..ab..")), .literal(.text("."))])),
            item(.call(.rightTrim, [.literal(.text("..ab..")), .literal(.text("."))])),
            item(.call(.unicode, [.bind(.text("\u{E9}"))])),
            item(.call(.unhex, [.bind(.text("41 42")), .literal(.text(" "))])),
            item(.call(.unhex, [.literal(.text("GG"))])),
            item(.call(.quote, [.literal(.text("O'Reilly"))])),
        ]), profile: .f2a),
        Fixture("f2a-scalar-functions", Select([
            item(.call(.ifNull, [null, .bind(.text("fallback"))])),
            item(.call(.substring, [.literal(.text("abcdef")), integer(2), integer(3)])),
            item(.call(.substring, [.literal(.text("abcdef")), integer(-2)])),
            item(.call(.octetLength, [.bind(.text("\u{E9}"))])),
            item(.call(.octetLength, [null])),
        ]), profile: .f2a),
        Fixture("f2a-json-malformed", Select([
            item(.binary(.bind(.text("{")), .jsonValue, .bind(.text("a")))),
        ]), profile: .f2a),
        Fixture("f2a-json-operators", Select([
            item(.binary(.bind(.text("{\"a\":\"x\",\"n\":null}")), .jsonText, .bind(.text("a")))),
            item(.binary(.bind(.text("{\"a\":\"x\",\"n\":null}")), .jsonValue, .bind(.text("a")))),
            item(.binary(.bind(.text("{\"a\":\"x\",\"n\":null}")), .jsonValue, .bind(.text("n")))),
            item(.binary(.bind(.text("{\"a\":\"x\",\"n\":null}")), .jsonText, .bind(.text("missing")))),
            item(.binary(.bind(.text("{\"a\":\"x\",\"n\":null}")), .jsonText, .bind(.text("n")))),
        ]), profile: .f2a),
        Fixture("f2a-cast", Select([
            item(.cast(.bind(.text("12.9")), as: .integer)),
            item(.cast(.bind(.text("7")), as: .real)),
            item(.call(.typeOf, [.cast(integer(1), as: .text)])),
            item(.call(.hex, [.cast(.literal(.text("abc")), as: .blob)])),
            item(.cast(.literal(.text("123")), as: .numeric)),
            item(.cast(null, as: .integer)),
            item(.cast(.literal(.text("abc")), as: .integer)),
        ]), profile: .f2a),
        Fixture("f2a-case", Select([
            item(.caseExpression(base: .bind(.integer(2)), arms: [
                CaseArm(.bind(.integer(1)), then: .bind(.text("first"))),
                CaseArm(.bind(.integer(2)), then: .bind(.text("second"))),
            ], otherwise: .bind(.text("fallback")))),
            item(.caseExpression(arms: [
                CaseArm(null, then: integer(10)), CaseArm(integer(1), then: integer(20)),
            ], otherwise: integer(30))),
            item(.caseExpression(arms: [CaseArm(integer(1), then: integer(7))],
                                 otherwise: .call(.absolute, [.literal(.integer(Int64.min))]))),
            item(.caseExpression(arms: [CaseArm(integer(0), then: integer(4))])),
        ]), profile: .f2a),
        Fixture("f2a-keywords", Select([
            item(.keyword(.trueLiteral)), item(.keyword(.falseLiteral)),
            item(.call(.typeOf, [.keyword(.currentDate)])),
            item(.call(.typeOf, [.keyword(.currentTime)])),
            item(.call(.typeOf, [.keyword(.currentTimestamp)])),
        ]), profile: .f2a),
        Fixture("f2a-keyword-shadowing", Select([
            item(.keyword(.trueLiteral)), item(.keyword(.falseLiteral)),
        ]).from(table("keyword_shadow")), profile: .f2a),
        Fixture("f2a-glob", Select([
            item(.glob(.bind(.text("abc")), pattern: .bind(.text("a*")))),
            item(.glob(.literal(.text("ABC")), pattern: .literal(.text("a*")))),
            item(.glob(.literal(.text("abc")), pattern: .literal(.text("a?c")), negated: true)),
            item(.glob(null, pattern: .literal(.text("*")))),
        ]), profile: .f2a),
        Fixture("f2a-like-invalid-escape", Select([
            item(.like(.bind(.text("abc")), pattern: .bind(.text("a%")), escape: .bind(.text("!!")))),
        ]), profile: .f2a),
        Fixture("f2a-like", Select([
            item(.like(.bind(.text("a_b")), pattern: .bind(.text("a!_b")), escape: .bind(.text("!")))),
            item(.like(.literal(.text("abc")), pattern: .literal(.text("a%")), negated: true)),
            item(.like(null, pattern: .literal(.text("x%")))),
            item(.like(.literal(.text("ABC")), pattern: .literal(.text("abc")))),
        ]), profile: .f2a),
        Fixture("f2a-distinct-comparisons", Select([
            item(.binary(null, .isDistinctFrom, null)),
            item(.binary(null, .isNotDistinctFrom, null)),
            item(.binary(null, .isDistinctFrom, integer(1))),
            item(.binary(integer(1), .isNotDistinctFrom, integer(1))),
            item(.binary(.bind(.text("1")), .isDistinctFrom, integer(1))),
        ]), profile: .f2a),
        Fixture("f2a-bitwise", Select([
            item(.binary(.bind(.integer(6)), .bitwiseAnd, .bind(.integer(3)))),
            item(.binary(integer(6), .bitwiseOr, integer(3))),
            item(.binary(integer(1), .shiftLeft, integer(3))),
            item(.binary(integer(-8), .shiftRight, integer(2))),
            item(.binary(integer(8), .shiftLeft, integer(-1))),
            item(.binary(null, .bitwiseAnd, integer(1))),
        ]), profile: .f2a),
        Fixture("scalar-functions", Select([
            item(.call(.length, [.literal(.text("abc"))])),
            item(.call(.lower, [.literal(.text("ABC"))])),
            item(.call(.upper, [.literal(.text("abc"))])),
            item(.call(.absolute, [integer(-7)])),
            item(.call(.coalesce, [null, integer(4), integer(5)])),
            item(.call(.nullIf, [integer(4), integer(4)])),
            item(.call(.typeOf, [integer(4)])),
            item(.call(.minimum, [integer(3), integer(2)])),
            item(.call(.maximum, [integer(3), integer(2)])),
        ])),
        Fixture("aggregate-functions", Select([
            item(.countAll()), item(.call(.count, [a], distinct: true)),
            item(.call(.sum, [a])), item(.call(.total, [a])),
            item(.call(.average, [a])), item(.call(.minimum, [a])),
            item(.call(.maximum, [a])),
        ]).from(table("typed"))),
        Fixture("comparison-null-logic", Select([
            item(.binary(integer(2), .equal, integer(2))),
            item(.binary(integer(2), .notEqual, integer(3))),
            item(.binary(integer(2), .lessThan, integer(3))),
            item(.binary(integer(3), .lessThanOrEqual, integer(3))),
            item(.binary(integer(3), .greaterThan, integer(2))),
            item(.binary(integer(3), .greaterThanOrEqual, integer(3))),
            item(.binary(null, .is, null)),
            item(.binary(null, .isNot, null)),
            item(.isNull(null, negated: true)),
            item(.unary(.not, null)),
            item(.binary(null, .and, integer(0))),
            item(.binary(null, .or, integer(1))),
        ])),
        Fixture("arithmetic-concatenation", Select([
            item(.binary(integer(7), .add, integer(3))),
            item(.binary(integer(7), .subtract, integer(3))),
            item(.binary(integer(7), .multiply, integer(3))),
            item(.binary(integer(7), .divide, integer(3))),
            item(.binary(integer(7), .remainder, integer(3))),
            item(.unary(.plus, integer(7))),
            item(.unary(.minus, integer(7))),
            item(.binary(.literal(.text("a")), .concatenate, .literal(.text("b")))),
        ])),
        Fixture("bitwise-not", Select([
            item(.unary(.bitwiseNot, integer(0))),
            item(.unary(.bitwiseNot, integer(-1))),
            item(.unary(.bitwiseNot, null)),
        ])),
        Fixture("cross-join", Select([item(.countAll())])
            .from(table("sort_numbers", as: "s"))
            .join(Join(.cross, table("typed", as: "t"), constraint: .none))),
        Fixture("inner-using", Select([item(.countAll())])
            .from(table("sort_numbers", as: "s"))
            .join(Join(.inner, table("sort_numbers", as: "r"), constraint: .using([Identifier("n")])))),
        Fixture("left-using", Select([item(.countAll()), item(.call(.count, [column("r", "n")]))])
            .from(table("sort_numbers", as: "s"))
            .join(Join(.left, table("join_numbers", as: "r"), constraint: .using([Identifier("n")])))),
        Fixture("null-membership", Select([
            item(.binary(null, .equal, null)),
            item(.isNull(null)),
            item(.inList(integer(5), [null])),
            item(.inList(integer(5), [null], negated: true)),
            item(.inList(null, [])),
            item(.inList(null, [], negated: true)),
        ])),
        Fixture("grouping", Select([
            item(.binary(integer(9), .subtract, .binary(integer(4), .subtract, integer(1)))),
            item(.binary(.binary(integer(9), .subtract, integer(4)), .subtract, integer(1))),
            item(.binary(.binary(integer(1), .add, integer(2)), .multiply, integer(3))),
            item(.binary(integer(1), .add, .binary(integer(2), .multiply, integer(3)))),
        ])),
        Fixture("affinity", Select([
            item(.binary(a, .equal, textOne)),
            item(.binary(.unary(.plus, a), .equal, textOne)),
        ]).from(table("typed"))
            .where(.isNull(a, negated: true))
            .orderBy([OrderingTerm(.expression(a))])),
        Fixture("ordinal-order", Select([item(n)])
            .from(table("sort_numbers"))
            .orderBy([OrderingTerm(.ordinal(1))])),
        Fixture("parameter-order", Select([item(n)])
            .from(table("sort_numbers"))
            .orderBy([
                OrderingTerm(.expression(.bind(.integer(1)))),
                OrderingTerm(.expression(column("rowid"))),
            ])),
        Fixture("collation-order", Select([
            item(.binary(collationLeft, .equal, collationRight)),
            item(.binary(collationRight, .equal, collationLeft)),
        ])),
        Fixture("unicode-text", Select([
            item(.binary(.bind(.text(nfc)), .equal, .bind(.text(nfd)))),
            item(.call(.hex, [.bind(.text(nfc))])),
            item(.call(.hex, [.bind(.text(nfd))])),
        ])),
        Fixture("unicode-identifiers", Select([
            item(column(nfd)), item(column(nfc)), item(column("quote\"column")),
        ]).from(table("odd.table"))),
        Fixture("qualified-quoted-names", Select([
            item(column("o", "quote\"column"), as: "alias\";--"),
            item(column("o", "semi;--")),
            item(.literal(.text("rock'n'roll\\folder"))),
        ]).from(TableReference(
            QualifiedName([Identifier("main"), Identifier("odd.table")]),
            alias: Identifier("o")
        ))),
        Fixture("qualified-wildcard", Select([.wildcard(table: Identifier("q"))])
            .from(table("sort_numbers", as: "q"))
            .orderBy([OrderingTerm(.expression(column("q", "n")))])),
        Fixture("nul-bindings", Select([
            item(.call(.hex, [.bind(.text("a\u{0}b"))])),
            item(.call(.hex, [.bind(.blob([0x61, 0, 0x62]))])),
        ])),
        Fixture("mixed-bindings", Select([
            item(.bind(.text("sensitive'); DROP TABLE documents; --"))),
            item(.bind(.integer(Int64.min))),
            item(.bind(.integer(Int64.max))),
            item(.bind(.real(1.25))),
            item(.bind(.text("sensitive'); DROP TABLE documents; --"))),
            item(.bind(.null)),
            item(.bind(.blob([0, 0xFF, 0x27, 0x22]))),
        ])),
        Fixture("index-canonical", Select([item(x)])
            .from(table("expression_data"))
            .where(.binary(.binary(x, .add, y), .equal, .bind(.integer(3))))
            .orderBy([OrderingTerm(.expression(x))])),
        Fixture("index-reversed", Select([item(x)])
            .from(table("expression_data"))
            .where(.binary(.binary(y, .add, x), .equal, .bind(.integer(3))))
            .orderBy([OrderingTerm(.expression(x))])),
        Fixture("join-group-having-limit", realistic),
        Fixture("nulls-last", Select([item(a)]).from(table("typed"))
            .orderBy([OrderingTerm(.expression(a), direction: .ascending, nulls: .last)])),
        Fixture("duplicate-output-alias", Select([
            item(integer(1), as: "same"), item(integer(2), as: "same"),
        ])),
        Fixture("empty-blob", Select([
            item(.call(.typeOf, [.literal(.blob([]))])),
            item(.call(.length, [.literal(.blob([]))])),
            item(.call(.hex, [.bind(.blob([]))])),
        ])),
        Fixture("duckdb-null-sorting", Select([item(a)]).from(table("typed"))
            .orderBy([OrderingTerm(.expression(a), direction: .descending)])),
        Fixture("duckdb-real-literal", Select([
            item(.binary(.literal(.real(0.1)), .add, .literal(.real(0.2)))),
            item(.literal(.real(1e20))), item(.literal(.real(-2.5e-7))),
        ])),
        Fixture("duckdb-real-division", Select([
            item(.binary(.binary(.literal(.real(1)), .multiply, column("x")), .divide, column("y"))),
            item(.binary(.binary(.literal(.real(1)), .multiply, column("x")), .divide, .binary(column("x"), .subtract, integer(1)))),
            item(.binary(.bind(.integer(7)), .divide, .bind(.real(2)))),
        ]).from(table("expression_data")).orderBy([OrderingTerm(.expression(column("x")))])),
        Fixture("duckdb-intersect-first", CompoundSelect(Select([item(integer(2), as: "n")]))
            .appending(.intersect, Select([item(column("n"))]).from(table("sort_numbers")))
            .appending(.union, Select([item(column("n"))]).from(table("join_numbers")))
            .appending(.except, Select([item(integer(9))]))
            .orderBy([OrderingTerm(.ordinal(1))])),
        Fixture("duckdb-real-binding", Select([item(column("n"))]).from(table("sort_numbers"))
            .where(.binary(column("n"), .greaterThan, .bind(.real(1.5))))),
        Fixture("duckdb-bits", Select([
            item(.binary(column("x"), .bitwiseAnd, .bind(.integer(1)))), item(.binary(column("x"), .bitwiseOr, integer(4))),
            item(.unary(.bitwiseNot, column("x"))),
        ]).from(table("expression_data")).orderBy([OrderingTerm(.expression(column("x")))]), profile: .f2a),
        Fixture("duckdb-aggregates", Select([
            item(column("category")), item(.countAll()), item(.call(.count, [column("owner_id")], distinct: true)),
            item(.call(.sum, [column("size")])), item(.call(.average, [column("size")])),
            item(.call(.minimum, [column("title")])), item(.call(.maximum, [column("size")])),
        ]).from(table("documents")).groupBy([column("category")])
            .orderBy([OrderingTerm(.expression(column("category")))])),
        Fixture("duckdb-aggregates-empty", Select([
            item(.countAll()), item(.call(.sum, [column("size")])), item(.call(.average, [column("size")])),
            item(.call(.maximum, [column("size")])),
        ]).from(table("documents")).where(.binary(column("size"), .greaterThan, .bind(.integer(999))))),
        Fixture("duckdb-scalar-functions", Select([
            item(.call(.length, [.bind(.text("e\u{301}👋"))])), item(.call(.absolute, [.bind(.integer(-7))])),
            item(.call(.coalesce, [null, column("n"), integer(0)])), item(.call(.nullIf, [column("n"), integer(2)])),
            item(.binary(.binary(.bind(.text("a")), .concatenate, column("n")), .concatenate, .bind(.text("é")))),
        ]).from(table("sort_numbers")).orderBy([OrderingTerm(.expression(column("n")))])),
        Fixture("duckdb-text-sorting", Select([item(column("name"))]).from(table("owners"))
            .where(.binary(column("name"), .lessThan, .bind(.text("b"))))
            .orderBy([OrderingTerm(.expression(column("name")), direction: .descending)])),
        Fixture("duckdb-values-source", Select([.wildcard(table: nil)])
            .from(ValuesQuery([[.bind(.integer(1)), .bind(.text("a"))], [null, .bind(.text("b"))]]), as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-condition-as-number", Select([item(.call(.sum, [.grouped(.binary(column("n"), .greaterThan, integer(1)))]))])
            .from(table("sort_numbers"))),
        Fixture("duckdb-like", Select([
            item(column("column1")), item(.like(column("column1"), pattern: .bind(.text("S%")))),
            item(.like(column("column1"), pattern: .bind(.text("%É_")))),
            item(.like(column("column1"), pattern: .literal(.text("a!%B%")), escape: .literal(.text("!")))),
            item(.like(column("column1"), pattern: .literal(.text("%s%")), negated: true)),
        ]).from(duckTexts, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-text-functions", Select([
            item(.call(.lower, [column("column1")])), item(.call(.upper, [column("column1")])),
            item(.call(.trim, [column("column1")])), item(.call(.leftTrim, [column("column1")])),
            item(.call(.rightTrim, [column("column1"), .bind(.text("eB "))])), item(.call(.unicode, [column("column1")])),
            item(.call(.octetLength, [column("column1")])), item(.call(.instr, [column("column1"), .bind(.text("b"))])),
            item(.call(.replace, [column("column1"), .bind(.text("a")), .bind(.text("-"))])),
            item(.call(.substring, [column("column1"), integer(-2)])), item(.call(.substring, [column("column1"), integer(2), integer(1)])),
        ]).from(duckTexts, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-concat", Select([
            item(.call(.concat, [column("n"), null, .bind(.text("x"))])),
            item(.call(.concatWS, [.bind(.text("-")), column("n"), null, .bind(.text("x"))])),
        ]).from(table("sort_numbers")).orderBy([OrderingTerm(.expression(column("n")))]), profile: .f2a),
        Fixture("duckdb-cast", Select([
            item(.binary(.cast(column("column1"), as: .real), .divide, integer(4))), item(.cast(column("column1"), as: .text)),
            item(.cast(.binary(column("column1"), .multiply, .literal(.real(0.75))), as: .integer)),
        ]).from(duckNumbers, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-integers", Select([
            item(.binary(column("column1"), .remainder, integer(3))), item(.binary(column("column1"), .remainder, integer(0))),
            item(.binary(integer(-7), .remainder, .bind(.integer(3)))),
            item(.binary(column("column1"), .shiftRight, integer(40))), item(.binary(integer(1), .shiftLeft, integer(40))),
            item(.binary(column("column1"), .is, null)), item(.binary(column("column1"), .isNot, integer(5))),
        ]).from(duckNumbers, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-rounding", Select([
            item(.call(.round, [column("column1")])),
            item(.call(.round, [.binary(column("column1"), .multiply, .literal(.real(1.115))), integer(2)])),
            item(.call(.sign, [column("column1")])),
            item(.call(.iif, [.binary(column("column1"), .lessThan, integer(0)), .bind(.text("low")),
                              .binary(column("column1"), .equal, integer(5)), .bind(.text("five")), .bind(.text("other"))])),
            item(.call(.iif, [.binary(column("column1"), .lessThan, integer(0)), integer(1)])),
        ]).from(duckNumbers, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-dates", Select([
            item(.call(.date, [column("column1")])), item(.call(.time, [column("column1")])),
            item(.call(.dateTime, [column("column1")])), item(.call(.unixEpoch, [column("column1")])),
            item(.call(.strftime, [.literal(.text("%Y-%m %j %W")), column("column1")])),
            item(.call(.date, [column("column1"), .literal(.text("start of month"))])),
            item(.call(.dateTime, [column("column1"), .literal(.text("start of year")), .literal(.text("-36 hours")),
                                   .literal(.text("+1 day"))])),
        ]).from(duckDates, as: Identifier("v")), profile: .f2b),
        Fixture("duckdb-date-groups", Select([
            item(.call(.strftime, [.literal(.text("%Y-%m")), column("column1")]), as: "month"), item(.countAll()),
        ]).from(duckDates, as: Identifier("v")).groupBy([.call(.strftime, [.literal(.text("%Y-%m")), column("column1")])])
            .orderBy([OrderingTerm(.ordinal(1))]), profile: .f2b),
        Fixture("duckdb-text-aggregates", Select([
            item(column("category")),
            item(AggregateCall.groupConcat(column("title")).ordered(by: [WindowOrdering(column("title"), direction: .descending)]).sqlExpression),
            item(AggregateCall.stringAggregate(column("size"), separator: .literal(.text("/")))
                .ordered(by: [WindowOrdering(column("size"))]).sqlExpression),
        ]).from(table("documents")).groupBy([column("category")])
            .orderBy([OrderingTerm(.expression(column("category")))]), profile: .f2c),
        Fixture("duckdb-math", Select([
            item(.call(MathFunction.sqrt, [column("column1")])), item(.call(MathFunction.ln, [column("column1")])), item(.call(MathFunction.log10, [column("column1")])),
            item(.call(MathFunction.acos, [column("column1")])), item(.call(MathFunction.pow, [column("column1"), .literal(.real(0.5))])),
            item(.call(MathFunction.floor, [.binary(column("column1"), .divide, .literal(.real(2)))])), item(.call(MathFunction.pi, [])),
        ]).from(duckNumbers, as: Identifier("v")), profile: .engineExtensions),
        Fixture("duckdb-percentiles", Select([
            item(column("category")), item(AggregateCall.median(column("size")).sqlExpression),
            item(AggregateCall.percentile(.percentile, column("size"), integer(25)).sqlExpression),
            item(AggregateCall.percentile(.continuous, column("size"), .literal(.real(0.75))).sqlExpression),
        ]).from(table("documents")).groupBy([column("category")])
            .orderBy([OrderingTerm(.expression(column("category")))]), profile: .engineExtensions),
        Fixture("duckdb-remainder", Select([item(.binary(column("x"), .remainder, integer(2)))])
            .from(table("expression_data")).orderBy([OrderingTerm(.expression(column("x")))])),
        Fixture("zero-limit", Select([item(n)]).from(table("sort_numbers"))
            .limit(.bind(.integer(0)))),
        Fixture("between", Select([
            item(.between(.bind(.integer(2)), lower: integer(1), upper: integer(3))),
            item(.between(null, lower: integer(1), upper: integer(3), negated: true)),
        ])),
    ]
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
let data = try encoder.encode(Document(fixtures: fixtures()))
print(String(decoding: data, as: UTF8.self))
