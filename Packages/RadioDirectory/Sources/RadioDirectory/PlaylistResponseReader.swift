import Foundation

/// How a ``PlaylistSource`` judges one HTTP response, apart from the network
/// that delivers it, so the rules run in tests and on Linux.
///
/// The response is judged before its body is read: an HTTP error or an HTML
/// page is unreachable, and a media Content-Type that is not a playlist type
/// is the stream itself. The body is then read up to the cap and no further,
/// checked against Content-Length first; if its first bytes are binary, it is
/// a stream mislabelled as a playlist.
struct PlaylistResponseReader {
    /// A NUL in this many first bytes means audio, not text.
    static let binarySniffBytes = 512

    private let maximumBytes: Int
    private var body: [UInt8] = []
    private var checkedBinary = false

    init(maximumBytes: Int = StreamPlaylists.maximumBytes) {
        self.maximumBytes = maximumBytes
    }

    /// The verdict from the status line and headers alone, or `nil` when the
    /// body has to be read.
    func verdict(statusCode: Int, contentType: String?, contentLength: Int64) -> PlaylistResponse? {
        let typed = StreamPlaylists.format(contentType: contentType) != nil
        if (200 ..< 300).contains(statusCode) == false {
            return .unreachable
        }
        if typed == false, StreamPlaylists.isMediaContentType(contentType) {
            return .media
        }
        if typed == false, StreamPlaylists.isHTMLContentType(contentType) {
            return .unreachable
        }
        return contentLength > Int64(maximumBytes) ? .tooLarge : nil
    }

    /// Takes the next bytes of the body. Returns a verdict once reading
    /// should stop: binary first bytes, or past the cap.
    mutating func append(contentsOf bytes: some Sequence<UInt8>) -> PlaylistResponse? {
        body.append(contentsOf: bytes)
        if checkedBinary == false, body.count >= Self.binarySniffBytes {
            checkedBinary = true
            if hasBinaryStart {
                return .media
            }
        }
        return body.count > maximumBytes ? .tooLarge : nil
    }

    /// The body read so far as the answer, with the URL relative entries
    /// resolve against: the final one after redirects, when the player may
    /// open it, otherwise the one asked for.
    func finish(finalURL: URL?, requestedURL: URL) -> PlaylistResponse {
        if checkedBinary == false, hasBinaryStart {
            return .media
        }
        if body.count > maximumBytes {
            return .tooLarge
        }
        let base = finalURL.flatMap { StreamPlaylists.isPlayableStreamURL($0) ? $0 : nil } ?? requestedURL
        // Playlists are short text; decode totally, as the SHOUTcast client
        // does. The parsers refuse anything that names no stream.
        // swiftlint:disable:next optional_data_string_conversion
        return .body(String(decoding: body, as: UTF8.self), finalURL: base)
    }

    private var hasBinaryStart: Bool {
        body.prefix(Self.binarySniffBytes).contains(0)
    }
}
