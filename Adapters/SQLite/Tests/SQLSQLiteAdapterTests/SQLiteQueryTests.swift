#if SQLiteAdapter
import SQL
import SQLiteSwift
import SQLSQLiteAdapter
import Testing

@Test
func jsonAndJSONBRemainDistinctThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let json = Expression.call(JSONFunction.array, [.bind(.text("[1]")), .call(JSONFunction.json, [.bind(.text("[1]"))])])
        let jsonb = Expression.call(JSONFunction.jsonb, [.bind(.text("{\"a\":1}"))])
        let changed = Expression.call(JSONFunction.set, [.bind(.text("{}")), .bind(.text("$.a")), .bind(.text("[1]"))])
        let query = SQLiteQuery(try Select { json; jsonb; changed }.emit(profile: .f2d))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.text(Array("[\"[1]\",[1]]".utf8)), .blob([0x4c, 0x17, 0x61, 0x13, 0x31]), .text(Array("{\"a\":\"[1]\"}".utf8))]])
        let grouped = SQLiteQuery(try Select { AggregateCall.jsonGroupArray(.bind(.integer(1))); AggregateCall.jsonbGroupArray(.bind(.integer(1))) }.emit(profile: .f2d))
        let groupedRows = try await db.read { tx throws(SQLiteError) in try grouped.query(in: tx) }
        #expect(groupedRows.map(\.values) == [[.text(Array("[1]".utf8)), .blob([0x2b, 0x13, 0x31])]])
        let value = Expression.column(QualifiedName([Identifier("j"), Identifier("value")]))
        let key = Expression.column(QualifiedName([Identifier("j"), Identifier("key")]))
        let table = SQLiteQuery(try Select { value }.from(JSONTableFunction.binaryEach, arguments: [.bind(.text("{\"a\":1,\"b\":[2,3]}"))], as: Identifier("j"))
            .where(key.eq(Bind(.text("b")))).emit(profile: .f2d))
        let tableRows = try await db.read { tx throws(SQLiteError) in try table.query(in: tx) }
        #expect(tableRows.map(\.values) == [[.blob([0x4b, 0x13, 0x32, 0x13, 0x33])]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func explainReportsThePlanOfAQueryAndNeverRunsAChange() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { tx throws(SQLiteError) in
            _ = try tx.execute("CREATE TABLE plan_items (id INTEGER PRIMARY KEY, name TEXT)")
            _ = try tx.execute("CREATE INDEX plan_items_name ON plan_items(name)")
            _ = try tx.execute("INSERT INTO plan_items VALUES (1, 'a')")
        }
        let items = QualifiedName("plan_items"); let name = Expression.column(QualifiedName("name"))
        let select = Select { name }.from(TableReference(items)).where(name.eq(Bind(.text("a"))))
        let plan = SQLiteQuery(try Explain(.query(.select(select))).emit(profile: .f2b))
        let planRows = try await db.read { tx throws(SQLiteError) in try plan.query(in: tx) }
        guard case .text(let detail) = planRows.first?.values.last else { Issue.record("Expected a plan row"); await db.close(); return }
        #expect(String(decoding: detail, as: UTF8.self).contains("plan_items_name"))

        let delete = SQLiteQuery(try Explain(.delete(Delete(from: items)), .program).emit(profile: .f3a))
        let program = try await db.write { tx throws(SQLiteError) in try delete.query(in: tx) }
        #expect(!program.isEmpty)
        let count = SQLiteQuery(try Select { AggregateCall.countAll() }.from(TableReference(items)).emit(profile: .f2c))
        let rows = try await db.read { tx throws(SQLiteError) in try count.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func inlineWindowExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { tx throws(SQLiteError) in
            _ = try tx.execute("CREATE TABLE window_items (n INTEGER)")
            _ = try tx.execute("INSERT INTO window_items VALUES (1),(1),(2)")
        }
        let n = Expression.column(QualifiedName("n"))
        let window = WindowSpec(orderBy: [WindowOrdering(n)])
        let query = SQLiteQuery(try Select { n; Expression.window(.rank, over: window); Expression.window(.percentRank, over: window); Expression.ntile(.bind(.integer(2)), over: window) }
            .from(TableReference(QualifiedName("window_items"))).orderBy([OrderingTerm(.expression(n))]).emit(profile: .f2c))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1), .integer(1), .real(0), .integer(1)], [.integer(1), .integer(1), .real(0), .integer(1)], [.integer(2), .integer(3), .real(1), .integer(2)]])
        let previous = SQLiteQuery(try Select { n; Expression.window(.lagDefault(n, .bind(.integer(1)), .bind(.integer(0))), over: window) }
            .from(TableReference(QualifiedName("window_items"))).orderBy([OrderingTerm(.expression(n))]).emit(profile: .f2c))
        let previousRows = try await db.read { tx throws(SQLiteError) in try previous.query(in: tx) }
        #expect(previousRows.map(\.values) == [[.integer(1), .integer(0)], [.integer(1), .integer(1)], [.integer(2), .integer(1)]])
        let frame = WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .currentRow)
        let framed = SQLiteQuery(try Select { n; AggregateCall(.sum, n).over(WindowSpec(orderBy: [WindowOrdering(n)], frame: frame)) }
            .from(TableReference(QualifiedName("window_items"))).orderBy([OrderingTerm(.expression(n))]).emit(profile: .f2c))
        let framedRows = try await db.read { tx throws(SQLiteError) in try framed.query(in: tx) }
        #expect(framedRows.map(\.values) == [[.integer(1), .integer(1)], [.integer(1), .integer(2)], [.integer(2), .integer(3)]])
        let name = Identifier("ranked")
        let named = SQLiteQuery(try Select { n; Expression.window(.rank, over: name) }
            .from(TableReference(QualifiedName("window_items"))).windows([NamedWindow(name, window)])
            .orderBy([OrderingTerm(.expression(n))]).emit(profile: .f2c))
        let namedRows = try await db.read { tx throws(SQLiteError) in try named.query(in: tx) }
        #expect(namedRows.map(\.values) == [[.integer(1), .integer(1)], [.integer(1), .integer(1)], [.integer(2), .integer(3)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2cAggregateFilterExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { tx throws(SQLiteError) in
            _ = try tx.execute("CREATE TABLE filter_items (flag INTEGER)")
            _ = try tx.execute("INSERT INTO filter_items VALUES (1),(1),(0),(NULL)")
        }
        let flag = Expression.column(QualifiedName("flag"))
        let query = SQLiteQuery(try Select { AggregateCall.countAll().filter(flag.eq(Bind(.integer(1)))) }
            .from(TableReference(QualifiedName("filter_items"))).emit(profile: .f2c))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(2)]])
        let concatenated = SQLiteQuery(try Select { AggregateCall.groupConcat(flag, separator: .bind(.text("|"))).filter(flag.eq(Bind(.integer(1)))) }
            .from(TableReference(QualifiedName("filter_items"))).emit(profile: .f2c))
        let textRows = try await db.read { tx throws(SQLiteError) in try concatenated.query(in: tx) }
        #expect(textRows.map(\.values) == [[.text([49, 124, 49])]])
        let ordered = SQLiteQuery(try Select { AggregateCall.groupConcat(flag, separator: .bind(.text("|"))).ordered(by: [WindowOrdering(flag, direction: .descending)]) }
            .from(TableReference(QualifiedName("filter_items"))).emit(profile: .f2c))
        let orderedRows = try await db.read { tx throws(SQLiteError) in try ordered.query(in: tx) }
        #expect(orderedRows.map(\.values) == [[.text([49, 124, 49, 124, 48])]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bRecursiveCTEExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let n = Expression.column(QualifiedName("n"))
        let seed = Select { Bind(.integer(1)) }
        let step = Select { n.adding(Literal(.integer(1))) }.from(TableReference(QualifiedName("cnt")))
            .where(n.lessThan(Bind(.integer(3))))
        let cte = CommonTableExpression(Identifier("cnt"), columns: [Identifier("n")],
            body: .compound(CompoundSelect(seed).appending(.unionAll, step)))
        let main = Select { n }.from(TableReference(QualifiedName("cnt"))).orderBy([OrderingTerm(.expression(n))])
        let query = SQLiteQuery(try WithSelect([cte], recursive: true, body: main).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1)], [.integer(2)], [.integer(3)]])
        let nestedCTE = CommonTableExpression(Identifier("x"), columns: [Identifier("n")],
            body: .values(ValuesQuery([[.bind(.integer(7))]])))
        let nestedWith = WithSelect([nestedCTE], body: Select { n }.from(TableReference(QualifiedName("x"))))
        let nestedQuery = SQLiteQuery(try Select { Expression.scalarSubquery(.withSelect(nestedWith)) }.emit(profile: .f2b))
        let nestedRows = try await db.read { tx throws(SQLiteError) in try nestedQuery.query(in: tx) }
        #expect(nestedRows.map(\.values) == [[.integer(7)]])
        let mainValues = SQLiteQuery(try WithSelect([nestedCTE], body: .values(ValuesQuery([[.bind(.integer(8))]]))).emit(profile: .f2b))
        let mainValuesRows = try await db.read { tx throws(SQLiteError) in try mainValues.query(in: tx) }
        #expect(mainValuesRows.map(\.values) == [[.integer(8)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bValuesExecuteThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let query = SQLiteQuery(try ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))],
                                                [.bind(.integer(2)), .bind(.text("y"))]]).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1), .text([120])], [.integer(2), .text([121])]])
        let column = Expression.column(QualifiedName([Identifier("v"), Identifier("column1")]))
        let source = ValuesQuery([[.bind(.integer(3))], [.bind(.integer(4))]])
        let derived = SQLiteQuery(try Select { column }.from(source, as: Identifier("v"))
            .orderBy([OrderingTerm(.expression(column))]).emit(profile: .f2b))
        let derivedRows = try await db.read { tx throws(SQLiteError) in try derived.query(in: tx) }
        #expect(derivedRows.map(\.values) == [[.integer(3)], [.integer(4)]])
        let joined = SQLiteQuery(try Select { column }.from(Select { Literal(.integer(1)) }, as: Identifier("base"))
            .join(.cross, source, as: Identifier("v"), constraint: .none)
            .orderBy([OrderingTerm(.expression(column))]).emit(profile: .f2b))
        let joinedRows = try await db.read { tx throws(SQLiteError) in try joined.query(in: tx) }
        #expect(joinedRows.map(\.values) == [[.integer(3)], [.integer(4)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bCompoundSelectExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let compound = CompoundSelect(Select { Bind(.integer(1)) }).appending(.unionAll, Select { Bind(.integer(1)) })
        let query = SQLiteQuery(try compound.emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1)], [.integer(1)]])
        let limited = CompoundSelect(Select { Bind(.integer(1)) }).appending(.unionAll, Select { Bind(.integer(2)) })
            .orderBy([OrderingTerm(.ordinal(1), direction: .descending)]).limit(.bind(.integer(1)))
        let limitedQuery = SQLiteQuery(try limited.emit(profile: .f2b))
        let limitedRows = try await db.read { tx throws(SQLiteError) in try limitedQuery.query(in: tx) }
        #expect(limitedRows.map(\.values) == [[.integer(2)]])
        let valuesFirst = CompoundSelect(ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]]))
            .appending(.unionAll, Select { Bind(.integer(3)) })
            .orderBy([OrderingTerm(.ordinal(1), direction: .descending)]).limit(.bind(.integer(2)))
        let valuesQuery = SQLiteQuery(try valuesFirst.emit(profile: .f2b))
        let valuesRows = try await db.read { tx throws(SQLiteError) in try valuesQuery.query(in: tx) }
        #expect(valuesRows.map(\.values) == [[.integer(3)], [.integer(2)]])
        let commonQuery: Query = .compound(CompoundSelect(Select { Bind(.integer(1)) })
            .appending(.union, Select { Bind(.integer(2)) }))
        let nested = SQLiteQuery(try Select { Bind(.integer(2)).inSubquery(commonQuery) }.emit(profile: .f2b))
        let nestedRows = try await db.read { tx throws(SQLiteError) in try nested.query(in: tx) }
        #expect(nestedRows.map(\.values) == [[.integer(1)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2aDescribedFunctionDoesNotInstallNativeProvider() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let function = RegisteredScalarFunction(Identifier("missing_provider_fn"), minimumArguments: 0, maximumArguments: 0)
        let query = SQLiteQuery(try Select { Expression.call(function, []) }.emit(profile: .f2a))
        do {
            _ = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
            Issue.record("A described function must not imply a native provider")
        } catch { #expect(error.code == .sqlite) }
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bDerivedSourceExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let value = Expression.column(QualifiedName([Identifier("q"), Identifier("n")]))
        let inner = Select { Bind(.integer(7)).as("n") }
        let query = SQLiteQuery(try Select { Bind(.integer(3)); value }.from(inner, as: Identifier("q"))
            .where(value.greaterThan(Bind(.integer(5)))).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(3), .integer(7)]])
        let joined = SQLiteQuery(try Select { value }.from(Select { Literal(.integer(1)) }, as: Identifier("base"))
            .join(.cross, inner, as: Identifier("q"), constraint: .none).emit(profile: .f2b))
        let joinedRows = try await db.read { tx throws(SQLiteError) in try joined.query(in: tx) }
        #expect(joinedRows.map(\.values) == [[.integer(7)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bCorrelatedExistsExecutesThroughAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { transaction throws(SQLiteError) in
            _ = try transaction.execute("CREATE TABLE outer_items (n INTEGER)")
            _ = try transaction.execute("CREATE TABLE inner_items (n INTEGER)")
            _ = try transaction.execute("INSERT INTO outer_items VALUES (1),(2)")
            _ = try transaction.execute("INSERT INTO inner_items VALUES (2)")
        }
        let outer = Expression.column(QualifiedName([Identifier("o"), Identifier("n")]))
        let inner = Expression.column(QualifiedName([Identifier("i"), Identifier("n")]))
        let subquery = Select { Literal(.integer(1)) }
            .from(TableReference(QualifiedName("inner_items"), alias: Identifier("i")))
            .where(inner.eq(outer).and(inner.eq(Bind(.integer(2)))))
        let membership = Select { inner }.from(TableReference(QualifiedName("inner_items"), alias: Identifier("i")))
        let rowMembership = Select { inner; inner }.from(TableReference(QualifiedName("inner_items"), alias: Identifier("i")))
        let row = RowValue([outer, outer])
        let query = SQLiteQuery(try Select { outer; Expression.exists(subquery); outer.inSubquery(membership); row.inSubquery(rowMembership) }
            .from(TableReference(QualifiedName("outer_items"), alias: Identifier("o")))
            .orderBy([OrderingTerm(.expression(outer))]).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1), .integer(0), .integer(0), .integer(0)], [.integer(2), .integer(1), .integer(1), .integer(1)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bFullJoinUsesNativeNullExtension() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { transaction throws(SQLiteError) in
            _ = try transaction.execute("CREATE TABLE join_a (n INTEGER)")
            _ = try transaction.execute("CREATE TABLE join_b (n INTEGER)")
            _ = try transaction.execute("INSERT INTO join_a VALUES (1),(2)")
            _ = try transaction.execute("INSERT INTO join_b VALUES (2),(3)")
        }
        let n = Expression.column(QualifiedName("n"))
        let query = SQLiteQuery(try Select { n }.from(TableReference(QualifiedName("join_a")))
            .join(Join(.full, TableReference(QualifiedName("join_b")), constraint: .using([Identifier("n")])))
            .orderBy([OrderingTerm(.expression(n))]).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(1)], [.integer(2)], [.integer(3)]])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2bExplicitIndexRunsThroughPinnedAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { transaction throws(SQLiteError) in
            _ = try transaction.execute("CREATE TABLE indexed_items (value INTEGER)")
            _ = try transaction.execute("CREATE INDEX items_value ON indexed_items(value)")
            _ = try transaction.execute("INSERT INTO indexed_items VALUES (1),(2)")
        }
        let value = Expression.column(QualifiedName("value"))
        let source = TableReference(QualifiedName("indexed_items"), index: .indexedBy(Identifier("items_value")))
        let query = SQLiteQuery(try Select { value }.from(source).where(value.eq(Bind(.integer(2)))).emit(profile: .f2b))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.integer(2)]])
        let missing = TableReference(QualifiedName("indexed_items"), index: .indexedBy(Identifier("missing")))
        let invalid = SQLiteQuery(try Select { value }.from(missing).emit(profile: .f2b))
        do {
            _ = try await db.read { tx throws(SQLiteError) in try invalid.query(in: tx) }
            Issue.record("A missing required index must preserve the native error")
        } catch { #expect(error.code == .sqlite) }
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2aMatchUsesNativeFTS5AndPreservesNativeErrors() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { transaction throws(SQLiteError) in
            _ = try transaction.execute("CREATE VIRTUAL TABLE docs_fts USING fts5(body)")
            _ = try transaction.execute("INSERT INTO docs_fts(body) VALUES ('red apple'), ('blue pear')")
        }
        let table = Expression.column(QualifiedName("docs_fts"))
        let body = Expression.column(QualifiedName("body"))
        let base = Select { body }.from(TableReference(QualifiedName("docs_fts")))
        let query = SQLiteQuery(try base.where(table.matches(Bind(.text("apple")))).emit(profile: .f2a))
        let rows = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
        #expect(rows.map(\.values) == [[.text(Array("red apple".utf8))]])
        let highlighted = SQLiteQuery(try Select { Expression.fts5(.highlight, table: Identifier("docs_fts"), arguments: [.literal(.integer(0)), .bind(.text("[")), .bind(.text("]"))]) }
            .from(TableReference(QualifiedName("docs_fts"))).where(table.matches(Bind(.text("apple")))).emit(profile: .f2d))
        let highlightedRows = try await db.read { tx throws(SQLiteError) in try highlighted.query(in: tx) }
        #expect(highlightedRows.map(\.values) == [[.text(Array("red [apple]".utf8))]])
        let ftsBody = Expression.column(QualifiedName([Identifier("f"), Identifier("body")]))
        let tableQuery = SQLiteQuery(try Select { ftsBody }.fromFTS5(QualifiedName("docs_fts"), query: .bind(.text("apple")), as: Identifier("f")).emit(profile: .f2d))
        let tableRows = try await db.read { tx throws(SQLiteError) in try tableQuery.query(in: tx) }
        #expect(tableRows.map(\.values) == [[.text(Array("red apple".utf8))]])
        let invalid = SQLiteQuery(try base.where(table.notMatches(Bind(.text("apple")))).emit(profile: .f2a))
        do {
            _ = try await db.read { tx throws(SQLiteError) in try invalid.query(in: tx) }
            Issue.record("FTS5 NOT MATCH must retain its native contextual error")
        } catch { #expect(error.code == .sqlite) }
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func f2aExpressionsExecuteThroughThePinnedAdapter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let query = SQLiteQuery(try Select {
            Bind(.integer(6)).bitwiseAnd(Bind(.integer(3)))
            Bind(.null).isDistinctFrom(Bind(.integer(1)))
            Bind(.text("a_b")).like(Bind(.text("a!_b")), escape: Bind(.text("!")))
            Bind(.text("abc")).glob(Bind(.text("a*")))
            Expression.keyword(.trueLiteral)
            Expression.caseExpression(arms: [CaseArm(Bind(.integer(1)), then: Bind(.integer(7)))])
            Bind(.text("12.9")).cast(as: .integer)
            Bind(.text("{\"a\":1}")).jsonValue(at: Bind(.text("a")))
            Expression.call(.octetLength, [.bind(.text("\u{E9}"))])
            Expression.call(.unhex, [.bind(.text("4142"))])
            Expression.call(.concat, [.bind(.text("a")), .literal(.null), .bind(.text("b"))])
            Expression.call(.sign, [.bind(.integer(-5))])
            Expression.call(.length, [.call(.zeroBlob, [.bind(.integer(2))])])
            Expression.call(.unixEpoch, [.bind(.text("1970-01-01"))])
            Expression.call(.likelihood, [.bind(.integer(7)), .literal(.real(0.25))])
            RowValue([.bind(.integer(1)), .bind(.integer(2))]).compared(.lessThan,
                to: RowValue([.bind(.integer(1)), .bind(.integer(3))]))
            RowValue([.bind(.integer(1)), .bind(.integer(2))]).inRows([
                RowValue([.bind(.integer(1)), .bind(.integer(2))]),
            ])
            RowValue([.bind(.integer(1)), .bind(.integer(2))]).between(
                RowValue([.bind(.integer(1)), .bind(.integer(1))]),
                and: RowValue([.bind(.integer(1)), .bind(.integer(3))]))
        }.emit(profile: .f2a))
        let rows = try await db.read { transaction throws(SQLiteError) in
            try query.query(in: transaction)
        }
        let expected: [SQLiteRawValue] = [
            .integer(2), .integer(1), .integer(1), .integer(1), .integer(1),
            .integer(7), .integer(12), .integer(1), .integer(2), .blob([65, 66]),
            .text([97, 98]), .integer(-1), .integer(2), .integer(0), .integer(7), .integer(1), .integer(1), .integer(1),
        ]
        #expect(rows.map(\.values) == [expected])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func exactRawValueRoundTrip() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        let settings = try await db.effectiveSettings()
        print("Native SQLite: \(settings.sqliteVersion); source ID: \(settings.sqliteSourceID)")
        #if os(Linux)
        // The profile's baseline. A newer Swift-SQLite may bring a newer engine;
        // Tools/qualify_platforms.py checks the exact one for the pinned release.
        let version = settings.sqliteVersion.split(separator: ".").compactMap { Int($0) }
        #expect(!version.lexicographicallyPrecedes([3, 54, 1]), "\(settings.sqliteVersion)")
        #endif
        let prepared = SQLiteQuery(try Select {
            Bind(.text("\u{E9}")); Bind(.text("e\u{301}")); Bind(.text("a\u{0}b"))
            Bind(.text("")); Bind(.blob([])); Bind(.blob([0, 255]))
            Bind(.integer(Int64.min)); Bind(.integer(Int64.max)); Bind(.real(1.25)); Bind(.null)
        }.emit())
        let rows = try await db.read { transaction throws(SQLiteError) in
            try prepared.query(in: transaction)
        }
        try #require(rows.count == 1)
        #expect(rows[0].values == [.text([0xC3, 0xA9]), .text([0x65, 0xCC, 0x81]), .text([97, 0, 98]), .text([]), .blob([]), .blob([0, 255]), .integer(.min), .integer(.max), .real(1.25), .null])
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func consumerRetainsBudgetsAndRawSQLAlternatives() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { transaction throws(SQLiteError) in
            _ = try transaction.execute("CREATE TABLE items (id INTEGER, body TEXT)")
            _ = try transaction.execute("INSERT INTO items VALUES (1,'one'),(2,'two')")
        }
        let query = SQLiteQuery(try Select { AllColumns() }.from(TableReference(QualifiedName("items"))).orderBy([OrderingTerm(.ordinal(1))]).emit())
        let rows = try await db.read { tx throws(SQLiteError) in
            try query.query(in: tx)
        }
        #expect(rows.map(\.values) == [[.integer(1), .text([111,110,101])], [.integer(2), .text([116,119,111])]])
        do {
            _ = try await db.read { tx throws(SQLiteError) in
                try query.query(in: tx, limits: SQLiteQueryLimits(maxRows: 1))
            }
            Issue.record("Expected the native result row limit")
        } catch { #expect(error == SQLiteError.rowLimitExceeded(limit: 1)) }
        do {
            _ = try await db.read { tx throws(SQLiteError) in
                try query.query(in: tx, limits: SQLiteQueryLimits(maxBytes: 1))
            }
            Issue.record("Expected the native result byte limit")
        } catch { #expect(error == SQLiteError.resultTooLarge(limit: 1)) }
        await db.close()
    } catch { await db.close(); throw error }
}

@Test
func nativeSchemaFailureIsNotHiddenByTheEmitter() async throws {
    let db = try await SQLiteDatabase.open(.inMemory(), migrations: [])
    do {
        try await db.write { tx throws(SQLiteError) in _ = try tx.execute("CREATE TABLE items (id INTEGER)") }
        var missing = [QualifiedName(["items", "missing_column"].map { Identifier($0) })]
        #if os(Linux)
        // Apple's system SQLite reads an unknown unqualified "name" as a string, unless the
        // connection sets Swift-SQLite 1.8's rejectsDoubleQuotedStrings.
        missing.append(QualifiedName("missing_column"))
        #endif
        for name in missing {
            let query = SQLiteQuery(try Select { Expression.column(name) }.from(TableReference(QualifiedName("items"))).emit())
            do {
                _ = try await db.read { tx throws(SQLiteError) in try query.query(in: tx) }
                Issue.record("Native preparation must reject the missing column \(name)")
            } catch { #expect(error.code == .sqlite) }
        }
        await db.close()
    } catch { await db.close(); throw error }
}
#endif
