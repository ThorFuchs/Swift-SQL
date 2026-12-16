/// An ordered SQLite version triple used for syntax admission, not a runtime probe.
public struct SQLiteVersion: Sendable, Equatable, Comparable {
    /// The major version component.
    public let major: Int
    /// The minor version component.
    public let minor: Int
    /// The patch version component.
    public let patch: Int

    /// Creates an explicitly supplied version triple.
    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Compares major, minor and patch components lexicographically.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// An explicitly version-gated syntax feature.
public enum SQLiteFeature: String, Sendable {
    /// Explicit NULLS FIRST or NULLS LAST, admitted at SQLite 3.30.0 or later.
    case nullsOrdering
}

/// Syntax admission only. This is not a runtime probe, connection, extension
/// receipt or authorization policy. Native preparation is still required.
public struct SQLiteProfile: Sendable {
    /// The version used for syntax checks.
    public let version: SQLiteVersion

    /// Creates a syntax profile without inspecting a runtime.
    public init(version: SQLiteVersion) { self.version = version }

    /// The F1 syntax baseline, SQLite 3.54.1.
    public static let baseline = Self(version: SQLiteVersion(3, 54, 1))

    /// Reports version-based syntax admission for the requested feature.
    public func admits(_ feature: SQLiteFeature) -> Bool {
        switch feature {
        case .nullsOrdering: version >= SQLiteVersion(3, 30, 0)
        }
    }
}
