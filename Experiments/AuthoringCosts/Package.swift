// swift-tools-version: 6.4
import PackageDescription

// Measures what building and emitting statements costs. Not part of the shipped package.
let package = Package(
    name: "AuthoringCosts",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Swift-SQL", path: "../..")],
    targets: [
        .target(name: "CAllocations"),
        .executableTarget(
            name: "AuthoringCosts",
            dependencies: ["CAllocations", .product(name: "SQL", package: "Swift-SQL")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
