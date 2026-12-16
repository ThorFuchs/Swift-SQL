// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SQLConsumerWitness",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "SQLConsumerWitness", dependencies: [
        .product(name: "SQL", package: "Swift-SQL")
    ])],
    swiftLanguageModes: [.v6]
)
