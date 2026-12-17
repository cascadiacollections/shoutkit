import Foundation

/// One fuzz target: a name to select it by, and what to do with an input.
struct FuzzTarget: Sendable {
    let name: String
    let summary: String
    let run: @Sendable (FuzzInput) -> Void
}

let allTargets: [FuzzTarget] = [
    albumArtTarget,
    audioLevelsTarget,
    customStationTarget,
    diagnosticsTarget,
    discoverySnapshotTarget,
    favoritesBackupTarget,
    icyBlockTarget,
    icyHeadersTarget,
    icyRoundTripTarget,
    icyStreamTarget,
    icyTrackTarget,
    imagePayloadTarget,
    logLabelTarget,
    playlistTarget,
    playlistEntriesTarget,
    playlistResolveTarget,
    playlistRoundTripTarget,
    playlistScaleTarget,
    radioBrowserTarget,
    shoutcastTarget,
    stationEmitTarget,
    stationLinkTarget,
    stationTextTarget,
    teaserStateTarget,
    urlRulesTarget,
    widgetSnapshotTarget,
]

/// Set once in `initialize`, before libFuzzer makes its first call.
nonisolated(unsafe) var activeTarget: @Sendable (FuzzInput) -> Void = { _ in }

private func usage() -> Never {
    FileHandle.standardError.write(Data("""
    usage: FUZZ_TARGET=<target> fuzz [libFuzzer arguments]
           fuzz --list

    """.utf8))
    exit(2)
}

/// libFuzzer calls this once, before it reads its own arguments or installs
/// its signal handlers.
///
/// The target comes from the environment, not the command line, because
/// libFuzzer starts copies of the program with arguments of its own when it
/// minimises a crash or merges a corpus.
@_cdecl("LLVMFuzzerInitialize")
func initialize(
    _ argc: UnsafeMutablePointer<CInt>,
    _ argv: UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>,
) -> CInt {
    if argc.pointee >= 2, argv.pointee?[1].map({ String(cString: $0) }) == "--list" {
        for target in allTargets {
            print(target.name)
        }
        exit(0)
    }
    guard let name = ProcessInfo.processInfo.environment["FUZZ_TARGET"] else { usage() }
    guard let target = allTargets.first(where: { $0.name == name }) else {
        FileHandle.standardError.write(Data("fuzz: no target named '\(name)'\n".utf8))
        usage()
    }
    activeTarget = target.run

    // The Swift runtime installs a crash handler that prints a backtrace, and
    // libFuzzer leaves a handler it finds in place, so it would never save the
    // input that crashed. SIGABRT goes back to the default for libFuzzer to
    // take; every other crash signal is turned into a SIGABRT on the fuzzing
    // thread. That also covers SIGTRAP, which is what a Swift trap raises on
    // arm64 and which libFuzzer does not handle at all.
    _ = fuzzingThread
    signal(SIGABRT, SIG_DFL)
    for crash in [SIGILL, SIGTRAP, SIGSEGV, SIGBUS, SIGFPE] {
        signal(crash) { _ in failRun() }
    }
    return 0
}

@_cdecl("LLVMFuzzerTestOneInput")
func testOneInput(_ start: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
    let bytes = start.map { Array(UnsafeBufferPointer(start: $0, count: count)) } ?? []
    activeTarget(FuzzInput(bytes))
    return 0
}

@_silgen_name("LLVMFuzzerRunDriver")
func runFuzzerDriver(
    _ argc: UnsafeMutablePointer<CInt>,
    _ argv: UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>,
    _ callback: @convention(c) (UnsafePointer<UInt8>?, Int) -> CInt,
) -> CInt

/// SwiftPM's older build system links an executable with its entry point
/// renamed to `<module>_main`, which leaves libFuzzer's own `main` out of the
/// program, so this starts it. The newer one links libFuzzer's `main` and
/// never calls this.
@_cdecl("fuzz_main")
func fuzzMain(_ argc: CInt, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> CInt {
    var count = argc
    var arguments: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>? = argv
    return runFuzzerDriver(&count, &arguments, testOneInput)
}
