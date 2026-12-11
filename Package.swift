// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SnipIt",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "SnipIt",
            path: "Sources/SnipIt",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "SnipItTests",
            dependencies: ["SnipIt"],
            path: "Tests/SnipItTests",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
