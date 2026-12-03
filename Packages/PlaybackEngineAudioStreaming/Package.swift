// swift-tools-version: 6.4

import PackageDescription

/// Release builds of this package optimize for size, not speed (DECISIONS.md,
/// 2026-11-07). A project-level `SWIFT_OPTIMIZATION_LEVEL` never reaches package
/// targets, so this is the only place it can be set. `unsafeFlags` is allowed
/// because the package is only ever consumed by path from this repository.
let optimizeForSize: SwiftSetting = .unsafeFlags(["-Osize"], .when(configuration: .release))

/// The AudioStreaming-backed `RadioPlaybackEngine`, split out of `Playback` so
/// that package carries no codec dependency (see #122).
///
/// AudioStreaming pulls two remote `binaryTarget` packages — the ogg and vorbis
/// xcframeworks — and SwiftPM enumerates binary artifacts with no platform
/// filtering, so a `condition: .when(platforms: [.iOS])` on the target dependency
/// stopped them being *linked* on the mac host but never stopped them being
/// *fetched* (DECISIONS.md 2026-08-05). Every `swift test` in `Packages/Playback`
/// downloaded ~5.6 MB of codec zips for a suite that links neither, and any
/// external adopter of the MIT-licensed `Playback` inherited the whole C codec
/// stack.
///
/// Expressing the boundary as a separate package the *app target alone links* is
/// what fixes both, and it is harder to undo by accident than a target-dependency
/// condition. Same shape as `Packages/DebugSupport`, which keeps Pulse out of the
/// reusable packages.
///
/// The platform list is load-bearing, not stylistic (#123), and the omission of
/// `.watchOS` is the load-bearing part. The ogg and vorbis xcframeworks ship no
/// watchOS slice, so adding `.watchOS` here — or letting the watch app link this
/// product — breaks the watch build at link time with an error that names a
/// missing architecture rather than the real cause. The watch supplies its own
/// `AVPlayer`-backed `WatchRadioPlaybackEngine` and must keep doing so.
///
/// `.tvOS` is here because the whole chain genuinely supports it, checked against
/// the pinned AudioStreaming commit rather than taken from the manifests: both
/// xcframeworks carry real `tvos-arm64` and `tvos-arm64_x86_64-simulator` slices,
/// and AudioStreaming still declares `.tvOS(.v16)`. That is the difference from
/// watchOS — those xcframeworks still have no watchOS slice — and it is why
/// `ShoutKitTVApp` can link this product and drop its own AVPlayer engine
/// (DECISIONS.md 2026-08-12, rechecked 2026-12-01).
let package = Package(
    name: "PlaybackEngineAudioStreaming",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
    ],
    products: [
        .library(name: "PlaybackEngineAudioStreaming", targets: ["PlaybackEngineAudioStreaming"]),
    ],
    dependencies: [
        .package(path: "../AudioLevels"),
        .package(path: "../Playback"),
        // Declared, not inherited through Playback: `registerProductionPlaybackEngine()`
        // imports FactoryKit directly to register over the container's stub
        // default, and a target may only import modules its own manifest names.
        // Kept `exact` at the same version as every other manifest — the
        // dependabot `factory` group spans all of them for that reason, and this
        // directory is in its list.
        .package(url: "https://github.com/hmlongco/Factory.git", exact: "3.5.3"),
        // Upstream main `c5ce6c5a` (the fixes past 1.4.5, DECISIONS.md 2026-12-01)
        // plus upstream PR 158 (AirPlay output on Mac Catalyst) and our follow-up on
        // it, from KevinTCoughlin/AudioStreaming branch
        // `shoutkit/sample-buffer-output-c5ce6c5`. Back to upstream once PR 158 ships
        // (DECISIONS.md 2026-11-29).
        .package(
            url: "https://github.com/KevinTCoughlin/AudioStreaming.git",
            revision: "f514c49eef400bc9f82f5342881895b262843bde",
        ),
    ],
    targets: [
        .target(
            name: "PlaybackEngineAudioStreaming",
            dependencies: [
                "AudioLevels",
                "Playback",
                .product(name: "FactoryKit", package: "Factory"),
                .product(name: "AudioStreaming", package: "AudioStreaming"),
            ],
            swiftSettings: [optimizeForSize],
        ),
        // iOS/tvOS-only like the package, so it runs in the simulator through
        // HolmdelApp/Holmdel.xctestplan, not under `swift test`.
        .testTarget(
            name: "PlaybackEngineAudioStreamingTests",
            dependencies: [
                "PlaybackEngineAudioStreaming",
                .product(name: "AudioStreaming", package: "AudioStreaming"),
            ],
        ),
    ],
)
