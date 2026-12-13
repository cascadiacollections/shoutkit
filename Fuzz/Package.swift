// swift-tools-version: 6.2

import PackageDescription

// Linux only. See README.md for why, and for how the targets below relate to
// the packages under ../Packages.

/// Coverage counters for libFuzzer, in every module the fuzzer should steer by.
let instrumented: SwiftSetting = .unsafeFlags(["-sanitize=fuzzer"])

/// A mirrored target builds files from ../Packages through symbolic links.
/// `LinuxSupport` is imported into each without an edit to the file, and
/// `-enable-testing` lets the fuzz targets reach `internal` declarations in an
/// optimised build, as the packages' own tests do in a debug one.
let mirrored: [SwiftSetting] = [
    instrumented,
    .unsafeFlags(["-enable-testing", "-Xfrontend", "-import-module", "-Xfrontend", "LinuxSupport"]),
]

func mirror(_ name: String, dependencies: [Target.Dependency] = []) -> Target {
    .target(name: name, dependencies: ["LinuxSupport"] + dependencies, swiftSettings: mirrored)
}

let package = Package(
    name: "Fuzz",
    targets: [
        // Stand-ins for what Linux lacks.
        .target(name: "LinuxSupport"),
        .target(name: "os"),
        .target(name: "OSLog", dependencies: ["os"]),
        .target(name: "AudioToolbox"),

        // The packages' own sources.
        mirror("AudioLevels"),
        mirror("RadioDirectory", dependencies: ["os", "OSLog"]),
        mirror("Playback", dependencies: ["AudioLevels", "RadioDirectory"]),
        mirror("PlaybackEngineAudioStreaming", dependencies: ["AudioToolbox"]),
        mirror("Persistence", dependencies: ["RadioDirectory"]),
        mirror("NowPlayingActivityCore"),
        mirror("DesignSystem", dependencies: ["os", "RadioDirectory"]),

        .executableTarget(
            name: "fuzz",
            dependencies: [
                "LinuxSupport",
                "AudioLevels",
                "DesignSystem",
                "NowPlayingActivityCore",
                "Persistence",
                "Playback",
                "PlaybackEngineAudioStreaming",
                "RadioDirectory",
            ],
            swiftSettings: [
                instrumented,
                .unsafeFlags(["-parse-as-library", "-Xfrontend", "-import-module", "-Xfrontend", "LinuxSupport"]),
            ],
            linkerSettings: [.unsafeFlags(["-sanitize=fuzzer"])],
        ),
    ],
)
