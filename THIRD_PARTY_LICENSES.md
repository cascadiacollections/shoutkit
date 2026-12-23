# Third-Party Licenses

Holmdel's runtime dependencies are listed here with their licenses. Every
entry must be GPL-3.0-compatible (MIT, Apache-2.0, BSD); GPL/LGPL/AGPL and
unlicensed code are not accepted. Dependencies are pinned to stable semver
releases — never branch references. When adding one, record it here and, since it ships in the binary,
add its license text to the in-app Licenses screen (`SettingsFeature`).

| Name | Version | License | Used in | URL |
| ---- | ------- | ------- | ------- | --- |
| Nuke | 13.2.3 (`exact: "13.2.3"`) | MIT | ArtworkPipelineNuke (app-side; registered into DesignSystem at launch, which does not depend on it) — `ImagePipeline` fetches, decodes, and caches station logos and Now Playing artwork (memory and disk) | <https://github.com/kean/Nuke> |
| Pow | 1.0.6 (`exact: "1.0.6"`) | MIT | PlayerFeature, BrowseFeature, SearchFeature, LibraryFeature, SettingsFeature — Pow glow change effects on listener-initiated confirmations (favorite added, sleep timer started, station added by URL, favorites imported). Not a dependency of DesignSystem or the other MIT packages | <https://github.com/EmergeTools/Pow> |
| SwiftUIShaders | 1.0.0 (`exact: "1.0.0"`) | MIT | PlayerFeature — gated `.bcsAurora` Metal shader on the Now Playing hero backdrop, driven by AudioLevels band data while playing. Not a dependency of DesignSystem, AudioLevels, or the other MIT packages | <https://github.com/krispuckett/SwiftUIShaders> |
| Vortex | 1.0.6 (`exact: "1.0.6"`) | MIT | PlayerFeature, BrowseFeature, SearchFeature, LibraryFeature — sub-second sparkle bursts on the same listener-initiated tap counters as Pow (favorite added, sleep timer started, station added by URL). Not a dependency of DesignSystem or the other MIT packages | <https://github.com/twostraws/Vortex> |
| PopupView | 5.0.11 (`exact: "5.0.11"`) | MIT | PlayerFeature, LibraryFeature, SettingsFeature — brief floating confirmation toasts for sleep timer started, station saved by URL, and favorites imported. Not a dependency of DesignSystem or the other MIT packages | <https://github.com/exyte/PopupView> |
| Factory | 3.5.3 (`exact: "3.5.3"` in every manifest) | MIT | RadioDirectory, Playback, PlaybackEngineAudioStreaming, Persistence, FeatureFlags, BrowseFeature, BrowseFeatureCore, SearchFeature, SearchFeatureCore — `Container`-based dependency injection | <https://github.com/hmlongco/Factory> |
| AudioStreaming | 1.5.0 plus [#156](https://github.com/dimitris-c/AudioStreaming/pull/156), [#170](https://github.com/dimitris-c/AudioStreaming/pull/170), [#169](https://github.com/dimitris-c/AudioStreaming/pull/169), [#174](https://github.com/dimitris-c/AudioStreaming/pull/174) (`revision: "9ee51418e8974da80361fb8db2a26f3eda8e0147"`, branch `shoutkit/1.5.0-plus-156-169-170-174`) | MIT | PlaybackEngineAudioStreaming — `AudioStreamingPlaybackEngine`, the `AVAudioEngine`-backed production playback engine (iOS, Mac Catalyst and tvOS). Its ICY metadata parsers and MIME-type table are also copied, adapted, into `PlaybackEngineAudioStreaming/Sources/…/Vendored/` with the upstream notice kept. The pin is a commit on the fork until upstream tags a release that contains those pull requests; the license text is upstream's MIT | <https://github.com/KevinTCoughlin/AudioStreaming> |
| libogg | 1.3.6 (binary target inside AudioStreaming, from dimitris-c/AudioXCFrameworks 1.0.0) | BSD (Xiph.org) | PlaybackEngineAudioStreaming — libogg, linked by AudioStreaming's Ogg Vorbis codec support | <https://github.com/dimitris-c/AudioXCFrameworks> |
| libvorbis | 1.3.7 (binary target inside AudioStreaming, from dimitris-c/AudioXCFrameworks 1.0.0) | BSD (Xiph.org) | PlaybackEngineAudioStreaming — libvorbis, linked by AudioStreaming's Ogg Vorbis codec support | <https://github.com/dimitris-c/AudioXCFrameworks> |

## Development-only tools

Not linked into the shipped binary; listed for completeness.

| Name | License | Used for | URL |
| ---- | ------- | -------- | --- |
| SwiftLint (pinned in CI, see `ci.yml`) | MIT | Linting, `--strict` in CI | <https://github.com/realm/SwiftLint> |
| SwiftFormat | MIT | Formatting (`.swiftformat`) | <https://github.com/nicklockwood/SwiftFormat> |
| swift-clocks 1.1.1 (`exact: "1.1.1"`, test targets only) | MIT | RadioDirectory and Playback tests — `TestClock` moves the discovery-cache TTL and playback timers without waiting on the wall clock. Not linked into the app | <https://github.com/pointfreeco/swift-clocks> |
| swift-concurrency-extras 1.4.3 (`exact: "1.4.3"` in RadioDirectory, Playback, and BrowseFeatureCore, test targets only; also transitive via swift-clocks) | MIT | RadioDirectory, Playback, and BrowseFeatureCore tests — `withMainSerialExecutor` runs the tests that depend on task ordering on one serial queue. Not linked into the app | <https://github.com/pointfreeco/swift-concurrency-extras> |
| swift-issue-reporting 2.1.2 (transitive via swift-clocks and swift-custom-dump, test-only) | MIT | Pulled in by swift-clocks and swift-custom-dump. Not linked into the app | <https://github.com/pointfreeco/swift-issue-reporting> |
| swift-custom-dump 1.7.3 (`exact: "1.7.3"` in RadioDirectory and Persistence, test targets only; also resolved by DesignSystem via swift-snapshot-testing, not linked there) | MIT | RadioDirectory and Persistence tests — `expectNoDifference` prints a structured diff when a station, a favorites backup, or a recents row does not match. Not linked into the app | <https://github.com/pointfreeco/swift-custom-dump> |
| swift-snapshot-testing 1.19.7 (`exact: "1.19.7"` in DesignSystem, test target only) | MIT | DesignSystemTests — image snapshots of `StationCard`, `StationRow`, and `StationArtworkView`. Not linked into the app | <https://github.com/pointfreeco/swift-snapshot-testing> |
| swift-syntax 604.0.0 (transitive via swift-snapshot-testing, test-only) | Apache-2.0 | Resolved because swift-snapshot-testing declares it for `InlineSnapshotTesting`. DesignSystemTests links only `SnapshotTesting`, which does not depend on swift-syntax. Not linked into the app | <https://github.com/swiftlang/swift-syntax> |
| Pulse | MIT | DebugSupport (app-side package) — `#if DEBUG`-only network inspection (`DebugNetworkInspection.swift`); never declared by the reusable packages, a dynamic framework that Release neither loads nor embeds (CI checks this), and attributed in the in-app Licenses screen of Debug builds since testers do receive it | <https://github.com/kean/Pulse> |
