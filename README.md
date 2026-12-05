<div align="center">

<img src="site/assets/app-icon-256.png" alt="ShoutKit app icon" width="112" height="112">

# ShoutKit

**Free, open-source internet radio for iPhone, iPad, Mac, Apple Watch and Apple TV.**<br>
No accounts, no ads, no tracking, no API keys.

[![CI](https://github.com/cascadiacollections/shoutkit/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/cascadiacollections/shoutkit/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/cascadiacollections/shoutkit/badge)](https://scorecard.dev/viewer/?uri=github.com/cascadiacollections/shoutkit)
![Platforms](https://img.shields.io/badge/platforms-iOS%20%7C%20iPadOS%20%7C%20Mac%20Catalyst%20%7C%20watchOS%20%7C%20tvOS%2026%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6%20strict%20concurrency-F05138?logo=swift&logoColor=white)
[![License: GPL-3.0 app, MIT packages](https://img.shields.io/badge/license-GPL--3.0%20app%20%C2%B7%20MIT%20packages-green)](#licensing)

[**Join the TestFlight beta**](https://testflight.apple.com/join/ZBSBTbRU) ·
[Website](https://cascadiacollections.github.io/shoutkit/) ·
[Privacy](https://cascadiacollections.github.io/shoutkit/privacy/) ·
[API docs](https://cascadiacollections.github.io/shoutkit/api/) ·
[Changelog](CHANGELOG.md) ·
[Android app](https://github.com/cascadiacollections/shoutkit-android)

<img src="site/assets/screens/listen.webp" alt="Listen Now: popular stations and genres" width="250">
<img src="site/assets/screens/now-playing.webp" alt="Now Playing with live track title, artwork and level meter" width="250">
<img src="site/assets/screens/search.webp" alt="Search by station name, genre, country and bitrate" width="250">

</div>

ShoutKit is a SwiftUI radio client with an Apple Music-style player. Stations come from
[Radio-Browser](https://www.radio-browser.info), a free community directory, so it works with
zero configuration. The app is built on this repo's MIT-licensed radio packages
(`Packages/`), which anyone can adopt.

> **Status:** public beta on [TestFlight](https://testflight.apple.com/join/ZBSBTbRU)
> (0.5.1). The first App Store release is being prepared; see
> [`docs/ROADMAP.md`](docs/ROADMAP.md).

## Features

**Find something to listen to**
- Tens of thousands of stations from Radio-Browser, with no key or sign-up
- Listen Now opens on the most-played stations in your region, or a genre you pick
- Search by name, or narrow by genre, country and bitrate
- Stations appear instantly at launch from a saved snapshot, then refresh

**Listen your way**
- A Liquid Glass mini-player above the tab bar and a full-screen Now Playing
- Live ICY track titles, album art, and a "View in Apple Music" link
- Lock Screen, Control Center and Dynamic Island controls; background playback
- Sleep timer, equalizer presets, a live level meter, and opt-in Spatial Audio
- Favorites, recently played stations and listening history, synced through your own iCloud

**Everywhere on your devices**

| Device | What you get |
|---|---|
| iPhone | The full app, a Quick Play Home Screen widget, Siri and Shortcuts ("Play KEXP on ShoutKit"), Spotlight, Handoff, `holmdel://` deep links |
| iPad | A sidebar instead of the tab bar, multi-column layouts, Split View and Stage Manager |
| Mac | The same app through Mac Catalyst |
| Apple Watch | Native playback, recents, and a one-tap "Play Last" complication |
| Apple TV | Favorites, Recent and Popular shelves built for the Siri Remote, station search, and live track titles (separate submission) |
| CarPlay | Built (`CPListTemplate` of favorites and recents over `CPNowPlayingTemplate`) but **not reachable**: Apple has not granted this team the restricted CarPlay audio entitlement (`DECISIONS.md`, 2026-09-06) |

## Privacy

ShoutKit collects nothing and tracks nothing. There are no analytics, no ads and no accounts,
and the privacy manifest (`PrivacyInfo.xcprivacy`) declares zero collected data types. This is
**all** the network traffic the app makes:

| Traffic | Sent to | What it carries | Can be turned off |
|---|---|---|---|
| Directory queries | [Radio-Browser](https://www.radio-browser.info) mirrors (or `api.shoutcast.com` with a SHOUTcast key) | Search terms, genre names, station lookups | — |
| Play reports | Radio-Browser `/json/url/{stationuuid}` | The station's public UUID and a generic `Holmdel/x.y` User-Agent, so the directory can rank popularity | Settings → Privacy |
| Streams and station artwork | The stations you play | Ordinary stream requests | — |
| Album-art lookups | Apple's iTunes Search API | The current track's artist and title | Settings → Privacy → Fetch Album Artwork |
| iCloud sync | Your own iCloud private database | Favorites, recents and listening history; the developer cannot read it | Settings → iCloud → Sync with iCloud (per device) |

Favorites, recents and history live in a SwiftData store on the device, next to a small snapshot
of the public station list. With iCloud sync off, none of it leaves the device.

## Build it

**Requirements**

- Xcode 27 with the iOS 27 SDK. The MediaSession path needs the iOS 27 SDK to compile, even
  though it only runs on iOS 27 devices.
- Swift 6 strict concurrency
- Deployment targets: iOS / iPadOS 26.0+, macOS 26.0+ (Mac Catalyst), watchOS 26.0+, tvOS 26.0+

Open `Holmdel.xcworkspace` and run the **Holmdel** scheme, or build from the command line. If
your active developer directory points at Command Line Tools, set `DEVELOPER_DIR`:

```sh
# iOS Simulator
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer xcodebuild -workspace Holmdel.xcworkspace -scheme Holmdel -destination 'generic/platform=iOS Simulator' build

# Mac Catalyst (or pick "My Mac (Mac Catalyst)" in Xcode)
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer xcodebuild -workspace Holmdel.xcworkspace -scheme Holmdel -destination 'platform=macOS,variant=Mac Catalyst' build
```

No keys or secrets are needed. [CONTRIBUTING.md](CONTRIBUTING.md) covers tests, localization,
the DCO sign-off and a local codesign workaround.

<details>
<summary><b>Why is everything called Holmdel?</b></summary>

**Holmdel** is the app's internal code name, which is why the workspace, targets, bundle id and
`holmdel://` scheme are spelled that way. The public name is ShoutKit
([TRADEMARK.md](TRADEMARK.md), `DECISIONS.md` 2026-11-20).

The code name is a nod to the Bell Labs site in Holmdel, New Jersey, where in 1964 Arno Penzias
and Robert Wilson used the Holmdel Horn Antenna to detect the cosmic microwave background:
proof of the Big Bang, and one of the most consequential radio signals ever received. Fitting
for an app whose whole job is picking up signals and letting you listen.

</details>

## Station discovery

`AppDependencies` defaults to `RadioBrowserDirectoryClient`, which talks to Radio-Browser's
DNS-load-balanced community mirrors (`all.api.radio-browser.info`, with named-mirror fallback).
Search, genres and popular stations all come from there. Per Radio-Browser etiquette the app
sends a descriptive User-Agent and reports plays of Radio-Browser stations (UUID ids) only.

Every directory is wrapped in `PreferredRadioDirectory`, so curated stations are always present
even when a source omits them; KEXP is bundled with its official 160K/64K AAC stream URLs.
`PreviewRadioDirectory` is for previews and tests only.

<details>
<summary><b>Caching: stations without the wait</b></summary>

`CachingRadioDirectory` caches discovery in two tiers. A 60-second in-memory window coalesces
the fetches issued around launch, and every successful fetch is also written to a small JSON
snapshot in Application Support. Landing surfaces paint that snapshot first, so launch shows
stations rather than a spinner. Within a six-hour stability window the snapshot *is* the answer:
no directory request, and the same list as last launch instead of a reshuffled ranking.
Pull-to-refresh and the four-hourly `BGAppRefreshTask` bypass the window and rewrite the
snapshot.

The live calls (`topStations`, `genres`) never serve the snapshot; it is reachable only through
the `DirectoryDiscoveryCaching` seam, so a surface always knows whether it shows live or saved
content. When the directory can't be reached, saved stations stay on screen with a note; the
error state is reserved for having nothing to show. Snapshots are scoped by directory source and
region, so travelling or changing the device region refetches. Search results and per-genre
lists are user-driven and deliberately not persisted.

</details>

<details>
<summary><b>Optional: use the SHOUTcast directory instead</b></summary>

Supply a SHOUTcast developer key. The app reads `SHOUTCAST_DEV_KEY` from build settings into
`Info.plist`; never hard-code it.

1. Copy `HolmdelApp/Config/Secrets.xcconfig.template` to `HolmdelApp/Config/Secrets.xcconfig`
   (ignored by Git).
2. Set:

   ```xcconfig
   SHOUTCAST_DEV_KEY = your_key_here
   ```

With a key present, `AppDependencies` creates `ShoutcastDirectoryClient`, which fetches genre,
top and search data from `api.shoutcast.com/legacy/...` and resolves streams through
`yp.shoutcast.com/sbin/tunein-station.pls`.

</details>

## Architecture

The app targets in `HolmdelApp` are thin. The shared iPhone/iPad/Mac app wires everything in
`AppDependencies.bootstrap()` (shared by the scene and App Intents) and provides the three-tab
shell (Listen Now · Search · Favorites), the persistent mini-player, and `PlayStationIntent`,
whose station entity resolves from favorites, recents, curated stations and live search. The
watch app carries its own minimal service graph for native playback.

Everything else is local Swift packages:

| Package | License | Role |
|---|---|---|
| `RadioDirectory` | MIT | Domain models, the `RadioDirectoryProviding` boundary, the Radio-Browser JSON client (default), the SHOUTcast XML client (key-gated), curated and bundled directories |
| `Playback` | MIT | `PlaybackController` (app-wide observable state), the `RadioPlaybackEngine` seam, ICY metadata parsing, the sleep timer, and a `NowPlayingPresenting` bridge to `MPNowPlayingInfoCenter` (iOS 26) or `NowPlaying`/`MediaSession` (iOS 27), chosen at runtime. Ships no engine, so no codec dependency |
| `PlaybackEngineAudioStreaming` | MIT | The production engine, AVAudioEngine-backed via [AudioStreaming](https://github.com/dimitris-c/AudioStreaming): audio-session ownership (interruptions, route changes, media-services reset) and the equalizer. iOS, Mac Catalyst and tvOS only, since its ogg/vorbis xcframeworks have no watchOS slice; the watch app uses its own `AVPlayer` engine |
| `Persistence` | MIT | SwiftData models and `LibraryStore` for favorites and recents |
| `DesignSystem` | MIT | Liquid Glass-aware station rows, cards, carousel, artwork and playing indicator, plus design tokens, with Reduce Transparency and Increase Contrast fallbacks |
| `AudioLevels` | MIT | Live per-band levels: a spectrum analyzer, the `AudioTapPlugin` protocol, and the `AudioLevelsUI` meter. Specified with golden vectors in [`docs/audio-levels-spec.md`](docs/audio-levels-spec.md), which the Android client implements too |
| `ImageIODownsample` | MIT | ImageIO downsampling shared by artwork and widget staging, so decoded images never exceed the pixels their surface needs |
| `FeatureFlags` | MIT | Feature flags with internal, beta and released stages, and per-flag overrides stored in UserDefaults |
| `ArtworkPipelineNuke` | GPL-3.0 | The artwork cache: a [Nuke](https://github.com/kean/Nuke) `ImagePipeline` registered with `DesignSystem`'s `ArtworkImageSource` at launch, so `DesignSystem` stays free of Nuke |
| `LiveActivity` | GPL-3.0 | App Group stores and `NowPlayingWidgetCoordinator` behind the Quick Play widget, including downsampled artwork staging. The name predates the Live Activity's removal |
| `Features/*` | GPL-3.0 | One package per surface: Browse, Search, Player, Library, Settings |
| `*FeatureCore` | GPL-3.0 | The platform-free half of each surface (view models and decision rules), split out because `DesignSystem` is iOS-only and so the feature packages can't run under `swift test`. Their tests live here |
| `DebugSupport` | GPL-3.0 | `#if DEBUG`-only [Pulse](https://github.com/kean/Pulse) network inspection, compiled out of Release |

Dependencies are wired through [Factory](https://github.com/hmlongco/Factory), so tests and
previews substitute fakes without touching production call sites. View state lives in
`@Observable` `@MainActor` models; networking, playback and persistence stay behind protocol or
actor boundaries. The app uses SwiftUI, Observation, SwiftData and async/await throughout. The
full dependency list is in [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).

<details>
<summary><b>Capabilities and entitlements</b></summary>

- `UIBackgroundModes = audio` for streaming playback.
- The `HolmdelWidgets` extension provides the Quick Play widget (small and medium), kept in step
  with playback by `NowPlayingWidgetCoordinator`.
- App Intents play in the background without foregrounding the app. `StationEntity` conforms to
  `IndexedEntity`, so favorited, curated and recently played stations land in Spotlight's
  semantic index and Siri can resolve "play ⟨station⟩" from a previous session.
- `holmdel://station?...` deep links open a station; an `NSUserActivity` for the current
  station lets Handoff resume it on another device.
- The watch app ships embedded in the phone app's bundle. The Apple TV app (`HolmdelTVApp`) is a
  separate submission with its own bundle id.
- `com.apple.developer.carplay-audio` is a restricted, per-team entitlement. It has not been
  granted, and declaring it broke signing (`DECISIONS.md`, 2026-09-06).

</details>

## Testing

Twelve package suites run on the Mac host with `swift test`, one package at a time:
`RadioDirectory`, `Playback`, `Persistence`, `FeatureFlags`, `ImageIODownsample`, `AudioLevels`,
`ArtworkPipelineNuke`, and the five `*FeatureCore` packages. iOS-only playback types are
`canImport(UIKit)`-gated, so the controller tests run against fakes anywhere. `DesignSystem`,
`PlaybackEngineAudioStreaming`, `LiveActivity`, and the app and UI tests run on the simulator
through `HolmdelApp/Holmdel.xctestplan`.

## Project docs

| Question | Where |
|---|---|
| What shipped, in user terms? | [`CHANGELOG.md`](CHANGELOG.md) |
| What's next, and what's blocked? | [`docs/ROADMAP.md`](docs/ROADMAP.md), release plans in [`docs/releases/`](docs/releases/) |
| Why is it built this way? | [`DECISIONS.md`](DECISIONS.md) |
| How do I build, test, localize and sign off? | [`CONTRIBUTING.md`](CONTRIBUTING.md) |
| How is a release cut? | [`docs/RELEASING.md`](docs/RELEASING.md), [`docs/TESTFLIGHT.md`](docs/TESTFLIGHT.md) |
| How do I report a vulnerability? | [`SECURITY.md`](SECURITY.md) |

## Licensing

| Component | License |
|---|---|
| App target (`HolmdelApp`, incl. `DebugSupport` and `ArtworkPipelineNuke`), feature packages (`Packages/Features/*` and their `*FeatureCore` counterparts), `Packages/LiveActivity` | [GPL-3.0](LICENSE), with an [app store permission](LICENSE-EXCEPTION.md) |
| `RadioDirectory`, `Playback`, `PlaybackEngineAudioStreaming`, `Persistence`, `DesignSystem`, `FeatureFlags`, `ImageIODownsample`, `AudioLevels` | [MIT](Packages/RadioDirectory/LICENSE) (per-package `LICENSE` files) |

The reusable packages are MIT so they can be adopted anywhere; the app is GPL-3.0 so distributed
forks stay open source. API reference for the MIT packages is at
[cascadiacollections.github.io/shoutkit/api](https://cascadiacollections.github.io/shoutkit/api/).

- **Adding a package:** a per-package `LICENSE` file makes it MIT, and it must then stay
  adoptable, with no app-specific or heavyweight dependencies. Everything else inherits GPL-3.0
  from the root `LICENSE`.
- **Enforced in CI:** the `license-boundary` job in `.github/workflows/ci.yml` fails if an MIT
  package depends on a GPL-3.0 one. `ImageIODownsample` is MIT for exactly this reason:
  `Playback` and `DesignSystem` both link it.
- **App Store permission:** the GPL-3.0 parts carry an additional permission under section 7
  ([`LICENSE-EXCEPTION.md`](LICENSE-EXCEPTION.md)) that allows App Store distribution as long as
  the source stays available under GPL-3.0. Without it, GPL-3.0's "no further restrictions"
  clause conflicts with App Store usage rules for any contributor's code.
- **Name and branding:** the ShoutKit name and branding are not covered by the code licenses;
  see [TRADEMARK.md](TRADEMARK.md).

Contributions require a DCO sign-off; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Support the project

ShoutKit is free software built in the open, and the app has no paywalls: everything works
whether or not you donate. If it's useful to you, the Sponsor button
([`.github/FUNDING.yml`](.github/FUNDING.yml)) supports development.
