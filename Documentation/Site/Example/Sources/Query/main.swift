import SQL

struct Documents: Sendable {
    let id = Field<Int64>("id")
    let title = Field<String>("title")
    let category = Field<String?>("category")
}

let d = Table("documents", schema: Documents()).aliased(as: "d")

// Every modifier returns a new value, so a filter is a plain `if`.
func documents(in category: String?) -> Select {
    let all = Select { d.id; d.title }
        .from(d)
        .orderBy { d.title.asc(nulls: .last); d.id.asc() }
        .limit(Bind(.integer(20)))
    guard let category else { return all }
    return all.where(d.category.eq(Bind(.text(category))))
}

for category in [nil, "research"] {
    let output = try documents(in: category).emit()
    print(output.sql)
    for (index, value) in output.bindings.enumerated() {
        print("  ?\(index + 1) = \(value)")
    }
}
