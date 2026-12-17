import Foundation

/// Debug-only playback measurements in Pulse's console. Takes plain strings
/// because this package must not depend on Playback (see Package.swift); the
/// app passes `TimeToFirstAudioSample.redactedFields`, which name no station,
/// URL or host. Compiles to a no-op in Release.
public enum DebugPlaybackLog {
    /// One time-to-first-audio sample: `milliseconds` exact, `fields` redacted.
    public static func recordTimeToFirstAudio(milliseconds: Int, fields: [String: String]) {
        #if DEBUG
            let summary = fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
            DebugConsoleLog.record(
                "Time to first audio: \(milliseconds) ms (\(summary))",
                label: "playback",
                isWarning: false,
                metadata: fields.merging(["milliseconds": String(milliseconds)]) { current, _ in current },
            )
        #endif
    }
}
