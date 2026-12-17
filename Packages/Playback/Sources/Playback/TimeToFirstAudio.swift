import Foundation

// Time to first audio (TTFA): from a play request to the controller reaching
// `.playing`. Both engines report `.playing` only once time is advancing:
// AudioStreaming when its render callback first copies decoded frames
// (DECISIONS.md, 2026-11-14), the watch's AVPlayer on `timeControlStatus ==
// .playing`. Pure types, so the measurement runs on a fake clock in tests and
// on Linux.

/// Where a play request came from.
public enum PlayTrigger: String, Sendable, CaseIterable {
    /// A station row, card or button in the app's own UI.
    case tap
    /// A `StationLink` with `autoPlay`: the Quick Play widget, the Live
    /// Activity, Handoff, or a URL.
    case link
    /// Siri, Shortcuts or another App Intent.
    case appIntent
    /// The CarPlay station list.
    case carPlay
    /// The watch's "play last station".
    case watch
}

/// Coarse TTFA ranges, the only form a duration leaves the device in.
public enum TimeToFirstAudioBucket: String, Sendable, CaseIterable {
    case underHalfSecond = "<0.5s"
    case halfToOneSecond = "0.5-1s"
    case oneToTwoSeconds = "1-2s"
    case twoToThreeSeconds = "2-3s"
    case threeToFiveSeconds = "3-5s"
    case fiveToTenSeconds = "5-10s"
    case tenSecondsOrMore = ">=10s"

    /// Lower bounds are inclusive: exactly 1 s is `1-2s`.
    public init(_ duration: Duration) {
        let bounds: [(Duration, Self)] = [
            (.milliseconds(500), .underHalfSecond),
            (.seconds(1), .halfToOneSecond),
            (.seconds(2), .oneToTwoSeconds),
            (.seconds(3), .twoToThreeSeconds),
            (.seconds(5), .threeToFiveSeconds),
            (.seconds(10), .fiveToTenSeconds),
        ]
        self = bounds.first { duration < $0.0 }?.1 ?? .tenSecondsOrMore
    }
}

/// One measured play request. Carries no station, URL, host or token, so it
/// can be logged publicly and, if ShoutKit ever gains an analytics sink,
/// sent as ``redactedFields`` without review.
public struct TimeToFirstAudioSample: Sendable, Equatable {
    public let trigger: PlayTrigger
    /// Whether a warm-up reached the resolved stream's host within the
    /// prewarmer's cooldown before audio was asked for.
    public let hostWasWarm: Bool
    /// The network when the request was made.
    public let network: NetworkKind
    /// Exact, for on-device logs and tests. Use ``bucket`` anywhere else.
    public let duration: Duration

    public init(trigger: PlayTrigger, hostWasWarm: Bool, network: NetworkKind, duration: Duration) {
        self.trigger = trigger
        self.hostWasWarm = hostWasWarm
        self.network = network
        self.duration = duration
    }

    public var bucket: TimeToFirstAudioBucket {
        TimeToFirstAudioBucket(duration)
    }

    /// Every value is one of a fixed set of enum cases or a boolean: nothing
    /// derived from the station, its URL, or the listener.
    public var redactedFields: [String: String] {
        [
            "trigger": trigger.rawValue,
            "hostWarm": hostWasWarm ? "true" : "false",
            "network": network.rawValue,
            "ttfa": bucket.rawValue,
        ]
    }
}

/// The app-layer inputs and output of the measurement. Each defaults to inert,
/// so a controller nobody configures (tests, previews, tvOS) measures and
/// reports nothing anywhere but its own log line.
@MainActor
public struct TimeToFirstAudioHooks {
    /// The network kind at the moment of the request.
    public var networkKind: @MainActor () -> NetworkKind
    /// Whether the resolved stream URL's host is warm.
    public var isHostWarm: @MainActor (URL) -> Bool
    /// Receives each completed sample.
    public var report: @MainActor (TimeToFirstAudioSample) -> Void

    public init(
        networkKind: @escaping @MainActor () -> NetworkKind = { .unknown },
        isHostWarm: @escaping @MainActor (URL) -> Bool = { _ in false },
        report: @escaping @MainActor (TimeToFirstAudioSample) -> Void = { _ in },
    ) {
        self.networkKind = networkKind
        self.isHostWarm = isHostWarm
        self.report = report
    }
}

/// One play request in progress. Started at the request, told when the stream
/// URL is resolved, completed at `.playing`.
struct TimeToFirstAudioMeasurement {
    let trigger: PlayTrigger
    let network: NetworkKind
    private let elapsed: @Sendable () -> Duration
    private(set) var hostWasWarm = false
    private(set) var resolvedAfter: Duration?
    private(set) var outputStartedAfter: Duration?

    init(trigger: PlayTrigger, network: NetworkKind, clock: any Clock<Duration>) {
        self.trigger = trigger
        self.network = network
        elapsed = stopwatch(on: clock)
    }

    /// Only the first resolution counts: a playlist's next entry is part of
    /// the same wait, and the warmth that mattered was the first host's.
    mutating func markResolved(hostWasWarm: Bool) {
        guard resolvedAfter == nil else { return }
        resolvedAfter = elapsed()
        self.hostWasWarm = hostWasWarm
    }

    mutating func markOutputStarted() {
        guard outputStartedAfter == nil else { return }
        outputStartedAfter = elapsed()
    }

    func complete() -> TimeToFirstAudioSample {
        TimeToFirstAudioSample(trigger: trigger, hostWasWarm: hostWasWarm, network: network, duration: elapsed())
    }
}
