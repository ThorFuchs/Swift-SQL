// swift-tools-version: 6.4
import PackageDescription

// Deliberately separate package graph. Import SQLSQLiteAdapter only in a consumer
// that already chooses SQLiteSwift. The SQL core depends on neither module.
let package = Package(
    name: "Swift-SQL-SQLiteAdapter",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "SQLSQLiteAdapter", targets: ["SQLSQLiteAdapter"])],
    dependencies: [
        .package(path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-SQLite.git", revision: "57e5063bb584c343d70843277741f6977acc59c3", traits: [])
    ],
    targets: [
        .target(name: "SQLSQLiteAdapter", dependencies: [
            .product(name: "SQL", package: "Swift-SQL"),
            .product(name: "SQLiteSwift", package: "Swift-SQLite")
        ]),
        .testTarget(name: "SQLSQLiteAdapterTests", dependencies: [
            "SQLSQLiteAdapter", .product(name: "SQL", package: "Swift-SQL"),
            .product(name: "SQLiteSwift", package: "Swift-SQLite")
        ])
    ],
    swiftLanguageModes: [.v6]
)
