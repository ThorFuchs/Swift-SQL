import SQL

// A row value is not a scalar projection contribution.
let invalid: any ProjectionContent = RowValue([.literal(.integer(1)), .literal(.integer(2))])
