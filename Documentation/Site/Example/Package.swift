// swift-tools-version: 6.4
// The programs on the website. The site build runs them against the documented release.
import PackageDescription

let package = Package(
    name: "Example",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-SQL", path: "../../..", traits: ["SQLiteAdapter"]),
        .package(url: "https://github.com/ThorFuchs/Swift-SQLite.git", from: "1.8.0"),
    ],
    targets: [
        .executableTarget(name: "Query", dependencies: [.product(name: "SQL", package: "Swift-SQL")]),
        .executableTarget(name: "Rows", dependencies: [
            .product(name: "SQL", package: "Swift-SQL"),
            .product(name: "SQLSQLiteAdapter", package: "Swift-SQL"),
            .product(name: "SQLSQLiteResults", package: "Swift-SQL"),
            .product(name: "SQLiteSwift", package: "Swift-SQLite"),
        ]),
        .executableTarget(name: "Checks", dependencies: [.product(name: "SQL", package: "Swift-SQL")]),
    ],
    swiftLanguageModes: [.v6]
)
