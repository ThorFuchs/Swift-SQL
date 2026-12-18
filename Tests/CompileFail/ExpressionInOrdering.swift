import SQL

// Expected: Bind does not conform to OrderingContent. Choose an OrderingTerm.
let invalid = Select { Literal(.integer(1)) }.orderBy {
    Bind(.integer(1))
}
