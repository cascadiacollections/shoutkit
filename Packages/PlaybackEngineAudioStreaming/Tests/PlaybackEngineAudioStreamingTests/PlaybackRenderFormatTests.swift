@testable import PlaybackEngineAudioStreaming
import Testing

struct PlaybackRenderFormatTests {
    @Test(arguments: [
        (48_000.0, 48_000.0),
        (44_100.0, 44_100.0),
        (96_000.0, 96_000.0),
        (47_999.4, 48_000.0),
        (0.0, 44_100.0),
        (16_000.0, 44_100.0),
        (8_000.0, 44_100.0),
        (-1.0, 44_100.0),
    ])
    func `only music playback rates are adopted`(hardware: Double, expected: Double) {
        #expect(PlaybackRenderFormat.outputSampleRate(matching: hardware) == expected)
    }

    @Test(arguments: [44_100.0, 48_000.0, 96_000.0])
    func `the preferred IO buffer fits in one render slice`(sampleRate: Double) {
        let frames = sampleRate * PlaybackRenderFormat.preferredIOBufferDuration
        #expect(frames <= PlaybackRenderFormat.maximumFramesPerSlice)
        #expect(frames > 1024)
    }
}
