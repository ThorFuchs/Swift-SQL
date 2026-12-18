import SQL

// Expected: AllColumns does not conform to ExpressionContent.
let invalid = Select { AllColumns() }.groupBy {
    AllColumns()
}
