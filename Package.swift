// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Serenity",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SerenityCore"),
        .executableTarget(
            name: "Serenity",
            dependencies: ["SerenityCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SerenityCoreTests", dependencies: ["SerenityCore"]),
    ]
)
