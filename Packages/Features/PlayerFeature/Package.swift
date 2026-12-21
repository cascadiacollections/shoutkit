// swift-tools-version: 6.4

import PackageDescription

/// Release builds of this package optimize for size, not speed (DECISIONS.md,
/// 2026-11-07). A project-level `SWIFT_OPTIMIZATION_LEVEL` never reaches package
/// targets, so this is the only place it can be set. `unsafeFlags` is allowed
/// because the package is only ever consumed by path from this repository.
let optimizeForSize: SwiftSetting = .unsafeFlags(["-Osize"], .when(configuration: .release))

let package = Package(
    name: "PlayerFeature",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
    ],
    products: [
        .library(name: "PlayerFeature", targets: ["PlayerFeature"]),
    ],
    dependencies: [
        .package(path: "../../AudioLevels"),
        .package(path: "../../DesignSystem"),
        .package(path: "../../Playback"),
        .package(path: "../../Persistence"),
        .package(path: "../../PlayerFeatureCore"),
        .package(path: "../../RadioDirectory"),
        .package(url: "https://github.com/EmergeTools/Pow.git", exact: "1.0.6"),
        .package(url: "https://github.com/exyte/PopupView.git", exact: "5.0.11"),
        .package(url: "https://github.com/krispuckett/SwiftUIShaders.git", exact: "1.0.0"),
        .package(url: "https://github.com/twostraws/Vortex.git", exact: "1.0.6"),
    ],
    targets: [
        .target(
            name: "PlayerFeature",
            dependencies: [
                .product(name: "AudioLevels", package: "AudioLevels"),
                .product(name: "AudioLevelsUI", package: "AudioLevels"),
                "DesignSystem",
                "Playback",
                "Persistence",
                "PlayerFeatureCore",
                .product(name: "PopupView", package: "PopupView"),
                .product(name: "Pow", package: "Pow"),
                "RadioDirectory",
                .product(name: "SwiftUIShaders", package: "SwiftUIShaders"),
                .product(name: "Vortex", package: "Vortex"),
            ],
            resources: [.process("Resources/Localizable.xcstrings")],
            swiftSettings: [optimizeForSize, .defaultIsolation(MainActor.self)],
        ),
    ],
)
