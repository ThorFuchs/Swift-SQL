public struct SQLiteVersion: Sendable, Equatable, Comparable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

public enum SQLiteFeature: String, Sendable {
    case nullsOrdering
}

/// Syntax admission only. This is not a runtime probe, connection, extension
/// receipt or authorization policy. Native preparation is still required.
public struct SQLiteProfile: Sendable {
    public let version: SQLiteVersion

    public init(version: SQLiteVersion) { self.version = version }

    public static let baseline = Self(version: SQLiteVersion(3, 54, 1))

    public func admits(_ feature: SQLiteFeature) -> Bool {
        switch feature {
        case .nullsOrdering: version >= SQLiteVersion(3, 30, 0)
        }
    }
}
