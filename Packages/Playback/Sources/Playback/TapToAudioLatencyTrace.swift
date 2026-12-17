import Foundation
import os
import RadioDirectory

/// One play request's signpost interval, log lines and time-to-first-audio
/// sample. Times come from the controller's clock (``TimeToFirstAudioMeasurement``),
/// so tests can drive them.
@MainActor
final class TapToAudioLatencyTrace {
    private nonisolated static let logger = Logger(subsystem: "ShoutKit.Playback", category: "TapToAudio")
    private nonisolated static let signposter = OSSignposter(subsystem: "ShoutKit.Playback", category: "TapToAudio")

    private let stationID: Station.ID
    private let hooks: TimeToFirstAudioHooks
    private var measurement: TimeToFirstAudioMeasurement
    private let signpostID: OSSignpostID
    private let interval: OSSignpostIntervalState
    private var completed = false

    init(stationID: Station.ID, trigger: PlayTrigger, hooks: TimeToFirstAudioHooks, clock: any Clock<Duration>) {
        self.stationID = stationID
        self.hooks = hooks
        measurement = TimeToFirstAudioMeasurement(trigger: trigger, network: hooks.networkKind(), clock: clock)
        signpostID = Self.signposter.makeSignpostID()
        interval = Self.signposter.beginInterval("Tap to audio", id: signpostID)
    }

    deinit {
        guard completed == false else { return }
        completed = true
        Self.signposter.endInterval("Tap to audio", interval)
    }

    func markResolved(url: URL) {
        guard completed == false, measurement.resolvedAfter == nil else { return }
        measurement.markResolved(hostWasWarm: hooks.isHostWarm(url))
        Self.signposter.emitEvent("Resolve complete", id: signpostID)
        Self.logger.notice(
            """
            TapToAudio resolved station=\(self.stationID.rawValue, privacy: .public) \
            host=\(url.host ?? "unknown", privacy: .public)
            """,
        )
    }

    func markOutputStarted() {
        guard completed == false else { return }
        measurement.markOutputStarted()
        Self.signposter.emitEvent("Output start", id: signpostID)
    }

    /// Ends the interval, logs the breakdown, and hands the sample to the
    /// report hook. Called at `.playing`; a no-op after the first call.
    func completeIfNeeded() {
        guard completed == false else { return }
        completed = true
        Self.signposter.endInterval("Tap to audio", interval)

        let sample = measurement.complete()
        Self.logger.notice(
            """
            TapToAudio complete station=\(self.stationID.rawValue, privacy: .public) \
            resolveMs=\(Self.describe(self.measurement.resolvedAfter), privacy: .public) \
            outputStartMs=\(Self.describe(self.measurement.outputStartedAfter), privacy: .public) \
            firstPlayingMs=\(Self.describe(sample.duration), privacy: .public) \
            trigger=\(sample.trigger.rawValue, privacy: .public) \
            hostWarm=\(sample.hostWasWarm ? "true" : "false", privacy: .public) \
            network=\(sample.network.rawValue, privacy: .public)
            """,
        )
        hooks.report(sample)
    }

    func cancel() {
        guard completed == false else { return }
        completed = true
        Self.signposter.endInterval("Tap to audio", interval)
    }

    private static func describe(_ value: Duration?) -> String {
        guard let value else { return "n/a" }
        let milliseconds = Double(value.components.seconds) * 1000
            + Double(value.components.attoseconds) / 1e15
        return String(format: "%.2f", milliseconds)
    }
}
