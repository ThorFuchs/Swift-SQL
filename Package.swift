// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Swift-SQL",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "SQL", targets: ["SQL"])],
    targets: [
        .target(name: "SQL"),
        .executableTarget(name: "SQLWitness", dependencies: ["SQL"]),
        .testTarget(name: "SQLTests", dependencies: ["SQL"])
    ],
    swiftLanguageModes: [.v6]
)
