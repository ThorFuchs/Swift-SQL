/// Authoring protocols express grammar roles, not database value types.
public protocol ProjectionContent { func appendProjection(to output: inout [SelectionItem]) }
public protocol GroupingContent { func appendGrouping(to output: inout [Expr]) }
public protocol OrderingContent { func appendOrdering(to output: inout [OrderingTerm]) }
public protocol ExpressionContent: ProjectionContent, GroupingContent { var expression: Expr { get } }

extension ExpressionContent {
    public func appendProjection(to output: inout [SelectionItem]) { output.append(.expression(expression, alias: nil)) }
    public func appendGrouping(to output: inout [Expr]) { output.append(expression) }
    public func aliased(as name: String) -> SelectionItem { .expression(expression, alias: Identifier(name)) }
    public func asc() -> OrderingTerm { .init(.expression(expression)) }
    public func desc() -> OrderingTerm { .init(.expression(expression), direction: .desc) }
    public func eq(_ other: some ExpressionContent) -> Expr { .binary(.equal, expression, other.expression) }
    public func gt(_ other: some ExpressionContent) -> Expr { .binary(.greater, expression, other.expression) }
    public func isNull() -> Expr { .unary(.isNull, expression) }
    public func isNotNull() -> Expr { .unary(.isNotNull, expression) }
}
extension Expr: ExpressionContent { public var expression: Expr { self } }
extension SelectionItem: ProjectionContent { public func appendProjection(to output: inout [SelectionItem]) { output.append(self) } }
extension OrderingTerm: OrderingContent { public func appendOrdering(to output: inout [OrderingTerm]) { output.append(self) } }

/// Values are always bound, not interpolated into SQL source.
public struct Bind: ExpressionContent, Sendable {
    public let expression: Expr
    public init(_ value: SQLValue) { expression = .bind(value) }
    public init(_ value: String) { self.init(.text(value)) }
    public init(_ value: Int64) { self.init(.integer(value)) }
    public init(_ value: Int) { self.init(Int64(value)) }
    public init(_ value: Double) { self.init(.real(value)) }
}
public func sum(_ value: some ExpressionContent) -> Expr { .call(.sum, [value.expression]) }
public func countAll() -> Expr { .countAll }
public func and(_ lhs: some ExpressionContent, _ rhs: some ExpressionContent) -> Expr { .binary(.and, lhs.expression, rhs.expression) }

/// One shared builder; role checks occur at the consuming clause boundary.
@resultBuilder public enum SQLContentBuilder {
    public static func buildBlock<each Item>(_ items: repeat each Item) -> ContentGroup<repeat each Item> { .init(repeat each items) }
    public static func buildOptional<T>(_ content: T?) -> OptionalContent<T> { .init(content: content) }
    public static func buildEither<A, B>(first: A) -> ChoiceContent<A, B> { .first(first) }
    public static func buildEither<A, B>(second: B) -> ChoiceContent<A, B> { .second(second) }
    public static func buildArray<T>(_ items: [T]) -> LoopContent<T> { .init(items: items) }
}
public struct ContentGroup<each Item> {
    let items: (repeat each Item)
    init(_ items: repeat each Item) { self.items = (repeat each items) }
}
public struct OptionalContent<T> { let content: T? }
public enum ChoiceContent<A, B> { case first(A), second(B) }
public struct LoopContent<T> { let items: [T] }
extension ContentGroup: ProjectionContent where repeat each Item: ProjectionContent {
    public func appendProjection(to output: inout [SelectionItem]) { for item in repeat each items { item.appendProjection(to: &output) } }
}
extension OptionalContent: ProjectionContent where T: ProjectionContent {
    public func appendProjection(to output: inout [SelectionItem]) { content?.appendProjection(to: &output) }
}
extension ChoiceContent: ProjectionContent where A: ProjectionContent, B: ProjectionContent {
    public func appendProjection(to output: inout [SelectionItem]) {
        switch self { case .first(let x): x.appendProjection(to: &output); case .second(let x): x.appendProjection(to: &output) }
    }
}
extension LoopContent: ProjectionContent where T: ProjectionContent {
    public func appendProjection(to output: inout [SelectionItem]) { for item in items { item.appendProjection(to: &output) } }
}
extension ContentGroup: GroupingContent where repeat each Item: GroupingContent {
    public func appendGrouping(to output: inout [Expr]) { for item in repeat each items { item.appendGrouping(to: &output) } }
}
extension OptionalContent: GroupingContent where T: GroupingContent {
    public func appendGrouping(to output: inout [Expr]) { content?.appendGrouping(to: &output) }
}
extension ChoiceContent: GroupingContent where A: GroupingContent, B: GroupingContent {
    public func appendGrouping(to output: inout [Expr]) {
        switch self { case .first(let x): x.appendGrouping(to: &output); case .second(let x): x.appendGrouping(to: &output) }
    }
}
extension LoopContent: GroupingContent where T: GroupingContent {
    public func appendGrouping(to output: inout [Expr]) { for item in items { item.appendGrouping(to: &output) } }
}
extension ContentGroup: OrderingContent where repeat each Item: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) { for item in repeat each items { item.appendOrdering(to: &output) } }
}
extension OptionalContent: OrderingContent where T: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) { content?.appendOrdering(to: &output) }
}
extension ChoiceContent: OrderingContent where A: OrderingContent, B: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) {
        switch self { case .first(let x): x.appendOrdering(to: &output); case .second(let x): x.appendOrdering(to: &output) }
    }
}
extension LoopContent: OrderingContent where T: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) { for item in items { item.appendOrdering(to: &output) } }
}
