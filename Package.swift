// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Swift-SQL",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "SQL", targets: ["SQL"])],
    dependencies: [],
    targets: [
        .target(name: "SQL"),
        .testTarget(name: "SQLTests", dependencies: ["SQL"]),
        .executableTarget(
            name: "SQLOracleFixtures",
            dependencies: ["SQL"],
            path: "Tools/OracleFixtures"
        ),
    ],
    swiftLanguageModes: [.v6]
)
