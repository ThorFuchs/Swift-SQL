/// Joined sources in parentheses, for the right side of a join: `a LEFT JOIN (b JOIN c ON …) ON …`.
///
/// Joins run from left to right. A group runs its own joins first. The names of its
/// tables stay visible outside, unlike those of a derived table.
public struct JoinGroup: Sendable {
    /// Holds the sources only. Its projection stays empty and is never emitted.
    let sources: Select

    private init(sources: Select) { self.sources = sources }

    /// Starts a group with a named table.
    public init(_ table: TableReference) { self.init(sources: Select([]).from(table)) }

    /// Starts a group with an aliased query.
    public init(_ query: Query, as alias: Identifier) { self.init(sources: Select([]).from(query, as: alias)) }

    /// Appends a join to a named table.
    public func join(_ join: Join) -> Self { Self(sources: sources.join(join)) }

    /// Appends a join to an aliased query.
    public func join(_ kind: JoinKind, _ query: Query, as alias: Identifier, constraint: JoinConstraint) -> Self {
        Self(sources: sources.join(kind, query, as: alias, constraint: constraint))
    }

    /// Appends a join to another group.
    public func join(_ kind: JoinKind, _ group: JoinGroup, constraint: JoinConstraint) -> Self {
        Self(sources: sources.join(kind, group, constraint: constraint))
    }

    /// The joins of the group in their original order.
    public var joinContributions: [JoinContribution] { sources.joinContributions }

    /// The first recorded construction failure, if any.
    public var diagnostic: SQLError? { sources.diagnostic }
}
