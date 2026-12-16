/// One SQL name component. Dots are data, never implicit qualification.
/// Identity uses UTF-8 bytes, not Swift String's canonical equivalence.
public struct Identifier: Sendable, Hashable {
    public let rawValue: String

    public init(_ rawValue: String) { self.rawValue = rawValue }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue.utf8.elementsEqual(rhs.rawValue.utf8)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue.utf8.count)
        for byte in rawValue.utf8 { hasher.combine(byte) }
    }
}

/// Explicitly separated name components; the emitter checks their grammar role.
public struct QualifiedName: Sendable, Hashable {
    public let parts: [Identifier]

    public init(_ parts: [Identifier]) { self.parts = parts }
    public init(_ name: String) { self.parts = [Identifier(name)] }
}

/// Engine-independent values. The emitter rejects non-finite reals.
/// Text equality is byte-exact; real equality compares the IEEE-754 bit pattern.
/// This is representation identity, not SQL comparison semantics.
public enum SQLValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob([UInt8])

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): true
        case let (.integer(a), .integer(b)): a == b
        case let (.real(a), .real(b)): a.bitPattern == b.bitPattern
        case let (.text(a), .text(b)): a.utf8.elementsEqual(b.utf8)
        case let (.blob(a), .blob(b)): a == b
        default: false
        }
    }
}
