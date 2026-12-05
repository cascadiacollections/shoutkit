import AudioStreaming
import Foundation

/// The player's output rate and the hardware callback period for a long listen.
///
/// AudioStreaming 1.4.6 decodes to `AudioPlayerConfiguration.outputSampleRate`
/// and ignores the format passed to `play`. The configuration default is
/// 44.1 kHz. An iPhone playback route runs at 48 kHz, so the output unit
/// resamples every render slice for the whole session — the work that keeps
/// the CPU warm with the screen off. The rate is fixed for one player's
/// lifetime, so a player is built at the route's rate and replaced when the
/// active session's rate is different.
enum PlaybackRenderFormat {
    /// What `AudioPlayer()` decodes to, and what we use before the session has
    /// a rate (it reports 0 until activation).
    static let fallbackSampleRate: Double = 44_100

    /// Preferred hardware callback period while this app holds the session.
    ///
    /// The system default is often about 5–23 ms. Each callback runs
    /// AudioStreaming's manual-rendering graph on the real-time thread. 40 ms
    /// is about 1920 frames at 48 kHz, under AudioStreaming's 8192-frame
    /// render slice at every rate adopted here (3840 frames at 96 kHz), and
    /// inaudible against a live stream's own delay. A preference: the route
    /// may clamp it, and playback does not depend on the request succeeding.
    static let preferredIOBufferDuration: TimeInterval = 0.04

    /// AudioStreaming's `maxFramesPerSlice`. A preferred duration that asks
    /// for more frames than this underruns the manual renderer.
    static let maximumFramesPerSlice: Double = 8192

    /// Rates a music playback route on iOS and tvOS actually runs. A voice
    /// route (8/16/32 kHz) is not one of these: matching it would throw away
    /// a music stream's highs, and the playback category does not stay there.
    private static let supportedSampleRates: [Double] = [44_100, 48_000, 96_000]

    /// The rate to decode to for `hardwareSampleRate`, or ``fallbackSampleRate``
    /// when the hardware rate is not one this player should adopt.
    static func outputSampleRate(matching hardwareSampleRate: Double) -> Double {
        for rate in supportedSampleRates where abs(rate - hardwareSampleRate) < 1 {
            return rate
        }
        return fallbackSampleRate
    }

    /// `AudioPlayerConfiguration.default` at `outputSampleRate`.
    ///
    /// The public initializer's own defaults are not `.default`: `enableLogs`
    /// defaults to `true`, the underrun threshold to 1 second, and
    /// `flushQueueOnSeek` to `true`. `AudioPlayer()` passes `.default`. A
    /// call that sets only the rate would turn the library's logger on for
    /// the process.
    static func playerConfiguration(outputSampleRate: Double) -> AudioPlayerConfiguration {
        AudioPlayerConfiguration(
            flushQueueOnSeek: false,
            bufferSizeInSeconds: 10,
            secondsRequiredToStartPlaying: 1,
            gracePeriodAfterSeekInSeconds: 0.5,
            secondsRequiredToStartPlayingAfterBufferUnderrun: 7,
            outputSampleRate: outputSampleRate,
            enableLogs: false,
            assumeEncoderDelay: false,
        )
    }
}
