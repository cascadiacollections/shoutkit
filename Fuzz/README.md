# Fuzz targets

Coverage-guided fuzzing ([libFuzzer](https://llvm.org/docs/LibFuzzer.html)) for the code
that reads input the app does not control: stream metadata, playlists, directory
responses, deep links, and the files it leaves on disk for itself.

Each target does more than look for a crash. It states what the code promises (a URL
that plays has a host, a station that is saved reads back the same, a stream cut into
pieces gives the same audio as the stream whole) and fails when an input breaks that.

## Running it

This package builds on **Linux only**, with a swift.org toolchain. `fuzz.sh` does the
rest:

```sh
cd Fuzz
./fuzz.sh list                # the target names
./fuzz.sh replay              # every committed input, once: the regression check
./fuzz.sh run playlist 300    # fuzz one target for five minutes
FUZZ_JOBS=4 ./fuzz.sh run all 60
```

On a Mac, run the same thing in the Swift container image:

```sh
# from the repository root; `docker` or `podman` take the same arguments
container run --rm --memory 4g -v "$PWD":/src -w /src/Fuzz swift:6.4.3 ./fuzz.sh replay
```

On Fedora the toolchain's default build system fails at the link step, so use the older
one: `SWIFT_BUILD_ARGS="--build-system native" ./fuzz.sh replay`.

Inputs a run finds, its logs, and anything that failed go to `Fuzz/.work/`, which is
not committed.

## When a target fails

`fuzz.sh` prints what failed and where it saved the input
(`.work/crashes/<target>/crash-…`). Then:

```sh
bin="$(swift build -c release --show-bin-path)/fuzz"

# Run that one input again.
FUZZ_TARGET=playlist "$bin" .work/crashes/playlist/crash-…

# Ask libFuzzer for a smaller input that fails the same way.
FUZZ_TARGET=playlist "$bin" .work/crashes/playlist/crash-… \
    -minimize_crash=1 -max_total_time=30 -exact_artifact_path=minimized
```

A failure is one of two things. `PROPERTY FAILED (file:line): …` is a check in the
target; read the check before the code, because the property may be the thing that is
wrong. Anything else is a Swift trap in the code under test, with the runtime's own
message above libFuzzer's report. The stack libFuzzer prints is the fuzzing thread's,
which for an `async` target is only waiting; the message and the input are what to go by.

Once fixed, copy the minimized input to `Corpus/<target>/` under a name that says what
it is. `./fuzz.sh replay` runs it on every pull request from then on. Put a test in the
package's own suite as well: that one runs on Apple platforms, and this one does not.

## The targets

| Target | Code | What it checks |
|---|---|---|
| `icy-track` | `ICYMetadataParser`, `SongTitleFilter` | Titles and artists are never empty or padded; field keys are lowercased. |
| `icy-roundtrip` | `ICYMetadataDemuxer.parse` → `ICYMetadataParser` | An artist and title wrapped as `StreamTitle='…';` come back unchanged. |
| `icy-block` | `ICYMetadataDemuxer.parse` | Any bytes, any encoding; keys are never blank. |
| `icy-stream` | `ICYMetadataDemuxer.process` | Same audio and metadata however the stream is cut, and equal to a reference demuxer. |
| `icy-headers` | `ICYInBodyHeaders` | No byte is lost or changed around an in-body `ICY 200 OK` header. |
| `playlist` | `PlaylistParser` | A playlist body yields an http(s) URL with a host, or nothing. |
| `playlist-entries` | `PlaylistParsers`, `StreamPlaylists` | PLS, M3U, XSPF and ASX bodies yield only playable, credential-free, unique entries that read back as the same text; a BOM changes nothing. |
| `playlist-resolve` | `PlaylistResolver` | Nested playlists on a network the input controls: at most five streams, all playable. |
| `playlist-roundtrip` | `StreamPlaylists`, `PlaylistParsers` | A playlist's entries, written out in each of the four formats beside any titles, read back the same. |
| `playlist-scale` | `PlaylistParsers`, `StreamPlaylists` | Any input repeated to 64 KiB parses in under 4 s: no pattern costs more than linear time. |
| `custom-station` | `CustomStation` | Typed text (the first line) becomes a URL that plays, stores and re-parses the same, with a name; a playlist it names, served as the rest, saves a playable stream. |
| `log-label` | `URL.playbackLogLabel` | A log line names a host and port, an IPv6 host in brackets; a secret planted in the user, password, path, query or fragment never shows. |
| `url-rules` | `StreamPlaylists`, `CustomStation`, `FavoritesTransferDocument`, `RadioBrowserDirectoryClient`, `StationLink`, `playbackLogLabel` | One address through each rule that reads it: a playable playlist entry is also a backup's stream and an address the add-station field takes; what a backup keeps the field takes, and what the field saves a backup keeps. A Radio-Browser record or a link with the address keeps it exactly when a backup does, and what it keeps a backup restores. |
| `station-link` | `StationLink(url:)` | Only https is accepted from a link; a parsed link reads back the same. |
| `station-emit` | `StationLink`, Handoff, tags CSV | Any `Station` survives the links and payloads the app builds from it. |
| `station-text` | `StationNameFormatter`, `StationSearchFilters`, `RadioBrowserGeoFilter` | Names come out tidy; filters take any text. |
| `radio-browser` | `RadioBrowserDirectoryClient` | Every request path on any response body; results are usable, unique and within the limit. |
| `discovery-snapshot` | `FileDirectorySnapshotStore` | Any file loads or is refused; what loads is stable once saved. |
| `shoutcast-xml` | `ShoutcastXMLParser` | Generated, well-formed station and genre lists: unique, non-blank IDs and names, no negative counts. |
| `diagnostics` | `DiagnosticsMetricSummaryExtractor` | Any MetricKit JSON. |
| `favorites-backup` | `FavoritesTransferDocument` | A backup file imports only playable, named, unique favorites with https artwork, and what it imports exports and imports the same. |
| `widget-snapshot` | `NowPlayingWidgetStore`, `QuickPlayFavoritesStore`, `NowPlayingWidgetReloadPolicy` | The widget's App Group files with any content. |
| `teaser-state` | `RecentlyPlayedTeaserState` | Any sequence of plays, dismissals and undos stays within capacity, without repeats. |
| `album-art` | `AlbumArtLookup` | Any iTunes Search response; only web artwork and Apple store links come out. |
| `image-payload` | `ImagePayload` | A web page is not taken for an image, or the reverse. |
| `audio-levels` | `AudioLevels`, `AutoGain`, `PeakHold` | Any float, NaN and infinity included; real levels stay in 0…1. |

Inputs are plain bytes. Most targets read them as the text or the file they stand for,
so a seed in `Corpus/` is a file you can open. A few read one or more leading bytes as
numbers first (`icy-stream`: the metadata interval; `station-emit`: flags and three
integers; `teaser-state` and `audio-levels`: all of it).

`Dictionaries/` holds the tokens libFuzzer splices into inputs (playlist keys and
tags, URL syntax with IDN, punycode and IPv6 hosts, ICY fields, JSON keys and extreme
numbers); `fuzz.sh` picks one per target in `dictionary_for`.

## How it is built

The packages under `../Packages` do not build on Linux: they use string catalogs,
Factory, SwiftData, `os`, and Apple frameworks. Most of the code worth fuzzing uses
none of that, so this package builds **those source files** on their own:

- `Sources/<Module>/` is a target with the real module's name. Its Swift files are
  symbolic links into `../Packages`, one per file. Nothing is copied, so there is no
  second version to drift.
- `Sources/os`, `OSLog`, `AudioToolbox` and `LinuxSupport` stand in for what Linux
  lacks: a `Logger` that records nothing, the `AudioFileTypeID` constants,
  `Bundle.module`, `String(localized:bundle:)`. `LinuxSupport` is imported into every
  mirrored file by a compiler flag, which is also how `URLRequest` and `XMLParser`
  resolve without an `import` the Apple build has no use for.
- `Sources/RadioDirectory/URLSessionHTTPTransport.swift` is the one hand-written file
  in a mirrored target. The real transport sets URLSession options Linux does not
  have. The directory clients only name it as a default argument, and every target
  passes its own transport.
- `Sources/fuzz` is the program: `Main.swift` hands libFuzzer's input to the target
  named by `FUZZ_TARGET`, and `Targets/` holds them.

**Adding a file to a mirror:** link it
(`ln -s ../../../Packages/<Package>/Sources/<Module>/<File>.swift Sources/<Module>/`)
and build. If it needs something Linux lacks, either add the smallest stand-in that
lets it compile or leave the file out.

**When a change to a package breaks this build:** a mirrored file has started using
something that is not here. The same two choices apply. Removing the link, and the
targets that needed it, is a fair answer when the file has become Apple-only.

**Adding a target:** write a `FuzzTarget` in `Sources/fuzz/Targets/`, add it to
`allTargets` in `Main.swift`, and commit at least one input in `Corpus/<name>/`
(`replay` fails for a target with none).

## What this does not cover

- **Apple's Foundation.** The targets run against Foundation on Linux. Most of it is
  the same code Apple ships, but not all, and a finding here has to be confirmed by a
  package test that CI runs on a Mac. Two differences are worked around because they
  are Linux's own bugs: `XMLParser` traps on some malformed documents (so the SHOUTcast
  XML lists are fuzzed only as well-formed documents the target builds, with the input
  as attribute values), and a case-insensitive search mishandles a NUL (so
  `station-text` skips inputs with one).
- **Anything behind SwiftData, SwiftUI, AVFoundation or Accelerate**: the library
  store (its favorites import is fuzzed up to the SwiftData insert, through
  `FavoritesTransferDocument`), the spectrum analyzer, the playback engine.
- **`PlaybackController`**, which is a main-actor state machine driven by clocks. Its
  suite in `Packages/Playback` is the place for that.
