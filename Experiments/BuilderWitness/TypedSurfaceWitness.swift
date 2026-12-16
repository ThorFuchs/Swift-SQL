// Standalone schema/key-path/parameter-pack witness. Not a database API.
struct Field<Value: Sendable>: Sendable { let name: String }
struct ColumnRef<Value: Sendable>: Sendable { let qualifier: String; let name: String }
@dynamicMemberLookup
struct TableRef<Schema: Sendable>: Sendable {
    let name: String
    let qualifier: String
    let schema: Schema
    func aliased(as alias: String) -> Self { .init(name: name, qualifier: alias, schema: schema) }
    subscript<Value: Sendable>(dynamicMember path: KeyPath<Schema, Field<Value>>) -> ColumnRef<Value> {
        .init(qualifier: qualifier, name: schema[keyPath: path].name)
    }
}
struct Documents: Sendable {
    let id = Field<Int64>(name: "id")
    let title = Field<String>(name: "title")
    let category = Field<String?>(name: "category")
}
struct Projection<each Value: Sendable>: Sendable {
    let columns: (repeat ColumnRef<each Value>)
    init(_ columns: repeat ColumnRef<each Value>) { self.columns = (repeat each columns) }
    var names: [String] {
        var out: [String] = []
        for c in repeat each columns { out.append(c.qualifier + "." + c.name) }
        return out
    }
}
let d = TableRef(name: "documents", qualifier: "documents", schema: Documents()).aliased(as: "d")
#if NEGATIVE
let invalid = d.unknown
#else
let projection: Projection<Int64, String, String?> = Projection(d.id, d.title, d.category)
precondition(projection.names == ["d.id", "d.title", "d.category"])
let id: ColumnRef<Int64> = d.id
precondition(id.qualifier == "d" && id.name == "id")
print("PASS: typed key-path members, alias identity, heterogeneous declared projection shape")
#endif
