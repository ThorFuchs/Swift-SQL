// swift-tools-version: 6.4
import PackageDescription

// An external consumer of the opt-in adapter. xcodebuild can't enable a trait of the
// package it builds, so this package enables it and runs the adapter's own tests, which
// it shares through symlinks.
let package = Package(
    name: "AdapterWitness",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "AdapterWitness", targets: ["AdapterWitness"])],
    dependencies: [
        .package(path: "../..", traits: ["SQLiteAdapter"]),
        .package(url: "https://github.com/ThorFuchs/Swift-SQLite.git", exact: "1.7.0"),
    ],
    targets: [
        .target(name: "AdapterWitness", dependencies: [
            .product(name: "SQL", package: "Swift-SQL"),
            .product(name: "SQLSQLiteAdapter", package: "Swift-SQL"),
            .product(name: "SQLiteSwift", package: "Swift-SQLite"),
        ]),
        .testTarget(name: "AdapterWitnessTests", dependencies: [
            "AdapterWitness",
            .product(name: "SQL", package: "Swift-SQL"),
            .product(name: "SQLSQLiteAdapter", package: "Swift-SQL"),
            .product(name: "SQLSQLiteResults", package: "Swift-SQL"),
            .product(name: "SQLiteSwift", package: "Swift-SQLite"),
            .product(name: "SQLiteSwiftModels", package: "Swift-SQLite"),
        ], swiftSettings: [.define("SQLiteAdapter")]),
    ],
    swiftLanguageModes: [.v6]
)
