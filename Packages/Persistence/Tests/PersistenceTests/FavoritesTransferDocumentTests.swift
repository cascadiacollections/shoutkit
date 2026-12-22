import CustomDump
import Foundation
@testable import Persistence
import Testing

// Found by the fuzz target `favorites-backup`: a backup file is picked by the
// listener and may come from anywhere, and an import stored whatever URL it
// named, then synced it to every device.

private func backup(_ favorites: [String]) -> Data {
    Data(#"{"schemaVersion": 1, "favorites": [\#(favorites.joined(separator: ","))]}"#.utf8)
}

private func favorite(
    id: String = "a",
    name: String = "A",
    stream: String? = "https://a.example/live",
    artwork: String? = nil,
    sortIndex: Int = 0,
) -> String {
    var fields = [#""id": "\#(id)""#, #""name": "\#(name)""#, #""genre": """#, #""sortIndex": \#(sortIndex)"#]
    if let stream {
        fields.append(#""streamURL": "\#(stream)""#)
    }
    if let artwork {
        fields.append(#""artworkURL": "\#(artwork)""#)
    }
    return "{" + fields.joined(separator: ", ") + "}"
}

struct FavoritesTransferDocumentTests {
    @Test(arguments: [
        "file:///private/var/mobile/stream.mp3",
        "javascript:alert(1)",
        "ftp://files.example/live.mp3",
        "https:///no-host",
        "not a url",
        // Punycode that does not decode: the add-station field refuses it.
        "https://xn--a.example/live",
        // U+FF0F, which IDNA maps to `/`: the URL's text names the host `radio`.
        "https://radio\u{FF0F}example/live",
        // `URL` reads this and `URLComponents`, which the add-station field uses, does not.
        "http://1.\u{FEFF}/live",
    ])
    func `a favorite whose stream could not play is not imported`(stream: String) throws {
        let data = backup([favorite(id: "bad", stream: stream), favorite(id: "good", sortIndex: 1)])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.id) == ["good"])
    }

    @Test func `http and https streams import, and a blank stream is no stream`() throws {
        let data = backup([
            favorite(id: "a", stream: "http://a.example/live.mp3"),
            favorite(id: "b", stream: "HTTPS://b.example/live", sortIndex: 1),
            favorite(id: "c", stream: "  ", sortIndex: 2),
            favorite(id: "d", stream: nil, sortIndex: 3),
        ])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.id) == ["a", "b", "c", "d"])
        #expect(favorites.map(\.streamURL) == ["http://a.example/live.mp3", "HTTPS://b.example/live", nil, nil])
    }

    @Test func `artwork that is not https is dropped and the favorite kept`() throws {
        let data = backup([
            favorite(id: "a", artwork: "file:///etc/hosts"),
            favorite(id: "b", artwork: "http://img.example/b.png", sortIndex: 1),
            favorite(id: "c", artwork: "https://img.example/c.png", sortIndex: 2),
        ])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.artworkURL) == [nil, nil, "https://img.example/c.png"])
    }

    @Test func `a favorite needs an ID and a name, and names are trimmed`() throws {
        let data = backup([
            favorite(id: " ", name: "Blank ID"),
            favorite(id: "b", name: "\\t ", sortIndex: 1),
            favorite(id: "c", name: "  KEXP\\n", sortIndex: 2),
        ])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.id) == ["c"])
        #expect(favorites.map(\.name) == ["KEXP"])
    }

    @Test func `order is by sort index then file order, and the first of an ID wins`() throws {
        let data = backup([
            favorite(id: "x", name: "X", sortIndex: 7),
            favorite(id: "y", name: "Y", sortIndex: -1),
            favorite(id: "x", name: "X again", sortIndex: -1),
            favorite(id: "z", name: "Z", sortIndex: -1),
        ])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.id) == ["y", "x", "z"])
        #expect(favorites.map(\.name) == ["Y", "X again", "Z"])
    }

    @Test func `station IDs are trimmed before deduplicating`() throws {
        let data = backup([
            favorite(id: "  kexp\\n", name: "KEXP", sortIndex: 0),
            favorite(id: "kexp", name: "KEXP duplicate", sortIndex: 1),
        ])

        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        #expect(favorites.map(\.id) == ["kexp"])
        #expect(favorites.map(\.name) == ["KEXP"])
    }

    @Test func `a newer schema is refused`() {
        let data = Data(#"{"schemaVersion": 2, "favorites": []}"#.utf8)

        #expect(throws: FavoritesTransferError.unsupportedSchemaVersion(2)) {
            try FavoritesTransferDocument.importableFavorites(from: data)
        }
    }

    @Test func `what an import keeps exports and imports the same`() throws {
        let data = backup([
            favorite(id: "a", name: " A ", stream: "http://a.example/live", artwork: "http://img.example/a.png"),
            favorite(id: "b", stream: nil, artwork: "https://img.example/b.png", sortIndex: -3),
        ])
        let favorites = try FavoritesTransferDocument.importableFavorites(from: data)

        let exported = try FavoritesTransferDocument.encoded(FavoritesTransferDocument(favorites: favorites))

        expectNoDifference(try FavoritesTransferDocument.importableFavorites(from: exported), favorites)
    }
}
