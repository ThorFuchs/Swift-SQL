import SQL

// FILTER is only available on the aggregate-call role.
let invalid = Expression.aggregateFilter(Expression.literal(.integer(1)), predicate: .literal(.integer(1)))
