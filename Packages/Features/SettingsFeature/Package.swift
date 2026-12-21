// swift-tools-version: 6.4

import PackageDescription

/// Release builds of this package optimize for size, not speed (DECISIONS.md,
/// 2026-11-07). A project-level `SWIFT_OPTIMIZATION_LEVEL` never reaches package
/// targets, so this is the only place it can be set. `unsafeFlags` is allowed
/// because the package is only ever consumed by path from this repository.
let optimizeForSize: SwiftSetting = .unsafeFlags(["-Osize"], .when(configuration: .release))

let package = Package(
    name: "SettingsFeature",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
    ],
    products: [
        .library(name: "SettingsFeature", targets: ["SettingsFeature"]),
    ],
    dependencies: [
        .package(path: "../../DesignSystem"),
        .package(path: "../../SettingsFeatureCore"),
        .package(path: "../../Persistence"),
        .package(path: "../../FeatureFlags"),
        .package(path: "../../Playback"),
        .package(url: "https://github.com/EmergeTools/Pow.git", exact: "1.0.6"),
        .package(url: "https://github.com/exyte/PopupView.git", exact: "5.0.11"),
    ],
    targets: [
        .target(
            name: "SettingsFeature",
            dependencies: [
                "DesignSystem",
                "SettingsFeatureCore",
                "Persistence",
                "FeatureFlags",
                "Playback",
                .product(name: "PopupView", package: "PopupView"),
                .product(name: "Pow", package: "Pow"),
            ],
            resources: [
                .copy("Resources/audiostreaming-mit.txt"),
                .copy("Resources/factory-mit.txt"),
                .copy("Resources/gpl-3.0.txt"),
                .copy("Resources/mit.txt"),
                .copy("Resources/nuke-mit.txt"),
                .copy("Resources/ogg-bsd.txt"),
                .copy("Resources/popupview-mit.txt"),
                .copy("Resources/pow-mit.txt"),
                .copy("Resources/pulse-mit.txt"),
                .copy("Resources/swiftuishaders-mit.txt"),
                .copy("Resources/vortex-mit.txt"),
                .copy("Resources/vorbis-bsd.txt"),
                .process("Resources/Localizable.xcstrings"),
            ],
            swiftSettings: [optimizeForSize, .defaultIsolation(MainActor.self)],
        ),
    ],
)
