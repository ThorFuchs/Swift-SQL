/// A declared schema field; Value is a codec expectation, not a proof of SQL type.
public struct Field<Value: Sendable>: Sendable {
    public let name: Identifier
    public init(_ name: String) { self.name = Identifier(name) }
}
public struct ColumnRef<Value: Sendable>: ExpressionContent, Sendable, Hashable {
    public let expression: Expr
}
@dynamicMemberLookup public struct TableRef<Schema: Sendable>: Sendable {
    public let table: Table
    public let fields: Schema
    public init(_ table: Table, fields: Schema) { self.table = table; self.fields = fields }
    public func aliased(as alias: String) -> Self { .init(table.aliased(as: alias), fields: fields) }
    public subscript<Value: Sendable>(dynamicMember key: KeyPath<Schema, Field<Value>>) -> ColumnRef<Value> {
        .init(expression: .column(table.qualifier + [fields[keyPath: key].name]))
    }
}

/// Canonical concrete SELECT value. Modifiers never overwrite singleton clauses.
public struct Select: Sendable, Hashable {
    public private(set) var projection: [SelectionItem]
    public private(set) var source: Table?
    public private(set) var joins: [Join] = []
    public private(set) var predicate: Expr?
    public private(set) var groups: [Expr]?
    public private(set) var havingPredicate: Expr?
    public private(set) var ordering: [OrderingTerm]?
    public private(set) var rowLimit: Expr?
    public private(set) var rowOffset: Expr?
    public private(set) var isDistinct = false
    private(set) var duplicate: Clause?

    public init(items: [SelectionItem]) { projection = items }
    public init<C: ProjectionContent>(@SQLContentBuilder _ content: () -> C) {
        var result: [SelectionItem] = []; content().appendProjection(to: &result); self.init(items: result)
    }
    private func setting<T>(_ key: WritableKeyPath<Self, T?>, _ value: T, clause: Clause) -> Self {
        var copy = self
        if copy[keyPath: key] != nil { if copy.duplicate == nil { copy.duplicate = clause } }
        else { copy[keyPath: key] = value }
        return copy
    }
    public func distinct() -> Self {
        var copy = self
        if isDistinct && copy.duplicate == nil { copy.duplicate = .distinct }
        copy.isDistinct = true; return copy
    }
    public func from(_ table: Table) -> Self { setting(\.source, table, clause: .from) }
    public func from<S>(_ table: TableRef<S>) -> Self { from(table.table) }
    public func join(_ join: Join) -> Self { var copy = self; copy.joins.append(join); return copy }
    public func `where`(_ content: () -> some ExpressionContent) -> Self { setting(\.predicate, content().expression, clause: .where) }
    public func groupBy<C: GroupingContent>(@SQLContentBuilder _ content: () -> C) -> Self {
        var list: [Expr] = []; content().appendGrouping(to: &list); return setting(\.groups, list, clause: .groupBy)
    }
    public func having(_ content: () -> some ExpressionContent) -> Self { setting(\.havingPredicate, content().expression, clause: .having) }
    public func orderBy<C: OrderingContent>(@SQLContentBuilder _ content: () -> C) -> Self {
        var list: [OrderingTerm] = []; content().appendOrdering(to: &list); return setting(\.ordering, list, clause: .orderBy)
    }
    public func limit(_ value: some ExpressionContent) -> Self { setting(\.rowLimit, value.expression, clause: .limit) }
    public func offset(_ value: some ExpressionContent) -> Self { setting(\.rowOffset, value.expression, clause: .offset) }
}
