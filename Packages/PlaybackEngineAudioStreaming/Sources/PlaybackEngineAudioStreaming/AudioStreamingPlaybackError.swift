import AudioStreaming
import Playback

/// Maps an AudioStreaming error onto `PlaybackError`.
///
/// The switches are exhaustive. 1.5.0's pull request describes
/// `AudioSystemError.rendererFailure`, but tag `1.5.0`
/// (`075952b171e9bc1d4943beb386f5a669f8f7ff4a`) does not add that case. A
/// sample-buffer renderer that gives up — a second media-services reset, or
/// any other renderer failure — calls `onFailure`, and `AudioPlayer` reports
/// the existing `.audioSystemError(.playerStartError)` so an app's switch
/// keeps compiling (the comment at that call site says a new case would break
/// them). `start()` raises the same case when the output throws. Both are a
/// retryable stream failure: the screen says to tap retry, and the bounded
/// reconnect tries again.
///
/// A media-services reset this engine observes on the audio session is still
/// `.audioServicesReset`. That path does not go through here, and it is not
/// retried.
enum AudioStreamingPlaybackError {
    static func classify(_ error: AudioPlayerError) -> PlaybackError {
        switch error {
        case let .networkError(.failure(underlying)):
            PlaybackError.classifying(underlying)
        case let .audioSystemError(systemError):
            classify(systemError)
        case .streamParseBytesFailure, .codecError, .dataNotFound, .networkError, .other:
            PlaybackError.classifying(error)
        }
    }

    /// `.playerStartError` is the renderer-failure signal on 1.5.0. Every
    /// current `AudioSystemError` is a retryable stream failure; a case added
    /// later does not compile until it is mapped here.
    private static func classify(_ error: AudioSystemError) -> PlaybackError {
        let wrapped = AudioPlayerError.audioSystemError(error)
        switch error {
        case .playerStartError,
             .engineFailure,
             .playerNotFound,
             .fileStreamError(_),
             .converterError(_),
             .codecError:
            return PlaybackError.classifying(wrapped)
        }
    }
}
