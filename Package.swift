// swift-tools-version: 6.0
import PackageDescription

// Arbor: a local-only macOS file organizer built around a file tree.
// Zero third-party dependencies on purpose (system SQLite3 only).
let package = Package(
    name: "Arbor",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ArborCore", targets: ["ArborCore"]),
        .executable(name: "Arbor", targets: ["Arbor"]),
    ],
    targets: [
        // Engine: scanning, rules, dry-run planning, apply, undo, bookmarks. No UI imports.
        .target(
            name: "ArborCore",
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
        // SwiftUI app. Talks to the engine only through the types in API.swift.
        .executableTarget(
            name: "Arbor",
            dependencies: ["ArborCore"],
            resources: [.copy("Resources/CamoZeroDay_Makers_Mark_Transparent.svg")],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
        .testTarget(
            name: "ArborCoreTests",
            dependencies: ["ArborCore"],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
        // Adversarial safety tests written independently of the implementation.
        .testTarget(
            name: "ArborCoreSafetyTests",
            dependencies: ["ArborCore"],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
        // Security review tests (owner: the security reviewer).
        .testTarget(
            name: "ArborSecurityTests",
            dependencies: ["ArborCore"],
            swiftSettings: [.unsafeFlags(["-swift-version", "5"])]
        ),
    ]
)
