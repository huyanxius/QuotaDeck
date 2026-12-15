// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuotaDeckCorePkg",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "QuotaDeckCore", targets: ["QuotaDeckCore"]),
    ],
    targets: [
        .target(
            name: "QuotaDeckCore",
            path: ".",
            exclude: ["App", "Widget", "Tests", "Resources", "project.yml", "build", "Core/TelemetryCoordinator.swift", "Shared/DesignTokens.swift", "Shared/PixelLedDialView.swift"],
            sources: ["Shared/TelemetryModels.swift", "Shared/AppGroupStore.swift", "Core/PricingEngine.swift", "Core/HistoryFileCache.swift", "Core/AntigravityCollector.swift", "Core/CodexCollector.swift", "Core/ClaudeCollector.swift"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "QuotaDeckCoreTests",
            dependencies: ["QuotaDeckCore"],
            path: "Tests"
        ),
    ]
)
