/// Content that can contribute result columns to a SELECT.
///
/// Custom conformances are authoring code, not a sandbox. The built-in
/// conformances check the collection limit before appending each item.
public protocol ProjectionContent: Sendable {
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    func appendProjection(to output: inout [Selection]) throws(SQLError)
}

/// Content that can contribute expressions to GROUP BY.
public protocol ExpressionContent: Sendable {
    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    func appendExpressions(to output: inout [Expression]) throws(SQLError)
}

/// Content that can contribute explicitly formed ORDER BY terms.
public protocol OrderingContent: Sendable {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
    func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError)
}

/// Collects heterogeneous Swift values without imposing a grammar role.
/// The receiving clause imposes that role through conditional conformance.
@resultBuilder
public enum SQLBuilder {
    /// Collects heterogeneous Swift authoring contributions in a parameter pack.
    public static func buildBlock<each Component>(
        _ components: repeat each Component
    ) -> SQLContent<repeat each Component> {
        SQLContent(components: (repeat each components))
    }

    /// Wraps the chosen Swift branch without emitting SQL control flow.
    public static func buildEither<First, Second>(
        first component: First
    ) -> SQLChoice<First, Second> {
        .first(component)
    }

    /// Wraps the chosen Swift branch without emitting SQL control flow.
    public static func buildEither<First, Second>(
        second component: Second
    ) -> SQLChoice<First, Second> {
        .second(component)
    }

    /// Wraps a possibly absent Swift contribution.
    public static func buildOptional<Component>(
        _ component: Component?
    ) -> SQLOptional<Component> {
        SQLOptional(component: component)
    }

    /// Collects the contributions already produced by a Swift loop.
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
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        for component in repeat each components {
            try component.appendProjection(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLContent: ExpressionContent where repeat each Component: ExpressionContent {
    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        for component in repeat each components {
            try component.appendExpressions(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLContent: OrderingContent where repeat each Component: OrderingContent {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        for component in repeat each components {
            try component.appendOrdering(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

/// Swift control flow chooses one authoring branch; it does not emit SQL CASE.
public enum SQLChoice<First, Second> {
    /// The contribution chosen by the first Swift branch.
    case first(First)
    /// The contribution chosen by the second Swift branch.
    case second(Second)
}

extension SQLChoice: Sendable where First: Sendable, Second: Sendable {}

extension SQLChoice: ProjectionContent where First: ProjectionContent, Second: ProjectionContent {
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendProjection(to: &output)
        case .second(let content): try content.appendProjection(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

extension SQLChoice: ExpressionContent where First: ExpressionContent, Second: ExpressionContent {
    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendExpressions(to: &output)
        case .second(let content): try content.appendExpressions(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

extension SQLChoice: OrderingContent where First: OrderingContent, Second: OrderingContent {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
    public func appendOrdering(to output: inout [OrderingTerm]) throws(SQLError) {
        switch self {
        case .first(let content): try content.appendOrdering(to: &output)
        case .second(let content): try content.appendOrdering(to: &output)
        }
        try checkClauseItemCount(output.count)
    }
}

/// An optional authoring contribution produced by Swift conditional control flow.
public struct SQLOptional<Component> {
    let component: Component?
}

extension SQLOptional: Sendable where Component: Sendable {}

extension SQLOptional: ProjectionContent where Component: ProjectionContent {
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        if let component { try component.appendProjection(to: &output) }
        try checkClauseItemCount(output.count)
    }
}

extension SQLOptional: ExpressionContent where Component: ExpressionContent {
    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        if let component { try component.appendExpressions(to: &output) }
        try checkClauseItemCount(output.count)
    }
}

extension SQLOptional: OrderingContent where Component: OrderingContent {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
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
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        for component in components {
            try component.appendProjection(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLArray: ExpressionContent where Component: ExpressionContent {
    /// Appends admitted expressions in contribution order, or throws a clause-limit diagnostic.
    public func appendExpressions(to output: inout [Expression]) throws(SQLError) {
        for component in components {
            try component.appendExpressions(to: &output)
            try checkClauseItemCount(output.count)
        }
    }
}

extension SQLArray: OrderingContent where Component: OrderingContent {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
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
    /// Appends admitted projection items in contribution order, or throws a clause-limit diagnostic.
    public func appendProjection(to output: inout [Selection]) throws(SQLError) {
        try appendClauseItem(self, to: &output)
    }
}

extension OrderingTerm: OrderingContent {
    /// Appends admitted ordering terms in contribution order, or throws a clause-limit diagnostic.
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

    /// Adds a GROUP BY list. Empty or repeated lists diagnose.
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

    /// Adds an ORDER BY list. Empty or repeated lists diagnose.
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
