// swift-tools-version: 6.4
import PackageDescription

// The SQL core has no dependencies. The optional SQLSQLiteAdapter product is
// empty unless a consumer enables the SQLiteAdapter trait; only then does
// SwiftPM resolve Swift-SQLite. The default resolved graph stays empty.
let package = Package(
    name: "Swift-SQL",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SQL", targets: ["SQL"]),
        .library(name: "SQLSQLiteAdapter", targets: ["SQLSQLiteAdapter"]),
    ],
    traits: [
        .trait(
            name: "SQLiteAdapter",
            description: "SQLSQLiteAdapter: hand RenderedSQL to a caller-owned SQLiteSwift transaction."
        ),
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-SQLite.git", from: "1.7.0"),
    ],
    targets: [
        .target(name: "SQL"),
        .target(
            name: "SQLSQLiteAdapter",
            dependencies: [
                "SQL",
                .product(name: "SQLiteSwift", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
            ],
            path: "Adapters/SQLite/Sources/SQLSQLiteAdapter"
        ),
        .testTarget(name: "SQLTests", dependencies: ["SQL"]),
        .testTarget(
            name: "SQLSQLiteAdapterTests",
            dependencies: [
                "SQL",
                "SQLSQLiteAdapter",
                .product(name: "SQLiteSwift", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
            ],
            path: "Adapters/SQLite/Tests/SQLSQLiteAdapterTests"
        ),
        .executableTarget(
            name: "SQLOracleFixtures",
            dependencies: ["SQL"],
            path: "Tools/OracleFixtures"
        ),
    ],
    swiftLanguageModes: [.v6]
)
