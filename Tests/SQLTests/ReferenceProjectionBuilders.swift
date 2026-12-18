import SQL

/// Test/benchmark reference normalizer. It never calls the production builder's
/// append methods. First failure stops normalization and discards retained items.
struct ReferenceProjection {
    let items: [Selection]
    let error: SQLError?

    static var empty: Self { Self(items: [], error: nil) }

    static func item(_ item: Selection) -> Self {
        Self(items: [item], error: nil)
    }

    static func joined(_ components: [Self]) -> Self {
        var items: [Selection] = []
        for component in components {
            if let error = component.error {
                return Self(items: [], error: error)
            }
            guard component.items.count <= SyntaxLimits.maximumClauseItems - items.count else {
                return Self(items: [], error: .limitExceeded(.clauseItems))
            }
            items.append(contentsOf: component.items)
        }
        return Self(items: items, error: nil)
    }

    func select() throws(SQLError) -> Select {
        if let error { throw error }
        return Select(items)
    }
}

/// A: each child is converted to the same concrete array carrier before
/// buildBlock combines all children. This is intentionally a test reference.
@resultBuilder
enum ListProjectionBuilder {
    static func buildExpression(_ expression: some SQLExpressible) -> ReferenceProjection {
        .item(.expression(expression.sqlExpression, alias: nil))
    }

    static func buildExpression(_ selection: Selection) -> ReferenceProjection {
        .item(selection)
    }

    static func buildExpression(_ wildcard: AllColumns) -> ReferenceProjection {
        .item(.wildcard(table: wildcard.table))
    }

    static func buildBlock(_ components: ReferenceProjection...) -> ReferenceProjection {
        .joined(components)
    }

    static func buildEither(first: ReferenceProjection) -> ReferenceProjection { first }
    static func buildEither(second: ReferenceProjection) -> ReferenceProjection { second }

    static func buildOptional(_ component: ReferenceProjection?) -> ReferenceProjection {
        component ?? .empty
    }

    static func buildArray(_ components: [ReferenceProjection]) -> ReferenceProjection {
        .joined(components)
    }
}

/// C: concrete arrays are combined one partial block at a time.
@resultBuilder
enum PartialProjectionBuilder {
    static func buildExpression(_ expression: some SQLExpressible) -> ReferenceProjection {
        .item(.expression(expression.sqlExpression, alias: nil))
    }

    static func buildExpression(_ selection: Selection) -> ReferenceProjection {
        .item(selection)
    }

    static func buildExpression(_ wildcard: AllColumns) -> ReferenceProjection {
        .item(.wildcard(table: wildcard.table))
    }

    static func buildBlock() -> ReferenceProjection { .empty }

    static func buildPartialBlock(first: ReferenceProjection) -> ReferenceProjection { first }

    static func buildPartialBlock(
        accumulated: ReferenceProjection, next: ReferenceProjection
    ) -> ReferenceProjection {
        .joined([accumulated, next])
    }

    static func buildEither(first: ReferenceProjection) -> ReferenceProjection { first }
    static func buildEither(second: ReferenceProjection) -> ReferenceProjection { second }

    static func buildOptional(_ component: ReferenceProjection?) -> ReferenceProjection {
        component ?? .empty
    }

    static func buildArray(_ components: [ReferenceProjection]) -> ReferenceProjection {
        .joined(components)
    }
}

func listSelect(
    @ListProjectionBuilder _ content: () -> ReferenceProjection
) throws(SQLError) -> Select {
    try content().select()
}

func partialSelect(
    @PartialProjectionBuilder _ content: () -> ReferenceProjection
) throws(SQLError) -> Select {
    try content().select()
}
