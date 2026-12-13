# Contributing to Holmdel

Thanks for your interest! Holmdel is a native iOS SwiftUI internet-radio client built in the
open, supporting iOS 26 and newer, built on ShoutKit — this repo's MIT-licensed radio SDK
(`Packages/`). This document covers everything you need to build, test, and land a change.

## Building

Requirements: Xcode 27 with the iOS 27 SDK. Note this is a *build* requirement, not the
deployment floor: the manifests are `swift-tools-version: 6.4` and the MediaSession
now-playing path needs the iOS 27 SDK to compile, so an earlier Xcode can't open or build the
project. The app itself ships a deployment floor of **iOS 26.0** and runs there — see
`DECISIONS.md`. If a standalone Swift installation shadows Xcode in your shell, use
`/usr/bin/xcrun swift` for package commands to select Xcode's bundled compiler.

```sh
xcodebuild -workspace Holmdel.xcworkspace -scheme Holmdel \
  -destination 'generic/platform=iOS Simulator' build
```

No API key or account is needed — station discovery defaults to the keyless
[Radio-Browser](https://www.radio-browser.info) community directory. (An optional SHOUTcast key
can be supplied via `HolmdelApp/Config/Secrets.xcconfig`; see the README.)

## Running tests

These package suites run on the mac host — the same set CI's `host-tests` job runs:

```sh
for pkg in RadioDirectory Playback Persistence ImageIODownsample FeatureFlags \
           ArtworkPipelineNuke BrowseFeatureCore SearchFeatureCore PlayerFeatureCore \
           LibraryFeatureCore SettingsFeatureCore; do
  (cd "Packages/$pkg" && swift test)
done
```

(Every suite is Swift Testing. `swift test` also runs an empty legacy XCTest pass; CI used to skip
it with `--disable-xctest` because an Xcode 27 beta's xctest agent segfaulted there. That is fixed
in GA Xcode 27, so the flag is gone; if the crash comes back with a new beta, it is the first thing
to try. See the note in `.github/workflows/ci.yml`.)

The iOS-only production types (`AudioStreamingPlaybackEngine`, `NowPlayingCenter`) are gated behind
`#if canImport(UIKit)`, so the Playback controller/state-machine tests execute against fakes on
any platform; the gated types compile as part of the app build.

The remaining suites — `HolmdelTests` plus the iOS-only packages `DesignSystemTests` and
`NowPlayingActivityCoreTests` — can't build for the mac host at all, so they run on a simulator
through the `Holmdel.xctestplan` test plan. That's what CI's `build` job runs, and it's the only
place those three execute:

```sh
# Pick any installed iPhone simulator — `xcrun simctl list devices available`
# shows what you have; the model doesn't matter.
xcodebuild -workspace Holmdel.xcworkspace -scheme Holmdel \
  -destination "platform=iOS Simulator,name=$(xcrun simctl list devices available \
    | grep -o 'iPhone [^(]*' | head -1 | sed 's/ *$//')" test
```

Don't hardcode a device name in scripts: the set of installed simulators differs between machines
and shifts between Xcode releases, and a stale `name=iPhone NN` fails the whole invocation with an
unhelpful "unable to find a device" error. CI resolves one by UDID for the same reason. The test
plan also re-runs RadioDirectory/Playback/Persistence, so the host loop above is the fast local
check and this is the complete one.

If `swift test` fails at the `CodeSign` step with "resource fork, Finder information, or similar
detritus not allowed", your build wrote provenance extended attributes onto the test bundle
(seen on some macOS betas). Workaround:

```sh
BUNDLE=.build/out/Products/Debug/<TargetName>Tests.xctest
xattr -cr "$BUNDLE"
codesign --force --sign - --timestamp=none --generate-entitlement-der "$BUNDLE"
swift test --skip-build
```

### Fuzz targets

`Fuzz/` holds libFuzzer targets for the parsers and stores that read outside input. They build on
Linux only, from the same source files as the packages, and CI replays their committed inputs on
every pull request (`fuzz-replay`). You do not need them for a normal change. You do when:

- **`fuzz-replay` fails to build.** A file the targets compile has started using something that
  is not available on Linux. `Fuzz/README.md` ("When a change to a package breaks this build")
  has the two ways out.
- **You change a parser.** Run its target for a few minutes before pushing:
  `cd Fuzz && ./fuzz.sh run playlist 300`, in the Swift container on a Mac.
- **A nightly `Fuzz` run fails.** The failing input is in the run's `fuzz-failures` artifact.
  Fix the bug, add the input to `Fuzz/Corpus/<target>/`, and add a test to the package's own
  suite, which is the one that runs on Apple platforms.

## Project conventions

- **Swift 6 strict concurrency is non-negotiable** — all packages build with
  `SWIFT_STRICT_CONCURRENCY = complete`. Framework-boundary escape hatches
  (`nonisolated(unsafe)`, `MainActor.assumeIsolated`) must be narrow and carry a comment
  explaining why they're safe. UI packages (`DesignSystem`, `Features/*`) additionally set
  `.defaultIsolation(MainActor.self)` — don't re-annotate `@MainActor` there; infra packages
  (`RadioDirectory`, `Playback`, `Persistence`) keep explicit isolation by design. Prefer
  `isolated deinit` over `nonisolated(unsafe)` state when cleanup needs actor-isolated
  resources.
- **Dependency direction**: `Features/*` → (`Playback`, `Persistence`, `DesignSystem`) →
  `RadioDirectory`. `DesignSystem` stays presentational. `Playback` never imports persistence or
  UI-feature code — cross-cutting effects are wired via hooks in `AppDependencies.bootstrap()`.
- **Dependency injection everywhere**: services take their collaborators via initializers with
  production defaults (`PlaybackController(directory:output:nowPlayingCenter:)`), so tests inject
  fakes. New service seams should follow this pattern.
- **Record significant decisions in `DECISIONS.md`** — a dated entry explaining *why*, not just
  what. Read it before proposing architectural changes; it's the project's memory.
- **Style** is enforced by the checked-in `.swiftformat` and `.swiftlint.yml`. CI runs
  SwiftLint **0.65.1** with `--strict` (warnings fail the build), pinned in `.github/workflows/ci.yml`;
  install that version locally (e.g. `mise use swiftlint@0.65.1`) so your results match CI. CI also
  runs blocking `swiftformat --lint` with **SwiftFormat 0.64.5** (pinned by
  `.github/scripts/install-swiftformat.sh`) — run `swiftformat HolmdelApp Packages` locally before
  pushing. Without a local toolchain, run the **Reformat** workflow
  (`.github/workflows/format.yml`) from the Actions tab instead; it runs the same command on a
  macOS runner and can push the result to your branch.
- **Formatting-only commits belong in `.git-blame-ignore-revs`.** A whole-tree reformat would
  otherwise sit on top of every line it touched in `git blame`. GitHub honors the file
  automatically; locally, run `git config blame.ignoreRevsFile .git-blame-ignore-revs` once.
  Only pure reformats go in it — a listed commit becomes invisible to blame, so anything that
  changed behavior must stay out.
- Directory errors are typed (`throws(RadioDirectoryError)`); user-facing failures should carry
  the error, not a bare `String`.

## Building without the iCloud capability

The phone, watch and TV apps sync through CloudKit, and their entitlements files name the
project's iCloud container. A free Apple developer account cannot sign for CloudKit, and a paid
one cannot sign for a container it does not own. To run on a device from a fork, do both of
these, in each app target you build:

1. Delete the three iCloud keys and `aps-environment` from the target's `.entitlements` file
   (or point the container at one you own, in the entitlements file and in
   `cloudKitContainerIdentifier`; CI checks that the two agree).
2. Set `ShoutKitCodeSigningAllowed` to `NO` in the target's `Info.plist`.

Step 2 is not optional. A process that asks CloudKit for a container without holding the
entitlement is killed at launch, not handed an error. Simulator builds made with
`CODE_SIGNING_ALLOWED=NO`, as CI makes them, set the key to `NO` by themselves.

## Changing a SwiftData model

The library store (`FavoriteStation`, `RecentStation`, `RecentlyHeardTrack`) is opened with a
versioned schema and a migration plan, both in
`Packages/Persistence/Sources/Persistence/ShoutKitSchema.swift`. Adding, removing, renaming or
retyping a stored property changes the shape of the store, so it needs a new version first:

1. Freeze the old shape. Copy the model classes as they are today into the newest
   `ShoutKitSchemaV<n>` enum as nested `@Model` classes, and point its `models` at those copies.
2. Add `ShoutKitSchemaV<n+1>` listing the live classes, and append it to
   `ShoutKitMigrationPlan.schemas`.
3. Add a `MigrationStage` from the old version to the new one: `.lightweight` for an added
   property with a default, `.custom` when rows have to be rewritten.
4. Point `ShoutKitModelContainer.schema` at the new version.
5. Make the change to the live classes, and pin the new shape in `ShoutKitSchemaTests`.

`ShoutKitSchemaTests` fails when a model changes without these steps. The diagnostics store is
separate and unversioned; its rows are disposable.

## Localization / String Catalogs

Every package/target with user-facing strings has its own `Localizable.xcstrings` (app, widget,
`DesignSystem`, `RadioDirectory`, and the four feature packages). Most SwiftUI string literals
(`Text`, `Button`, `Label`, `.accessibilityLabel`, etc.) need no special handling — they take
`LocalizedStringKey` and are catalog-extractable automatically. The exceptions are plain-`String`
APIs (e.g. `LocalizedError.errorDescription`), which must be wrapped explicitly:

```swift
String(localized: "Your message.", bundle: .module)
```

`bundle: .module` is required in every package target — without it, lookup falls back to
`Bundle.main` and silently misses that package's catalog.

**A plain `xcodebuild build` does not sync newly-added string literals into the checked-in
`.xcstrings` files** — that catalog-sync behavior only happens inside the Xcode IDE. After adding
new localizable strings, resync every catalog from the command line with the export/import
round-trip:

```sh
xcodebuild -exportLocalizations -project HolmdelApp/Holmdel.xcodeproj \
  -localizationPath /tmp/holmdel_locexport -exportLanguage en
xcodebuild -importLocalizations -project HolmdelApp/Holmdel.xcodeproj \
  -localizationPath /tmp/holmdel_locexport/en.xcloc
rm -rf /tmp/holmdel_locexport
```

Then diff the affected `Localizable.xcstrings` files before committing.

## Developer Certificate of Origin (DCO)

Contributions must be signed off:

```sh
git commit -s
```

This adds a `Signed-off-by:` trailer certifying the [Developer Certificate of
Origin](https://developercertificate.org) — that you wrote the change or otherwise have the right
to submit it under the project's licenses. This keeps the project's copyright provenance clean
(which is what makes dual licensing, app-store distribution, and future relicensing possible)
without a heavyweight CLA.

By contributing, you agree your changes are licensed under the license of the component they
touch: GPL-3.0 for the app and feature packages, MIT for `RadioDirectory`, `Playback`,
`PlaybackEngineAudioStreaming`, `Persistence`, `DesignSystem`, `FeatureFlags`, and
`ImageIODownsample` (see the Licensing table in the README — the authoritative rule is that a
package with its own `LICENSE` file is MIT, and CI enforces that those never depend on a
GPL-3.0 package).

GPL-3.0 contributions include the section 7 [app store permission](LICENSE-EXCEPTION.md). That's
what lets the App Store build of Holmdel, and any fork's store build, ship your change, as long
as the source stays available under GPL-3.0.

## Pull requests

- Keep PRs focused; separate refactors from behavior changes.
- Add or update tests for anything testable — especially playback state transitions and
  directory parsing/caching.
- CI must pass: app build, host test suites, and lint.
- The Holmdel name and icon are trademark-reserved (see `TRADEMARK.md`) — forks are welcome and
  must rebrand; contributions here need no special permission.

## Releasing

1. Move the relevant `CHANGELOG.md` entries out of `## [Unreleased]` into a new
   `## [X.Y.Z] — <date>` section.
2. Merge that to `main`, then push a `vX.Y.Z` tag pointing at the merge commit.
3. `.github/workflows/release.yml` drafts a GitHub Release from that CHANGELOG section — review
   and publish it manually. The workflow only drafts release notes. TestFlight builds come from
   Xcode Cloud on `main`, and only when the push changes the shipped app (`docs/RELEASING.md`).
