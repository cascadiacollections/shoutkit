import AudioStreaming
@testable import PlaybackEngineAudioStreaming
import Testing

struct PlaybackRenderFormatTests {
    @Test(arguments: [
        (48000.0, 48000.0),
        (44100.0, 44100.0),
        (96000.0, 96000.0),
        (47999.4, 48000.0),
        (0.0, 44100.0),
        (16000.0, 44100.0),
        (8000.0, 44100.0),
        (-1.0, 44100.0),
    ])
    func `only music playback rates are adopted`(hardware: Double, expected: Double) {
        #expect(PlaybackRenderFormat.outputSampleRate(matching: hardware) == expected)
    }

    @Test func `the airplay renderer is mac catalyst only`() {
        #if targetEnvironment(macCatalyst)
            #expect(PlaybackRenderFormat.audioOutputMode == .renderer)
        #else
            #expect(PlaybackRenderFormat.audioOutputMode == .remoteIO)
        #endif
    }

    @Test(arguments: [44100.0, 48000.0, 96000.0])
    func `the preferred IO buffer fits in one render slice`(sampleRate: Double) {
        let frames = sampleRate * PlaybackRenderFormat.preferredIOBufferDuration
        #expect(frames <= PlaybackRenderFormat.maximumFramesPerSlice)
        #expect(frames > 1024)
    }
}
