# Third-Party Licenses

Holmdel's runtime dependencies are listed here with their licenses. Every
entry must be GPL-3.0-compatible (MIT, Apache-2.0, BSD); GPL/LGPL/AGPL and
unlicensed code are not accepted. Dependencies are pinned to stable semver
releases — never branch references — except AudioStreaming, which is pinned to
a commit on `main` until the fixes below that commit are tagged (DECISIONS.md,
2026-12-01). When adding one, record it here and, since it ships in the binary,
add its license text to the in-app Licenses screen (`SettingsFeature`).

| Name | Version | License | Used in | URL |
| ---- | ------- | ------- | ------- | --- |
| Nuke | 13.2.3 (`exact: "13.2.3"`) | MIT | ArtworkPipelineNuke (app-side; registered into DesignSystem at launch, which does not depend on it) — `ImagePipeline` fetches, decodes, and caches station logos and Now Playing artwork (memory and disk) | <https://github.com/kean/Nuke> |
| Factory | 3.5.3 (`exact: "3.5.3"` in every manifest) | MIT | RadioDirectory, Playback, PlaybackEngineAudioStreaming, Persistence, FeatureFlags, BrowseFeature, BrowseFeatureCore, SearchFeature, SearchFeatureCore — `Container`-based dependency injection | <https://github.com/hmlongco/Factory> |
| AudioStreaming | `f514c49e` (revision pin on fork `KevinTCoughlin/AudioStreaming`: upstream `c5ce6c5a` plus upstream PR 158 until it ships; latest tag is still 1.4.5; DECISIONS.md 2026-11-29) | MIT | PlaybackEngineAudioStreaming — `AudioStreamingPlaybackEngine`, the `AVAudioEngine`-backed production playback engine (iOS and tvOS). Its ICY metadata parsers and MIME-type table are also copied, adapted, into `PlaybackEngineAudioStreaming/Sources/…/Vendored/` with the upstream notice kept | <https://github.com/dimitris-c/AudioStreaming> |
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
| swift-issue-reporting 2.1.2 (transitive via swift-clocks, test-only) | MIT | Pulled in by swift-clocks. Not linked into the app | <https://github.com/pointfreeco/swift-issue-reporting> |
| Pulse | MIT | DebugSupport (app-side package) — `#if DEBUG`-only network inspection (`DebugNetworkInspection.swift`); never declared by the reusable packages, a dynamic framework that Release neither loads nor embeds (CI checks this), and attributed in the in-app Licenses screen of Debug builds since testers do receive it | <https://github.com/kean/Pulse> |
