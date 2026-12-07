import AudioStreaming
import Foundation
@testable import PlaybackEngineAudioStreaming
import Testing

struct AudioStreamingPlaybackErrorTests {
    @Test func `a renderer that gives up is a retryable stream failure`() {
        let playerError = AudioPlayerError.audioSystemError(.playerStartError)
        let error = AudioStreamingPlaybackError.classify(playerError)

        #expect(error == .streamFailed(playerError.localizedDescription))
        #expect(error.isRetryable)
    }

    @Test func `an engine failure stays a retryable stream failure`() {
        let playerError = AudioPlayerError.audioSystemError(.engineFailure)
        let error = AudioStreamingPlaybackError.classify(playerError)

        #expect(error == .streamFailed(playerError.localizedDescription))
        #expect(error.isRetryable)
    }

    @Test func `a URL failure is still unwrapped before classification`() {
        let offline = NSError(
            domain: NSURLErrorDomain,
            code: URLError.Code.notConnectedToInternet.rawValue,
        )

        #expect(AudioStreamingPlaybackError.classify(.networkError(.failure(offline))) == .noInternet)
    }
}
