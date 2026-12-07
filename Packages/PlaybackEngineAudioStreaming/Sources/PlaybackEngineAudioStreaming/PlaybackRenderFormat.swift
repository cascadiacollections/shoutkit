import AudioStreaming
import Foundation

/// The player's output rate and the hardware callback period for a long listen.
///
/// AudioStreaming decodes to `AudioPlayerConfiguration.outputSampleRate`
/// and ignores the format passed to `play`. The configuration default is
/// 44.1 kHz. An iPhone playback route runs at 48 kHz, so the output unit
/// resamples every render slice for the whole session — the work that keeps
/// the CPU warm with the screen off. The rate is fixed for one player's
/// lifetime, so a player is built at the route's rate and replaced when the
/// active session's rate is different. 1.5.0 keeps that, and adds
/// `outputMode`. Mac Catalyst uses `.renderer` so AirPlay 2 can hear the
/// stream; iOS and tvOS stay on `.remoteIO`.
enum PlaybackRenderFormat {
    /// What `AudioPlayer()` decodes to, and what we use before the session has
    /// a rate (it reports 0 until activation).
    static let fallbackSampleRate: Double = 44100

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
    private static let supportedSampleRates: [Double] = [44100, 48000, 96000]

    /// The rate to decode to for `hardwareSampleRate`, or ``fallbackSampleRate``
    /// when the hardware rate is not one this player should adopt.
    static func outputSampleRate(matching hardwareSampleRate: Double) -> Double {
        for rate in supportedSampleRates where abs(rate - hardwareSampleRate) < 1 {
            return rate
        }
        return fallbackSampleRate
    }

    /// Where this player sends audio.
    ///
    /// Mac Catalyst's output audio unit does not follow a route picked in
    /// `AVRoutePickerView`, so the Mac build uses 1.5.0's sample-buffer
    /// renderer (AirPlay 2, including more than one room). iOS and tvOS keep
    /// `.remoteIO`: there the output unit already follows the session route,
    /// and the renderer is not the library default. The mode is fixed for a
    /// player's lifetime, same as the sample rate, so it is chosen here
    /// rather than switched when a route appears.
    static var audioOutputMode: AudioPlayerOutputMode {
        #if targetEnvironment(macCatalyst)
            .renderer
        #else
            .remoteIO
        #endif
    }

    /// `AudioPlayerConfiguration.default` at `outputSampleRate`, with
    /// ``audioOutputMode``.
    ///
    /// The public initializer's own defaults are not `.default`: `enableLogs`
    /// defaults to `true`, the underrun threshold to 1 second, and
    /// `flushQueueOnSeek` to `true`. `AudioPlayer()` passes `.default`. A
    /// call that sets only the rate would turn the library's logger on for
    /// the process. `outputMode` defaults to `.remoteIO` in both, so passing
    /// it keeps Catalyst on the renderer without changing the other fields.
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
            outputMode: audioOutputMode,
        )
    }
}
