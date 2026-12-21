// swift-tools-version: 6.4

import PackageDescription

/// Release builds of this package optimize for size, not speed (DECISIONS.md,
/// 2026-11-07). A project-level `SWIFT_OPTIMIZATION_LEVEL` never reaches package
/// targets, so this is the only place it can be set. `unsafeFlags` is allowed
/// because the package is only ever consumed by path from this repository.
let optimizeForSize: SwiftSetting = .unsafeFlags(["-Osize"], .when(configuration: .release))

let package = Package(
    name: "Persistence",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
        .watchOS(.v26),
        // Declared so the pure-SwiftData test suite can run on the mac host
        // (`swift test`); the app product itself remains iOS-only. Pinned to
        // v26 because DiagnosticsService uses the Observation `Observations`
        // async sequence, which is macOS 26+.
        .macOS(.v26),
    ],
    products: [
        .library(name: "Persistence", targets: ["Persistence"]),
    ],
    dependencies: [
        .package(path: "../RadioDirectory"),
        .package(path: "../FeatureFlags"),
        // exact, matching every other manifest that depends on Factory: a public
        // `extension Container` is public API surface, so a version drift here
        // is a resolution failure for an adopter on a different Factory version,
        // not a routine bump. The dependabot `factory` group spans all of them.
        .package(url: "https://github.com/hmlongco/Factory.git", exact: "3.5.3"),
        // Test-only: `expectNoDifference` for favorites and recents comparisons.
        // Not linked into the library.
        .package(url: "https://github.com/pointfreeco/swift-custom-dump", exact: "1.7.3"),
    ],
    targets: [
        .target(
            name: "Persistence",
            dependencies: [
                "RadioDirectory",
                "FeatureFlags",
                .product(name: "FactoryKit", package: "Factory"),
            ],
            swiftSettings: [optimizeForSize],
        ),
        .testTarget(
            name: "PersistenceTests",
            dependencies: [
                "Persistence",
                .product(name: "CustomDump", package: "swift-custom-dump"),
            ],
        ),
    ],
)
