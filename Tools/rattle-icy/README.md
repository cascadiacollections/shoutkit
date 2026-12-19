# Rattle-proved ICY demuxer

Standalone, zero-dependency model of ShoutKit's ICY in-band metadata framing.
It lives under `Tools/` so SwiftPM, Xcode, and the iOS app never see it.

The Swift sources this follows:

- `Packages/PlaybackEngineAudioStreaming/Sources/PlaybackEngineAudioStreaming/Vendored/ICYMetadataDemuxer.swift`
- `Packages/PlaybackEngineAudioStreaming/Sources/PlaybackEngineAudioStreaming/Vendored/ICYInBodyHeaders.swift`

Fuzz targets from PR #320 (`icy-stream`, `icy-headers`) state the same properties
this crate checks: a stream cut into pieces yields the same audio and metadata,
and an in-body `ICY 200 OK` block does not leak into the audio.

## What is proved

`icy/` is a Rattle crate in the Rust dialect. `rattle-run --proved` checks
proofs (`proved = False` is not used). The verdict covers:

- **Never panics** on arbitrary `&[u8]` input (`#![never_panics]`).
- **Bounds**: slice indexing is in range; `find_blank` returns an offset `≤` the input length.
- **Metadata cap**: a length byte names at most `255 * 16 = 4080` bytes (`metadata_block_len`).
- **Audio size**: demuxed audio is never longer than the input.
- **Chunking**: `demux` and `demux_by_byte` are the same state machine; the binary
  also checks they agree on every built-in vector.

Rattle is Anthropic's research preview ([anthropics/rattle](https://github.com/anthropics/rattle),
commit `3237c1496`). It is not a production verifier. Unproved builds are not used.

## Bytes, not UTF-16

ICY framing is a byte protocol. `icy-metaint` is 1 to 15 ASCII digits. The
Swift demuxer walks `Data` / UTF-8 for that header and for cutting blocks.

Swift `String` is UTF-16. After a metadata block is cut out, `ICYText.decode`
turns those bytes into a `String` (UTF-8, then Windows-1252, then Latin-1) and
`ICYMetadataDemuxer.parse` walks UTF-16 `Character` indices. This crate stops
at the raw block. A title that is valid Latin-1 but not UTF-8 is still one
block of bytes here; any UTF-16 boundary shows up only in the Swift parser.

## Dual build

The same `.rt` file is:

1. Proved and compiled by Rattle (`icy/`).
2. Stripped of contracts and compiled by `rustc` (`scripts/strip_rt.py`).

Both binaries print the same transcript. `vectors/golden.txt` is that transcript.
`scripts/swift_parity.py` is a byte-for-byte reference of the Swift framing
(not the UTF-16 title parser) and is run in CI.

CI uses [`KevinTCoughlin/rattle-action`](https://github.com/KevinTCoughlin/rattle-action) at `v1` (`223ce5595babcc962ee82311b2f341d0f110c9a8`)
to install the pinned rattleup toolchain, prove the crate, and compare rustc
and Rattle stdout. The job then checks the golden transcript, the Swift
framing reference, and the optional C ABI build.

```sh
# Linux x86-64 with AVX2
Tools/rattle-icy/scripts/install-rattle.sh
Tools/rattle-icy/scripts/dual-build.sh
```

`rustc` alone, without Rattle:

```sh
SKIP_RATTLE=1 Tools/rattle-icy/scripts/dual-build.sh
```

## Optional C ABI

`c-abi/bridge.h` and `c-abi/bridge.rs` follow the `rustc --crate-type staticlib`
pattern. Nothing in the Xcode project links them.

```sh
cd Tools/rattle-icy
python3 scripts/strip_rt.py icy/src/main.rt src/icy_lib.rs --lib
rustc --crate-type staticlib -C panic=abort c-abi/bridge.rs -o build/librattle_icy.a
```

## Toolchain pin

CI installs the toolchain through `KevinTCoughlin/rattle-action` pinned at the `v1` commit, which
downloads [mikamika06/rattleup](https://github.com/mikamika06/rattleup) release
`rattle-3237c1496`:

| Artifact | SHA-256 |
|---|---|
| `rattle-x86_64-linux.tar.gz` | `fd8940895869c128ae6f43b01366ef292168f139a247633582601b729179fcca` |
| `bin/rattle` | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` |

That compiler hash matches independent bootstraps of upstream
[anthropics/rattle#13](https://github.com/anthropics/rattle/issues/13).
[rattle-tools/setup-rattle](https://github.com/rattle-tools/setup-rattle) is a
GitHub Action for the smaller `rattle-tools/rattle-toolchain` archives; those
archives do not ship the recorded standard-library proofs that `--proved` needs,
so this workflow uses rattleup instead.

The workflow is Linux only. It does not add a macOS job.
