// swift-tools-version: 6.0
import PackageDescription

// SquaredAway: a local-only macOS file organizer built around a file tree.
// Zero third-party dependencies on purpose (system SQLite3 only).
let package = Package(
    name: "SquaredAwayFiles",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SquaredAwayCore", targets: ["SquaredAwayCore"]),
        .executable(name: "SquaredAwayFiles", targets: ["SquaredAwayFiles"]),
    ],
    targets: [
        // Engine: scanning, rules, dry-run planning, apply, undo, bookmarks. No UI imports.
        .target(
            name: "SquaredAwayCore"
        ),
        // SwiftUI app. Talks to the engine only through the types in API.swift.
        .executableTarget(
            name: "SquaredAwayFiles",
            dependencies: ["SquaredAwayCore"],
            resources: [.copy("Resources/CamoZeroDay_Makers_Mark_Transparent.svg")]
        ),
        .testTarget(
            name: "SquaredAwayCoreTests",
            dependencies: ["SquaredAwayCore"]
        ),
        // Adversarial safety tests written independently of the implementation.
        .testTarget(
            name: "SquaredAwayCoreSafetyTests",
            dependencies: ["SquaredAwayCore"],
            // Helpers run by scripts/test.sh and scripts/check.sh, not test sources.
            exclude: ["write_jail.py", "run_bounded.py", "run_app_model.sh"]
        ),
        // Security review tests (owner: the security reviewer).
        .testTarget(
            name: "SquaredAwaySecurityTests",
            dependencies: ["SquaredAwayCore"]
        ),
    ],
    // Swift 5 language mode for every target (the code is written and checked for it).
    swiftLanguageModes: [.v5]
)
