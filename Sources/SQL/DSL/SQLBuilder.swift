/// Content that can contribute result columns to a SELECT.
///
/// Custom conformances are authoring code, not a sandbox. The built-in
/// conformances check the collection limit before appending each item.
public protocol ProjectionContent: Sendable {
    func appendProjection(to output: inout [Selection]) throws(SQLError)
}

/// Content that can contribute expressions to GROUP BY.
public protocol ExpressionContent: Sendable {
    func appendExpressions(to output: inout [Expression]) throws(SQLError)
}

/// Content that can contribute explicitly formed ORDER BY terms.
public protocol OrderingContent: Sendable {
    func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError)
}

/// Collects heterogeneous Swift values without imposing a grammar role.
/// The receiving clause imposes that role through conditional conformance.
@resultBuilder
public enum SQLBuilder {
    public static func buildBlock<each Component>(
        _ components: repeat each Component
    ) -> SQLContent<repeat each Component> {
        SQLContent(components: (repeat each components))
    }

    public static func buildEither<First, Second>(
        first component: First
    ) -> SQLChoice<First, Second> {
        .first(component)
    }

    public static func buildEither<First, Second>(
        second component: Second
    ) -> SQLChoice<First, Second> {
        .second(component)
    }

    public static func buildOptional<Component>(
        _ component: Component?
    ) -> SQLOptional<Component> {
        SQLOptional(component: component)
    }

    public static func buildArray<Component>(
        _ components: [Component]
    ) -> SQLArray<Component> {
        SQLArray(components: components)
    }
}

/// An ephemeral authoring value. SELECT stores concrete syntax, not this type.
public struct SQLContent<each Component> {
    let components: (repeat each Component)
}

extension SQLContent: Sendable where repeat each Component: Sendable {}

extension SQLContent: ProjectionContent where repeat each Component: ProjectionContent {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        for component in repeat each components {
            try component.appendProjection(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLContent: ExpressionContent where repeat each Component: ExpressionContent {
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        for component in repeat each components {
            try component.appendExpressions(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLContent: OrderingContent where repeat each Component: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        for component in repeat each components {
            try component.appendOrdering(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

/// Swift control flow chooses one authoring branch; it does not emit SQL CASE.
public enum SQLChoice<First, Second> {
    case first(First)
    case second(Second)
}

extension SQLChoice: Sendable where First: Sendable, Second: Sendable {}

extension SQLChoice: ProjectionContent where First: ProjectionContent, Second: ProjectionContent {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendProjection(to: &output)
        case .second(let content): try content.appendProjection(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

extension SQLChoice: ExpressionContent where First: ExpressionContent, Second: ExpressionContent {
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendExpressions(to: &output)
        case .second(let content): try content.appendExpressions(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

extension SQLChoice: OrderingContent where First: OrderingContent, Second: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendOrdering(to: &output)
        case .second(let content): try content.appendOrdering(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

public struct SQLOptional<Component> {
    let component: Component?
}

extension SQLOptional: Sendable where Component: Sendable {}

extension SQLOptional: ProjectionContent where Component: ProjectionContent {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        if let component { try component.appendProjection(to: &output) }
        try checkClauseItemCount(output.count)
    }
}

extension SQLOptional: ExpressionContent where Component: ExpressionContent {
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        if let component { try component.appendExpressions(to: &output) }
        try checkClauseItemCount(output.count)
    }
}

extension SQLOptional: OrderingContent where Component: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        if let component { try component.appendOrdering(to: &output) }
        try checkClauseItemCount(output.count)
    }
}

/// Runtime-shaped authoring content produced by a Swift for loop.
/// Swift executes that loop before SQL normalizes its content.
public struct SQLArray<Component> {
    let components: [Component]
}

extension SQLArray: Sendable where Component: Sendable {}

extension SQLArray: ProjectionContent where Component: ProjectionContent {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        for component in components {
            try component.appendProjection(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLArray: ExpressionContent where Component: ExpressionContent {
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        for component in components {
            try component.appendExpressions(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLArray: OrderingContent where Component: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        for component in components {
            try component.appendOrdering(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

func checkClauseItemCount(_ count: Int) throws(SQLError) {
    guard count <= SyntaxLimits.maximumClauseItems else {
        throw .limitExceeded(.clauseItems)
    }
}

func appendClauseItem<Item>(_ item: Item, to output: inout [Item]) throws(SQLError) {
    guard output.count < SyntaxLimits.maximumClauseItems else {
        throw .limitExceeded(.clauseItems)
    }
    output.append(item)
}

extension Selection: ProjectionContent {
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(self, to: &output)
    }
}

extension OrderingTerm: OrderingContent {
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        try appendClauseItem(self, to: &output)
    }
}

extension Select {
    /// Builds a runtime-shaped projection and immediately stores concrete AST.
    public init<Content: ProjectionContent>(@SQLBuilder _ content: () -> Content) {
        var projection: [Selection] = []
        do {
            try content().appendProjection(to: &projection)
            try checkClauseItemCount(projection.count)
            self.init(projection)
        } catch {
            self.init([])
            self.constructionError = error
        }
    }

    public func groupBy<Content: ExpressionContent>(
        @SQLBuilder _ content: () -> Content
    ) -> Self {
        var expressions: [Expression] = []
        do {
            try content().appendExpressions(to: &expressions)
            try checkClauseItemCount(expressions.count)
            return groupBy(expressions)
        } catch {
            var result = self
            if result.constructionError == nil { result.constructionError = error }
            return result
        }
    }

    public func orderBy<Content: OrderingContent>(
        @SQLBuilder _ content: () -> Content
    ) -> Self {
        var terms: [OrderingTerm] = []
        do {
            try content().appendOrdering(to: &terms)
            try checkClauseItemCount(terms.count)
            return orderBy(terms)
        } catch {
            var result = self
            if result.constructionError == nil { result.constructionError = error }
            return result
        }
    }
}
