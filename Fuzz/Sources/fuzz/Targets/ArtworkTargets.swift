@testable import DesignSystem
import Foundation
import RadioDirectory

/// An iTunes Search response, through the album art lookup.
let albumArtTarget = FuzzTarget(
    name: "album-art",
    summary: "AlbumArtLookup accepts only web artwork and Apple store links",
) { input in
    let body = input.restData
    // The lookup caches by artist and title. Naming the artist after the body
    // keeps one input's result from answering for another.
    let artist = "fuzz \(NowPlayingArtistKey.key(for: body))"

    let match = blocking {
        await AlbumArtLookup.lookup(
            artist: artist,
            title: "Title",
            regionIdentifier: "US",
            transport: CannedTransport(body: body),
        )
    }
    if let artwork = match.artworkURL {
        require(isWebScheme(artwork) && hasHost(artwork), "artwork \(quoted(artwork.absoluteString))")
    }
    if let store = match.appleMusicURL {
        let host = store.host()?.lowercased()
        require(
            store.scheme?.lowercased() == "https" && (host == "music.apple.com" || host == "itunes.apple.com"),
            "store link \(quoted(store.absoluteString))",
        )
    }

    // The request side: any artist and title must give a URL to ask.
    let lines = input.restLines
    let url = AlbumArtLookup.buildSearchURL(
        artist: lines.first ?? "",
        title: lines.dropFirst().first ?? "",
        regionIdentifier: lines.dropFirst(2).first,
    )
    require(url?.host() == "itunes.apple.com", "search URL \(quoted(url?.absoluteString))")
    require(url?.query()?.contains("+") != true, "an unescaped + in \(quoted(url?.absoluteString))")
}

private enum NowPlayingArtistKey {
    static func key(for data: Data) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in data {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }
}

/// The body of an artwork response, which may be a web page served with a 200.
let imagePayloadTarget = FuzzTarget(
    name: "image-payload",
    summary: "ImagePayload.isWebPage on any body and content type",
) { input in
    var input = input
    let mimeTypes = [nil, "image/png", "text/html", "TEXT/HTML", "application/octet-stream", "text/plain"]
    let mimeType = mimeTypes[input.int(in: 0 ... mimeTypes.count - 1)]
    let body = input.restData
    let isPage = ImagePayload.isWebPage(mimeType: mimeType, data: body)
    if mimeType?.lowercased() == "text/html" {
        require(isPage, "an HTML content type was let through")
    }
    // A decodable image never starts like a document.
    let signatures: [[UInt8]] = [[0x89, 0x50, 0x4E, 0x47], [0xFF, 0xD8, 0xFF], [0x47, 0x49, 0x46, 0x38]]
    if mimeType?.lowercased() != "text/html", signatures.contains(where: { body.starts(with: $0) }) {
        require(isPage == false, "an image was taken for a web page")
    }
}
