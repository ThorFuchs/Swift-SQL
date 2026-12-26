import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
    let size = Field<Int64>("size")
}

let d = Table("documents", schema: Documents()).aliased(as: "d")
let e = Table("documents", schema: Documents()).aliased(as: "e")

/// A statement that can be emitted, whatever its kind.
protocol Statement {
    func output() throws -> (sql: String, bindings: [SQLValue])
}

extension Select: Statement {
    func output() throws -> (sql: String, bindings: [SQLValue]) {
        let rendered = try emit(profile: .engineExtensions)
        return (rendered.sql, rendered.bindings)
    }
}

extension WithSelect: Statement {
    func output() throws -> (sql: String, bindings: [SQLValue]) {
        let rendered = try emit(profile: .engineExtensions)
        return (rendered.sql, rendered.bindings)
    }
}

extension Insert: Statement {
    func output() throws -> (sql: String, bindings: [SQLValue]) {
        let rendered = try emit(profile: .engineExtensions)
        return (rendered.sql, rendered.bindings)
    }
}

// MARK: Typical statements

func lookupByID() -> Select {
    Select { d.id; d.title }.from(d).where(d.id.eq(Bind(.integer(7))))
}

func filteredList() -> Select {
    Select {
        d.id
        d.title
        d.category
    }
    .from(d)
    .where(d.category.eq(Bind(.text("research"))).and(d.size.greaterThan(Bind(.integer(100)))))
    .orderBy {
        d.title.asc(nulls: .last)
        d.id.asc()
    }
    .limit(Bind(.integer(20)))
}

func report() -> WithSelect {
    let totals = Identifier("totals")
    func total(_ column: String) -> Expression { .column(QualifiedName([Identifier("t"), Identifier(column)])) }
    let inner = Select {
        d.category.as("category")
        AggregateCall.countAll().as("documents")
        Expression.call(.sum, [d.size.sqlExpression]).as("bytes")
    }
    .from(d)
    .where(d.category.isNotNull())
    .groupBy { d.category }
    let outer = Select {
        total("category")
        total("documents")
        Expression.window(.rank, over: WindowSpec(orderBy: [WindowOrdering(total("bytes"), direction: .descending)]))
            .as("place")
    }
    .from(TableReference(QualifiedName([totals]), alias: Identifier("t")))
    .where(total("documents").greaterThan(Bind(.integer(3))))
    .orderBy { total("bytes").desc() }
    return WithSelect([CommonTableExpression(totals, body: .select(inner))], body: outer)
}

func insertRows(_ count: Int) -> Insert {
    Insert(
        into: QualifiedName("documents"),
        columns: [Identifier("id"), Identifier("title"), Identifier("size")],
        values: ValuesQuery((0..<count).map { row in
            [.bind(.integer(Int64(row))), .bind(.text("title")), .bind(.integer(1))]
        })
    )
}

// MARK: Parts whose number is known only at run time

func membership(_ count: Int) -> Select {
    Select { d.id }.from(d).where(d.id.in((0..<count).map { .bind(.integer(Int64($0))) }))
}

func dynamicPack(_ count: Int) -> Select {
    Select { for index in 0..<count { Bind(.integer(Int64(index))).adding(d.size) } }.from(d)
}

func dynamicList(_ count: Int) throws -> Select {
    try listSelect { for index in 0..<count { Bind(.integer(Int64(index))).adding(d.size) } }.from(d)
}

func dynamicPartial(_ count: Int) throws -> Select {
    try partialSelect { for index in 0..<count { Bind(.integer(Int64(index))).adding(d.size) } }.from(d)
}

func directArray(_ count: Int) -> Select {
    Select((0..<count).map { index in
        .expression(Bind(.integer(Int64(index))).adding(d.size), alias: nil)
    }).from(d)
}

// MARK: One expression used many times

func condition() -> Expression {
    d.category.eq(Bind(.text("research"))).and(d.size.greaterThan(Bind(.integer(100))))
}

func sharedExpression(_ count: Int) -> Select {
    let shared = condition()
    return Select { for _ in 0..<count { shared } }.from(d)
}

func rebuiltExpression(_ count: Int) -> Select {
    Select { for _ in 0..<count { condition() } }.from(d)
}

// MARK: Depth

func nested(_ depth: Int) -> Select {
    var expression = d.size.sqlExpression
    for _ in 1..<depth { expression = expression.adding(Literal(.integer(1))) }
    return Select { expression }.from(d)
}
