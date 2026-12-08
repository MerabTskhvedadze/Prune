// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Prune",
    platforms: [
        // Targets macOS 15+ so the package compiles on both Xcode 16 and Xcode 26+,
        // while Apple Foundation Models (`SystemLanguageModel`) activates automatically
        // on macOS 26 (Tahoe) via `#if canImport(FoundationModels)` + `@available(macOS 26.0, *)`.
        .macOS(.v15)
    ],
    products: [
        .library(name: "PruneCore", targets: ["PruneCore"]),
        .library(name: "PruneEngine", targets: ["PruneEngine"]),
    ] + macOSProducts(),
    targets: [
        // MARK: - Cross-Platform Core (pure Swift, unit-testable on macOS & Linux)
        .target(
            name: "PruneCore",
            dependencies: [],
            path: "Sources/PruneCore"
        ),
        .target(
            name: "PruneEngine",
            dependencies: ["PruneCore"],
            path: "Sources/PruneEngine"
        ),
        .testTarget(
            name: "PruneCoreTests",
            dependencies: ["PruneCore", "PruneEngine"],
            path: "Tests/PruneCoreTests"
        ),
    ] + macOSTargets()
)

func macOSProducts() -> [Product] {
    #if os(macOS)
    return [
        .library(name: "PruneAccessibility", targets: ["PruneAccessibility"]),
        .library(name: "PruneUI", targets: ["PruneUI"]),
        .executable(name: "Prune", targets: ["Prune"]),
    ]
    #else
    return []
    #endif
}

func macOSTargets() -> [Target] {
    #if os(macOS)
    return [
        .target(
            name: "PruneAccessibility",
            dependencies: ["PruneCore"],
            path: "Sources/PruneAccessibility",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
            ]
        ),
        .target(
            name: "PruneUI",
            dependencies: ["PruneCore", "PruneEngine", "PruneAccessibility"],
            path: "Sources/PruneUI",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .executableTarget(
            name: "Prune",
            dependencies: ["PruneCore", "PruneEngine", "PruneAccessibility", "PruneUI"],
            path: "Sources/Prune",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
            ]
        ),
    ]
    #else
    return []
    #endif
}
