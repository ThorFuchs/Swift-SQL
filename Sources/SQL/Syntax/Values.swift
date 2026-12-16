/// One SQL name component. Dots are data, never implicit qualification.
/// Identity uses UTF-8 bytes, not Swift String's canonical equivalence.
public struct Identifier: Sendable, Hashable {
    /// The exact name component; punctuation is data.
    public let rawValue: String

    /// Creates one component. NUL is rejected during emission.
    public init(_ rawValue: String) { self.rawValue = rawValue }

    /// Tests exact UTF-8 identifier representation identity.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue.utf8.elementsEqual(rhs.rawValue.utf8)
    }

    /// Hashes the UTF-8 bytes consistently with identifier equality.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue.utf8.count)
        for byte in rawValue.utf8 { hasher.combine(byte) }
    }
}

/// Explicitly separated name components; the emitter checks their grammar role.
public struct QualifiedName: Sendable, Hashable {
    /// The explicit component sequence.
    public let parts: [Identifier]

    /// Creates a name without parsing dot characters.
    public init(_ parts: [Identifier]) { self.parts = parts }
    /// Creates a name without parsing dot characters.
    public init(_ name: String) { self.parts = [Identifier(name)] }
}

/// Engine-independent values. The emitter rejects non-finite reals.
/// Text equality is byte-exact; real equality compares the IEEE-754 bit pattern.
/// This is representation identity, not SQL comparison semantics.
public enum SQLValue: Sendable, Equatable {
    /// SQL NULL.
    case null
    /// A signed 64-bit integer representation.
    case integer(Int64)
    /// A Double representation; non-finite values are rejected by emission.
    case real(Double)
    /// Unicode text transported as exact UTF-8 bytes.
    case text(String)
    /// Binary octets, including an empty BLOB.
    case blob([UInt8])

    /// Tests storage-class and representation identity without SQL coercion.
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
