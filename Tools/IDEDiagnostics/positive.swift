import SQL

let shared = Literal(.integer(9)).subtracting(Literal(.integer(4)).subtracting(Literal(.integer(1))))
let values = [1, 2, 3]
let query = Select {
    for value in values {
        if value.isMultiple(of: 2) { Bind(.integer(Int64(value))) }
        else { shared.as("s") }
    }
}
