// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Snip",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Snip",
            path: "Sources/Snip",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "SnipTests",
            dependencies: ["Snip"],
            path: "Tests/SnipTests",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
