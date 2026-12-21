// swift-tools-version: 6.4

import PackageDescription

/// Release builds of this package optimize for size, not speed (DECISIONS.md,
/// 2026-11-07). A project-level `SWIFT_OPTIMIZATION_LEVEL` never reaches package
/// targets, so this is the only place it can be set. `unsafeFlags` is allowed
/// because the package is only ever consumed by path from this repository.
let optimizeForSize: SwiftSetting = .unsafeFlags(["-Osize"], .when(configuration: .release))

let package = Package(
    name: "RadioDirectory",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
        .watchOS(.v26),
        .macOS(.v13),
    ],
    products: [
        .library(name: "RadioDirectory", targets: ["RadioDirectory"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hmlongco/Factory.git", exact: "3.5.3"),
        .package(url: "https://github.com/pointfreeco/swift-clocks", exact: "1.1.1"),
        .package(url: "https://github.com/pointfreeco/swift-concurrency-extras", exact: "1.4.3"),
        // Test-only: `expectNoDifference` prints a structured diff when a
        // station model does not match. Not linked into the library.
        .package(url: "https://github.com/pointfreeco/swift-custom-dump", exact: "1.7.3"),
    ],
    targets: [
        .target(
            name: "RadioDirectory",
            dependencies: [
                .product(name: "FactoryKit", package: "Factory"),
            ],
            resources: [.process("Resources/Localizable.xcstrings")],
            swiftSettings: [optimizeForSize],
        ),
        .testTarget(
            name: "RadioDirectoryTests",
            dependencies: [
                "RadioDirectory",
                .product(name: "Clocks", package: "swift-clocks"),
                .product(name: "ConcurrencyExtras", package: "swift-concurrency-extras"),
                .product(name: "CustomDump", package: "swift-custom-dump"),
            ],
            // Real playlists, byte for byte as the browser extension and
            // shoutkit-android test them (CRLF and BOMs included).
            resources: [.copy("Fixtures/Playlists")],
        ),
    ],
)
