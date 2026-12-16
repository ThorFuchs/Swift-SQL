// Standalone design witness, not production implementation.
protocol ProjectionContent { func append(to out: inout [String]) }
struct Column: ProjectionContent { let name: String; func append(to out: inout [String]) { out.append(name) } }
struct Aggregate: ProjectionContent { let name: String; func append(to out: inout [String]) { out.append(name) } }
struct Ordering { let name: String }
struct Group<each Item> { let items: (repeat each Item); init(_ items: repeat each Item) { self.items = (repeat each items) } }
extension Group: ProjectionContent where repeat each Item: ProjectionContent {
    func append(to out: inout [String]) { for item in repeat each items { item.append(to: &out) } }
}
struct Choice<A, B> { let first: A?; let second: B? }
extension Choice: ProjectionContent where A: ProjectionContent, B: ProjectionContent {
    func append(to out: inout [String]) { first?.append(to: &out); second?.append(to: &out) }
}
extension Optional: ProjectionContent where Wrapped: ProjectionContent {
    func append(to out: inout [String]) { self?.append(to: &out) }
}
struct Loop<Item> { let items: [Item] }
extension Loop: ProjectionContent where Item: ProjectionContent {
    func append(to out: inout [String]) { for item in items { item.append(to: &out) } }
}
@resultBuilder enum PackBuilder {
    static func buildBlock<each Item>(_ items: repeat each Item) -> Group<repeat each Item> { Group(repeat each items) }
    static func buildOptional<T>(_ x: T?) -> T? { x }
    static func buildEither<A,B>(first: A) -> Choice<A,B> { Choice(first: first, second: nil) }
    static func buildEither<A,B>(second: B) -> Choice<A,B> { Choice(first: nil, second: second) }
    static func buildArray<T>(_ items: [T]) -> Loop<T> { Loop(items: items) }
}
@resultBuilder enum ListBuilder {
    static func buildExpression<T: ProjectionContent>(_ x: T) -> [String] { var a: [String] = []; x.append(to: &a); return a }
    static func buildBlock(_ x: [String]...) -> [String] { x.flatMap { $0 } }
    static func buildOptional(_ x: [String]?) -> [String] { x ?? [] }
    static func buildEither(first x: [String]) -> [String] { x }
    static func buildEither(second x: [String]) -> [String] { x }
    static func buildArray(_ x: [[String]]) -> [String] { x.flatMap { $0 } }
}
@resultBuilder enum PartialBuilder {
    static func buildExpression<T: ProjectionContent>(_ x: T) -> [String] { var a: [String] = []; x.append(to: &a); return a }
    static func buildPartialBlock(first x: [String]) -> [String] { x }
    static func buildPartialBlock(accumulated: [String], next: [String]) -> [String] { var a = accumulated; a.append(contentsOf: next); return a }
    static func buildOptional(_ x: [String]?) -> [String] { x ?? [] }
    static func buildEither(first x: [String]) -> [String] { x }
    static func buildEither(second x: [String]) -> [String] { x }
    static func buildArray(_ x: [[String]]) -> [String] { x.flatMap { $0 } }
}
func pack<T: ProjectionContent>(@PackBuilder _ f: () -> T) -> [String] { var out: [String] = []; f().append(to: &out); return out }
func list(@ListBuilder _ f: () -> [String]) -> [String] { f() }
func partial(@PartialBuilder _ f: () -> [String]) -> [String] { f() }
func witness(_ flag: Bool, _ ids: [String]) {
    let a = list { Column(name: "id"); Aggregate(name: "count(*)"); if flag { Column(name: "yes") } else { Aggregate(name: "no") }; if flag { Column(name: "optional") }; for id in ids { Column(name: id) } }
    let b = pack { Column(name: "id"); Aggregate(name: "count(*)"); if flag { Column(name: "yes") } else { Aggregate(name: "no") }; if flag { Column(name: "optional") }; for id in ids { Column(name: id) } }
    let c = partial { Column(name: "id"); Aggregate(name: "count(*)"); if flag { Column(name: "yes") } else { Aggregate(name: "no") }; if flag { Column(name: "optional") }; for id in ids { Column(name: id) } }
    let expected = ["id", "count(*)", flag ? "yes" : "no"] + (flag ? ["optional"] : []) + ids
    precondition(a == expected && b == expected && c == expected)
}
#if NEGATIVE
let invalid = pack { Ordering(name: "id DESC") }
#else
for f in [true, false] { for ids in [[], ["one", "two"]] { witness(f, ids) } }
print("PASS: four fixtures; A/B/C identical ordered projection content")
#endif
