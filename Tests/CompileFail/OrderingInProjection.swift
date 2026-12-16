import SQL

// Expected: OrderingTerm does not conform to ProjectionContent.
let invalid = Select {
    Literal(.integer(1)).asc()
}
