import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
}

// Expected: no KeyPath to a Field named missing; no String fallback exists.
let documents = Table("documents", schema: Documents())
let invalid = documents.missing
