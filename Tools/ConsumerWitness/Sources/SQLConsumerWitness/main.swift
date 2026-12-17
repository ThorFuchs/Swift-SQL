import SQL

let windowWitness = try Select { Expression.window(.rank, over: WindowSpec(orderBy: [WindowOrdering(.bind(.integer(4)))])) }.emit(profile: .f2c)
precondition(windowWitness.sql == "SELECT (rank() OVER (ORDER BY ?1))")
precondition(windowWitness.bindings == [.integer(4)])
let distributionWitness = try Select { Expression.window(.cumulativeDistribution, over: WindowSpec()) }.emit(profile: .f2c)
precondition(distributionWitness.sql == "SELECT (cume_dist() OVER ())")
let tileWitness = try Select { Expression.ntile(.bind(.integer(2)), over: WindowSpec()) }.emit(profile: .f2c)
precondition(tileWitness.sql == "SELECT (ntile(?1) OVER ())" && tileWitness.bindings == [.integer(2)])
let lagWitness = try Select { Expression.window(.lagDefault(.bind(.integer(1)), .bind(.integer(2)), .bind(.integer(3))), over: WindowSpec()) }.emit(profile: .f2c)
precondition(lagWitness.sql == "SELECT (lag(?1, ?2, ?3) OVER ())" && lagWitness.bindings == [.integer(1), .integer(2), .integer(3)])
let frameWitness = WindowFrame(.rows, start: .preceding(.bind(.integer(1))), end: .currentRow)
let framedWitness = try Select { AggregateCall.countAll().over(WindowSpec(frame: frameWitness)) }.emit(profile: .f2c)
precondition(framedWitness.sql == "SELECT (count(*) OVER (ROWS BETWEEN ?1 PRECEDING AND CURRENT ROW))" && framedWitness.bindings == [.integer(1)])
let namedWitness = Identifier("w")
let namedResult = try Select { Expression.window(.rank, over: namedWitness) }.windows([NamedWindow(namedWitness, WindowSpec())]).emit(profile: .f2c)
precondition(namedResult.sql == "SELECT (rank() OVER \"w\") WINDOW \"w\" AS ()")
let stringAggregateWitness = try Select { AggregateCall.stringAggregate(.bind(.text("x")), separator: .bind(.text("|"))) }.emit(profile: .f2c)
precondition(stringAggregateWitness.sql == "SELECT string_agg(?1, ?2)" && stringAggregateWitness.bindings == [.text("x"), .text("|")])
let aggregateOrderingWitness = try Select { AggregateCall.groupConcat(.bind(.text("x"))).ordered(by: [WindowOrdering(.bind(.integer(1)), direction: .descending)]) }.emit(profile: .f2c)
precondition(aggregateOrderingWitness.sql == "SELECT group_concat(?1 ORDER BY ?2 DESC)" && aggregateOrderingWitness.bindings == [.text("x"), .integer(1)])
let jsonWitness = try Select { Expression.call(JSONFunction.extract, [.bind(.text("{\"a\":1}")), .bind(.text("$.a"))]) }.emit(profile: .f2d)
precondition(jsonWitness.sql == "SELECT json_extract(?1, ?2)" && jsonWitness.bindings == [.text("{\"a\":1}"), .text("$.a")])
let jsonSetWitness = try Select { Expression.call(JSONFunction.set, [.bind(.text("{}")), .bind(.text("$.a")), .bind(.integer(1))]) }.emit(profile: .f2d)
precondition(jsonSetWitness.sql == "SELECT json_set(?1, ?2, ?3)" && jsonSetWitness.bindings == [.text("{}"), .text("$.a"), .integer(1)])
let jsonAggregateWitness = try Select { AggregateCall.jsonGroupArray(.bind(.integer(1))).ordered(by: [WindowOrdering(.bind(.integer(2)))]) }.emit(profile: .f2d)
precondition(jsonAggregateWitness.sql == "SELECT json_group_array(?1 ORDER BY ?2)" && jsonAggregateWitness.bindings == [.integer(1), .integer(2)])
let jsonTableWitness = try Select { AllColumns() }.from(JSONTableFunction.each, arguments: [.bind(.text("[1]"))], as: Identifier("j")).emit(profile: .f2d)
precondition(jsonTableWitness.sql == "SELECT * FROM json_each(?1) AS \"j\"" && jsonTableWitness.bindings == [.text("[1]")])
let ftsWitness = try Select { Expression.fts5(.bm25, table: Identifier("docs_fts"), arguments: [.bind(.real(2))]) }.emit(profile: .f2d)
precondition(ftsWitness.sql == "SELECT bm25(\"docs_fts\", ?1)" && ftsWitness.bindings == [.real(2)])
let ftsTableWitness = try Select { AllColumns() }.fromFTS5(QualifiedName("docs_fts"), query: .bind(.text("red")), as: Identifier("f")).emit(profile: .f2d)
precondition(ftsTableWitness.sql == "SELECT * FROM \"docs_fts\"(?1) AS \"f\"" && ftsTableWitness.bindings == [.text("red")])
let insertWitness: RenderedMutation = try Insert(into: QualifiedName("items"), columns: [Identifier("id")], values: ValuesQuery([[.bind(.integer(1))]])).emit(profile: .f3a)
precondition(insertWitness.sql == "INSERT INTO \"items\" (\"id\") VALUES (?1)" && insertWitness.bindings == [.integer(1)])
let insertQueryWitness = try Insert(into: QualifiedName("items"), columns: [Identifier("id")], query: .select(Select { Bind(.integer(2)) })).emit(profile: .f3a)
precondition(insertQueryWitness.sql == "INSERT INTO \"items\" (\"id\") SELECT ?1" && insertQueryWitness.bindings == [.integer(2)])
let updateWitness = try Update(QualifiedName("items"), assignments: [Assignment(Identifier("name"), value: .bind(.text("x")))]).emit(profile: .f3a)
let deleteWitness = try Delete(from: QualifiedName("items")).where(Expression.column(QualifiedName("id")).eq(Bind(.integer(1)))).emit(profile: .f3a)
precondition(updateWitness.sql == "UPDATE \"items\" SET \"name\" = ?1" && updateWitness.bindings == [.text("x")])
let updateFromWitness = try Update(QualifiedName("items"), assignments: [Assignment(Identifier("name"), value: .bind(.text("x")))]).from(TableReference(QualifiedName("other"))).emit(profile: .f3a)
precondition(updateFromWitness.sql == "UPDATE \"items\" SET \"name\" = ?1 FROM \"other\"" && updateFromWitness.bindings == [.text("x")])
let tupleWitness = TupleAssignment([Identifier("id"), Identifier("name")], row: RowValue([.bind(.integer(2)), .bind(.text("x"))]))
let tupleUpdateWitness = try Update(QualifiedName("items"), contributions: [.tuple(tupleWitness)]).emit(profile: .f3a)
precondition(tupleUpdateWitness.sql == "UPDATE \"items\" SET (\"id\", \"name\") = (?1, ?2)" && tupleUpdateWitness.bindings == [.integer(2), .text("x")])
let excludedName = Expression.column(QualifiedName([Identifier("excluded"), Identifier("name")]))
let excludedID = Expression.column(QualifiedName([Identifier("excluded"), Identifier("id")]))
let upsertTuple = TupleAssignment([Identifier("id"), Identifier("name")], row: RowValue([excludedID, excludedName]))
let referenceWitness = SchemaReference(Identifier("parent"), column: Identifier("id"), onDelete: .cascade)
let referenceTableWitness = try SchemaTable(QualifiedName("child"), columns: [SchemaColumn(Identifier("parent_id"), type: .integer, reference: referenceWitness)]).emit(profile: .f3b)
precondition(referenceTableWitness.sql == "CREATE TABLE \"child\" (\"parent_id\" INTEGER REFERENCES \"parent\" (\"id\") ON DELETE CASCADE)" && referenceTableWitness.bindings.isEmpty)
let defaultWitness = SchemaColumn(Identifier("label"), type: .text, defaultValue: .literal(.text("x")), collation: Identifier("NOCASE"))
let renderedDefaultWitness = try SchemaTable(QualifiedName("people"), columns: [defaultWitness]).emit(profile: .f3b)
precondition(renderedDefaultWitness.sql == "CREATE TABLE \"people\" (\"label\" TEXT DEFAULT 'x' COLLATE \"NOCASE\")" && renderedDefaultWitness.bindings.isEmpty)
let tableWitness = SchemaTable(QualifiedName("people"), columns: [SchemaColumn(Identifier("id"), type: .integer, constraints: [.primaryKey])])
let renderedTableWitness = try tableWitness.emit(profile: .f3b)
precondition(renderedTableWitness.sql == "CREATE TABLE \"people\" (\"id\" INTEGER PRIMARY KEY)" && renderedTableWitness.bindings.isEmpty)
let ctasWitness = SchemaTableAs(QualifiedName("results"), query: .select(Select([.expression(.bind(.integer(42)), alias: Identifier("n"))])))
let renderedCTASWitness = try ctasWitness.emit(profile: .f3b)
precondition(renderedCTASWitness.sql == "CREATE TABLE \"results\" AS SELECT ?1 AS \"n\"" && renderedCTASWitness.bindings == [.integer(42)])
let viewWitness = SchemaView(QualifiedName("answer"), columns: [Identifier("n")], query: .select(Select([.expression(.literal(.integer(7)), alias: nil)])))
let renderedViewWitness = try viewWitness.emit(profile: .f3b)
precondition(renderedViewWitness.sql == "CREATE VIEW \"answer\" (\"n\") AS SELECT 7" && renderedViewWitness.bindings.isEmpty)
let schemaWitness = try SchemaDrop(.view, name: QualifiedName("old_view"), ifExists: true).emit(profile: .f3b)
precondition(schemaWitness.sql == "DROP VIEW IF EXISTS \"old_view\"" && schemaWitness.bindings.isEmpty)
let upsertTupleWitness = try Insert(into: QualifiedName("items"), columns: [Identifier("id"), Identifier("name")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))]])).onConflictDoUpdate(contributions: [.tuple(upsertTuple)]).emit(profile: .f3a)
precondition(upsertTupleWitness.sql == "INSERT INTO \"items\" (\"id\", \"name\") VALUES (?1, ?2) ON CONFLICT DO UPDATE SET (\"id\", \"name\") = (\"excluded\".\"id\", \"excluded\".\"name\")" && upsertTupleWitness.bindings == [.integer(1), .text("x")])
let upsertUpdateWitness = try Insert(into: QualifiedName("items"), columns: [Identifier("id"), Identifier("name")], values: ValuesQuery([[.bind(.integer(1)), .bind(.text("x"))]])).onConflictDoUpdate(target: [Identifier("id")], assignments: [Assignment(Identifier("name"), value: excludedName)]).emit(profile: .f3a)
precondition(upsertUpdateWitness.sql == "INSERT INTO \"items\" (\"id\", \"name\") VALUES (?1, ?2) ON CONFLICT (\"id\") DO UPDATE SET \"name\" = \"excluded\".\"name\"" && upsertUpdateWitness.bindings == [.integer(1), .text("x")])
let upsertWitness = try Insert(into: QualifiedName("items"), columns: [Identifier("id")], values: ValuesQuery([[.bind(.integer(1))]])).onConflictDoNothing().emit(profile: .f3a)
precondition(upsertWitness.sql == "INSERT INTO \"items\" (\"id\") VALUES (?1) ON CONFLICT DO NOTHING" && upsertWitness.bindings == [.integer(1)])
let queryTupleWitness = QueryTupleAssignment([Identifier("id"), Identifier("name")], query: .select(Select([.expression(.bind(.integer(2)), alias: nil), .expression(.bind(.text("x")), alias: nil)])))
let queryTupleUpdateWitness = try Update(QualifiedName("items"), contributions: [.queryTuple(queryTupleWitness)]).emit(profile: .f3a)
precondition(queryTupleUpdateWitness.sql == "UPDATE \"items\" SET (\"id\", \"name\") = (SELECT ?1, ?2)" && queryTupleUpdateWitness.bindings == [.integer(2), .text("x")])
precondition(deleteWitness.sql == "DELETE FROM \"items\" WHERE (\"id\" = ?1)" && deleteWitness.bindings == [.integer(1)])

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

// A real external SwiftPM consumer. No Foundation, native SQLite or C imports.
let d = Table("documents", schema: Documents()).aliased(as: "d")
let categories = ["research", "personal"]
let statement = Select {
    d.id
    d.title
    if categories.count > 1 { d.category.as("kind") }
    for value in categories { Bind(.text(value)) }
}
.from(d)
.where(d.category.eq(Bind(.text("research"))))
.orderBy { d.title.asc(nulls: .last); d.id.asc() }
.limit(Bind(.integer(20)))
let output = try statement.emit()
precondition(output.sql == "SELECT \"d\".\"id\", \"d\".\"title\", \"d\".\"category\" AS \"kind\", ?1, ?2 FROM \"documents\" AS \"d\" WHERE (\"d\".\"category\" = ?3) ORDER BY \"d\".\"title\" ASC NULLS LAST, \"d\".\"id\" ASC LIMIT ?4")
precondition(output.bindings == [.text("research"), .text("personal"), .text("research"), .integer(20)])
let values = try Select {
    Bind(.text("\u{E9}"))
    Bind(.text("e\u{301}"))
    Bind(.text("a\u{0}b"))
    Bind(.blob([0, 255]))
    Literal(.null).notIn([])
}.emit()
precondition(values.sql == "SELECT ?1, ?2, ?3, ?4, (NULL NOT IN ())")
precondition(values.bindings == [.text("\u{E9}"), .text("e\u{301}"), .text("a\u{0}b"), .blob([0, 255])])
precondition(values.bindings[0] != values.bindings[1])
let bitwise = try Select { Bind(.integer(6)).bitwiseAnd(Bind(.integer(3))) }.emit(profile: .f2a)
precondition(bitwise.sql == "SELECT (?1 & ?2)")
precondition(bitwise.bindings == [.integer(6), .integer(3)])
do {
    _ = try Select { Literal(.integer(1)).shiftedLeft(by: Literal(.integer(2))) }.emit()
    fatalError("Expected F1 profile rejection")
} catch SQLError.unsupportedFeature(.binaryBitwise) {}
let distinct = try Select { Bind(.null).isNotDistinctFrom(Bind(.null)) }.emit(profile: .f2a)
precondition(distinct.sql == "SELECT (?1 IS NOT DISTINCT FROM ?2)")
precondition(distinct.bindings == [.null, .null])
do {
    _ = try Select { Bind(.null).isDistinctFrom(Bind(.null)) }.emit()
    fatalError("Expected F1 distinct-comparison rejection")
} catch SQLError.unsupportedFeature(.distinctComparison) {}
let pattern = try Select { Bind(.text("a_b")).like(Bind(.text("a!_b")), escape: Bind(.text("!"))) }.emit(profile: .f2a)
precondition(pattern.sql == "SELECT (?1 LIKE ?2 ESCAPE ?3)")
precondition(pattern.bindings == [.text("a_b"), .text("a!_b"), .text("!")])
do {
    _ = try Select { Bind(.text("a")).notLike(Bind(.text("b"))) }.emit()
    fatalError("Expected F1 LIKE rejection")
} catch SQLError.unsupportedFeature(.likeExpression) {}
let glob = try Select { Bind(.text("abc")).glob(Bind(.text("a*"))) }.emit(profile: .f2a)
precondition(glob.sql == "SELECT (?1 GLOB ?2)")
precondition(glob.bindings == [.text("abc"), .text("a*")])
do {
    _ = try Select { Bind(.text("a")).notGlob(Bind(.text("b"))) }.emit()
    fatalError("Expected F1 GLOB rejection")
} catch SQLError.unsupportedFeature(.globExpression) {}
let keywords = try Select { Expression.keyword(.trueLiteral); Expression.keyword(.currentDate) }.emit(profile: .f2a)
precondition(keywords.sql == "SELECT TRUE, CURRENT_DATE")
precondition(keywords.bindings.isEmpty)
do {
    _ = try Select { Expression.keyword(.falseLiteral) }.emit()
    fatalError("Expected F1 keyword rejection")
} catch SQLError.unsupportedFeature(.keywordExpressions) {}
let branch = Expression.caseExpression(arms: [CaseArm(Bind(.integer(1)), then: Bind(.text("yes")))])
let caseResult = try Select { branch }.emit(profile: .f2a)
precondition(caseResult.sql == "SELECT (CASE WHEN ?1 THEN ?2 END)")
precondition(caseResult.bindings == [.integer(1), .text("yes")])
do {
    _ = try Select { branch }.emit()
    fatalError("Expected F1 CASE rejection")
} catch SQLError.unsupportedFeature(.caseExpression) {}
let cast = try Select { Bind(.text("12.9")).cast(as: .integer) }.emit(profile: .f2a)
precondition(cast.sql == "SELECT CAST(?1 AS INTEGER)")
precondition(cast.bindings == [.text("12.9")])
do {
    _ = try Select { Bind(.text("1")).cast(as: .integer) }.emit()
    fatalError("Expected F1 CAST rejection")
} catch SQLError.unsupportedFeature(.castExpression) {}
let json = try Select { Bind(.text("{\"a\":1}")).jsonValue(at: Bind(.text("a"))) }.emit(profile: .f2a)
precondition(json.sql == "SELECT (?1 ->> ?2)")
precondition(json.bindings == [.text("{\"a\":1}"), .text("a")])
do {
    _ = try Select { Bind(.text("{}")).jsonText(at: Bind(.text("a"))) }.emit()
    fatalError("Expected F1 JSON-operator rejection")
} catch SQLError.unsupportedFeature(.jsonOperators) {}
let substring = try Select { Expression.call(.substring, [.bind(.text("abcdef")), .literal(.integer(2)), .literal(.integer(3))]) }.emit(profile: .f2a)
precondition(substring.sql == "SELECT substr(?1, 2, 3)")
precondition(substring.bindings == [.text("abcdef")])
do {
    _ = try Select { Expression.call(.ifNull, [.literal(.null), .literal(.integer(1))]) }.emit()
    fatalError("Expected F1 F2A-function rejection")
} catch SQLError.unsupportedFeature(.scalarFunctions) {}
let unhex = try Select { Expression.call(.unhex, [.bind(.text("4142"))]) }.emit(profile: .f2a)
precondition(unhex.sql == "SELECT unhex(?1)")
precondition(unhex.bindings == [.text("4142")])
let described = RegisteredScalarFunction(Identifier("provider_fn"), minimumArguments: 1, maximumArguments: 1)
let custom = try Select { Expression.call(described, [.bind(.integer(4))]) }.emit(profile: .f2a)
precondition(custom.sql == "SELECT \"provider_fn\"(?1)")
precondition(custom.bindings == [.integer(4)])
do {
    _ = try Select { Expression.call(described, []) }.emit(profile: .f2a)
    fatalError("Expected registered-function arity rejection")
} catch SQLError.invalidRegisteredFunctionArity {}
let concat = try Select { Expression.call(.concat, [.bind(.text("a")), .literal(.null), .bind(.text("b"))]) }.emit(profile: .f2a)
precondition(concat.sql == "SELECT concat(?1, NULL, ?2)")
precondition(concat.bindings == [.text("a"), .text("b")])
let conditional = try Select { Expression.call(.iif, [.bind(.integer(1)), .bind(.text("yes")), .bind(.text("no"))]) }.emit(profile: .f2a)
precondition(conditional.sql == "SELECT iif(?1, ?2, ?3)")
precondition(conditional.bindings == [.integer(1), .text("yes"), .text("no")])
let zeroBlob = try Select { Expression.call(.zeroBlob, [.bind(.integer(2))]) }.emit(profile: .f2a)
precondition(zeroBlob.sql == "SELECT zeroblob(?1)")
precondition(zeroBlob.bindings == [.integer(2)])
let epoch = try Select { Expression.call(.unixEpoch, [.bind(.text("1970-01-01"))]) }.emit(profile: .f2a)
precondition(epoch.sql == "SELECT unixepoch(?1)")
precondition(epoch.bindings == [.text("1970-01-01")])
let hint = try Select { Expression.call(.likelihood, [.bind(.integer(7)), .literal(.real(0.25))]) }.emit(profile: .f2a)
precondition(hint.sql == "SELECT likelihood(?1, 0.25)")
precondition(hint.bindings == [.integer(7)])
let regex = try Select { Bind(.text("abc")).regexp(Bind(.text("^a"))) }.emit(profile: .f2a)
precondition(regex.sql == "SELECT (?1 REGEXP ?2)")
precondition(regex.bindings == [.text("abc"), .text("^a")])
do {
    _ = try Select { Bind(.text("abc")).notRegexp(Bind(.text("^a"))) }.emit()
    fatalError("Expected F1 REGEXP rejection")
} catch SQLError.unsupportedFeature(.regexpOperators) {}
let match = try Select { Expression.column(QualifiedName("docs_fts")).matches(Bind(.text("apple"))) }.emit(profile: .f2a)
precondition(match.sql == "SELECT (\"docs_fts\" MATCH ?1)")
precondition(match.bindings == [.text("apple")])
do {
    _ = try Select { Bind(.text("a")).matches(Bind(.text("a"))) }.emit()
    fatalError("Expected F1 MATCH rejection")
} catch SQLError.unsupportedFeature(.matchOperators) {}
let leftRow = RowValue([.bind(.integer(1)), .bind(.integer(2))])
let rightRow = RowValue([.bind(.integer(1)), .bind(.integer(3))])
let rowResult = try Select { leftRow.compared(.lessThan, to: rightRow) }.emit(profile: .f2a)
precondition(rowResult.sql == "SELECT ((?1, ?2) < (?3, ?4))")
precondition(rowResult.bindings == [.integer(1), .integer(2), .integer(1), .integer(3)])
do {
    _ = try Select { leftRow.compared(.equal, to: rightRow) }.emit()
    fatalError("Expected F1 row-comparison rejection")
} catch SQLError.unsupportedFeature(.rowComparisons) {}
let rowMembership = try Select { leftRow.inRows([rightRow]) }.emit(profile: .f2a)
precondition(rowMembership.sql == "SELECT ((?1, ?2) IN ((?3, ?4)))")
precondition(rowMembership.bindings == [.integer(1), .integer(2), .integer(1), .integer(3)])
do {
    _ = try Select { leftRow.inRows([rightRow]) }.emit()
    fatalError("Expected F1 row-membership rejection")
} catch SQLError.unsupportedFeature(.rowMembership) {}
let rowBetween = try Select { leftRow.between(leftRow, and: rightRow) }.emit(profile: .f2a)
precondition(rowBetween.sql == "SELECT ((?1, ?2) BETWEEN (?3, ?4) AND (?5, ?6))")
precondition(rowBetween.bindings == [.integer(1), .integer(2), .integer(1), .integer(2), .integer(1), .integer(3)])
do {
    _ = try Select { leftRow.between(leftRow, and: rightRow) }.emit()
    fatalError("Expected F1 row-BETWEEN rejection")
} catch SQLError.unsupportedFeature(.rowBetween) {}
let indexedSource = TableReference(QualifiedName("items"), alias: Identifier("i"),
                                   index: .indexedBy(Identifier("items_by_name")))
let indexedQuery = Select { Bind(.integer(3)) }.from(indexedSource)
let indexed = try indexedQuery.emit(profile: .f2b)
precondition(indexed.sql == "SELECT ?1 FROM \"items\" AS \"i\" INDEXED BY \"items_by_name\"")
precondition(indexed.bindings == [.integer(3)])
do {
    _ = try indexedQuery.emit(profile: .f2a)
    fatalError("Expected F2A index requirement rejection")
} catch SQLError.unsupportedFeature(.tableIndex) {}
let joined = Select { AllColumns() }.from(TableReference(QualifiedName("a")))
    .join(Join(.naturalFull, TableReference(QualifiedName("b")), constraint: .none))
let joinedSQL = try joined.emit(profile: .f2b)
precondition(joinedSQL.sql == "SELECT * FROM \"a\" NATURAL FULL JOIN \"b\"")
do {
    _ = try joined.emit(profile: .f2a)
    fatalError("Expected F2A extended-join rejection")
} catch SQLError.unsupportedFeature(.extendedJoins) {}
let nested = Select { Bind(.integer(1)); Expression.scalarSubquery(Select { Bind(.integer(2)) }) }
let nestedSQL = try nested.emit(profile: .f2b)
precondition(nestedSQL.sql == "SELECT ?1, (SELECT ?2)")
precondition(nestedSQL.bindings == [.integer(1), .integer(2)])
do {
    _ = try nested.emit(profile: .f2a)
    fatalError("Expected F2A subquery rejection")
} catch SQLError.unsupportedFeature(.expressionSubqueries) {}
let membership = try Select { Bind(.integer(1)).inSubquery(Select { Bind(.integer(2)) }) }.emit(profile: .f2b)
precondition(membership.sql == "SELECT (?1 IN (SELECT ?2))")
precondition(membership.bindings == [.integer(1), .integer(2)])
let rowSubquery = try Select {
    leftRow.inSubquery(Select { Bind(.integer(1)); Bind(.integer(2)) })
}.emit(profile: .f2b)
precondition(rowSubquery.sql == "SELECT ((?1, ?2) IN (SELECT ?3, ?4))")
precondition(rowSubquery.bindings == [.integer(1), .integer(2), .integer(1), .integer(2)])
let derived = Select { Bind(.integer(3)) }.from(Select { Bind(.integer(7)).as("n") }, as: Identifier("q"))
let derivedSQL = try derived.emit(profile: .f2b)
precondition(derivedSQL.sql == "SELECT ?1 FROM (SELECT ?2 AS \"n\") AS \"q\"")
precondition(derivedSQL.bindings == [.integer(3), .integer(7)])
do {
    _ = try derived.emit(profile: .f2a)
    fatalError("Expected F2A derived-source rejection")
} catch SQLError.unsupportedFeature(.derivedSources) {}
let derivedJoin = try Select { AllColumns() }.from(TableReference(QualifiedName("items")))
    .join(.cross, Select { Bind(.integer(7)).as("n") }, as: Identifier("q"), constraint: .none)
    .emit(profile: .f2b)
precondition(derivedJoin.sql == "SELECT * FROM \"items\" CROSS JOIN (SELECT ?1 AS \"n\") AS \"q\"")
precondition(derivedJoin.bindings == [.integer(7)])
let compound = try CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) }).emit(profile: .f2b)
precondition(compound.sql == "SELECT ?1 UNION ALL SELECT ?2")
precondition(compound.bindings == [.integer(1), .integer(2)])
let compoundLimit = try CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) })
    .orderBy([OrderingTerm(.ordinal(1), direction: .descending)])
    .limit(.bind(.integer(1))).emit(profile: .f2b)
precondition(compoundLimit.sql == "SELECT ?1 UNION ALL SELECT ?2 ORDER BY 1 DESC LIMIT ?3")
precondition(compoundLimit.bindings == [.integer(1), .integer(2), .integer(1)])
let valuesQueryResult = try ValuesQuery([[.bind(.integer(1))], [.bind(.integer(2))]]).emit(profile: .f2b)
precondition(valuesQueryResult.sql == "VALUES (?1), (?2)")
precondition(valuesQueryResult.bindings == [.integer(1), .integer(2)])
let valuesSource = try Select { AllColumns() }
    .from(ValuesQuery([[.bind(.integer(1))]]), as: Identifier("v")).emit(profile: .f2b)
precondition(valuesSource.sql == "SELECT * FROM (VALUES (?1)) AS \"v\"")
precondition(valuesSource.bindings == [.integer(1)])
let valuesJoin = try Select { AllColumns() }.from(TableReference(QualifiedName("items")))
    .join(.cross, ValuesQuery([[.bind(.integer(1))]]), as: Identifier("v"), constraint: .none).emit(profile: .f2b)
precondition(valuesJoin.sql == "SELECT * FROM \"items\" CROSS JOIN (VALUES (?1)) AS \"v\"")
precondition(valuesJoin.bindings == [.integer(1)])
let valuesCompound = try CompoundSelect(ValuesQuery([[.bind(.integer(1))]]))
    .appending(.unionAll, Select { Bind(.integer(2)) }).emit(profile: .f2b)
precondition(valuesCompound.sql == "VALUES (?1) UNION ALL SELECT ?2")
precondition(valuesCompound.bindings == [.integer(1), .integer(2)])
let witnessCTE = CommonTableExpression(Identifier("one"), columns: [Identifier("n")],
    body: .values(ValuesQuery([[.bind(.integer(1))]])))
let witnessWith = try WithSelect([witnessCTE], body: Select { AllColumns() }
    .from(TableReference(QualifiedName("one")))).emit(profile: .f2b)
precondition(witnessWith.sql == "WITH \"one\" (\"n\") AS (VALUES (?1)) SELECT * FROM \"one\"")
precondition(witnessWith.bindings == [.integer(1)])
let nestedWith = try Select { Expression.scalarSubquery(.withSelect(WithSelect([witnessCTE],
    body: Select { AllColumns() }.from(TableReference(QualifiedName("one")))))) }.emit(profile: .f2b)
precondition(nestedWith.sql == "SELECT (WITH \"one\" (\"n\") AS (VALUES (?1)) SELECT * FROM \"one\")")
precondition(nestedWith.bindings == [.integer(1)])
let withValues = try WithSelect([witnessCTE], body: .values(ValuesQuery([[.bind(.integer(2))]]))).emit(profile: .f2b)
precondition(withValues.sql == "WITH \"one\" (\"n\") AS (VALUES (?1)) VALUES (?2)")
precondition(withValues.bindings == [.integer(1), .integer(2)])
let filteredAggregate = try Select { AggregateCall.countAll().filter(Bind(.integer(1))) }.emit(profile: .f2c)
precondition(filteredAggregate.sql == "SELECT (count(*) FILTER (WHERE ?1))")
precondition(filteredAggregate.bindings == [.integer(1)])
do {
    _ = try Select { AggregateCall.countAll().filter(Bind(.integer(1))) }.emit(profile: .f2b)
    fatalError("Expected F2B aggregate FILTER rejection")
} catch SQLError.unsupportedFeature(.aggregateFilter) {}
let commonQuery: Query = .compound(CompoundSelect(Select { Bind(.integer(1)) })
    .appending(.unionAll, Select { Bind(.integer(2)) }))
let nestedCompound = try Select { Bind(.integer(2)).inSubquery(commonQuery) }.emit(profile: .f2b)
precondition(nestedCompound.sql == "SELECT (?1 IN (SELECT ?2 UNION ALL SELECT ?3))")
precondition(nestedCompound.bindings == [.integer(2), .integer(1), .integer(2)])
var deep = Expression.literal(.integer(1))
for _ in 0..<50_000 { deep = .grouped(deep) }
do {
    _ = try Select { deep }.emit()
    fatalError("Expected depth rejection")
} catch SQLError.limitExceeded(.depth) {}
do {
    _ = try statement.emit(limits: SQLLimits(sqlBytes: 1))
    fatalError("Expected byte-budget rejection")
} catch SQLError.limitExceeded(.sqlBytes) {}
print("PASS SQLConsumerWitness: role builder, exact SQL/binds, depth and byte budgets")
