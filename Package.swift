// swift-tools-version: 6.4
import PackageDescription

// The SQL core has no dependencies. The optional SQLSQLiteAdapter and
// SQLSQLiteResults products are empty unless a consumer enables the SQLiteAdapter trait; only then does
// SwiftPM resolve Swift-SQLite. The default resolved graph stays empty.
let package = Package(
    name: "Swift-SQL",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "SQL", targets: ["SQL"]),
        .library(name: "SQLSQLiteAdapter", targets: ["SQLSQLiteAdapter"]),
        .library(name: "SQLSQLiteResults", targets: ["SQLSQLiteResults"]),
    ],
    traits: [
        .trait(
            name: "SQLiteAdapter",
            description: "SQLSQLiteAdapter and SQLSQLiteResults: run RenderedSQL in a caller-owned SQLiteSwift transaction and read typed rows."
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
        .target(
            name: "SQLSQLiteResults",
            dependencies: [
                "SQL",
                "SQLSQLiteAdapter",
                .product(name: "SQLiteSwift", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
                .product(name: "SQLiteSwiftModels", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
            ],
            path: "Adapters/SQLite/Sources/SQLSQLiteResults"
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
        .testTarget(
            name: "SQLSQLiteResultsTests",
            dependencies: [
                "SQL",
                "SQLSQLiteAdapter",
                "SQLSQLiteResults",
                .product(name: "SQLiteSwift", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
                .product(name: "SQLiteSwiftModels", package: "Swift-SQLite", condition: .when(traits: ["SQLiteAdapter"])),
            ],
            path: "Adapters/SQLite/Tests/SQLSQLiteResultsTests"
        ),
        .executableTarget(
            name: "SQLOracleFixtures",
            dependencies: ["SQL"],
            path: "Tools/OracleFixtures"
        ),
    ],
    swiftLanguageModes: [.v6]
)
