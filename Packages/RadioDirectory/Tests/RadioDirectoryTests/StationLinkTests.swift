import Foundation
@testable import RadioDirectory
import Testing

struct StationLinkTests {
    @Test
    func `round trips station URL`() {
        let station = Station(
            id: "npr-newscast",
            name: "NPR News Now",
            genre: "News",
            tags: ["Headlines", "Public Radio"],
            country: "US",
            codec: "mp3",
            language: "en",
            listenerCount: 42,
            bitrate: 128,
            clickTrend: 3,
            votes: 12,
            artworkURL: URL(string: "https://example.com/artwork.png"),
            preferredStreamURL: URL(string: "https://example.com/live.mp3"),
        )
        let link = StationLink(station: station, autoPlay: true, presentNowPlaying: false)

        let parsed = StationLink(url: link.url())

        #expect(parsed == link)
    }

    /// Found by the `station-link` fuzz target: a tag that was only a
    /// byte-order mark was kept, written first in the link's `tags`, and
    /// lost when Foundation dropped the BOM decoding it.
    @Test
    func `a byte-order mark is padding in tags and values`() throws {
        let text = "holmdel://station?id=%EF%BB%BFau&name=A&tags=,%EF%BB%BF,rock,%EF%BB%BFjazz%20"
        let url = try #require(URL(string: text))
        let link = try #require(StationLink(url: url))

        #expect(link.station.id == "au")
        #expect(link.station.tags == ["rock", "jazz"])
        #expect(StationLink(url: link.url()) == link)
        #expect(Station.tags(fromCSV: Station.tagsCSV(from: ["\u{FEFF}", "a\u{FEFF}b"])) == ["a\u{FEFF}b"])
    }

    @Test
    func `omits cleartext remote UR ls when building link URL`() {
        let station = Station(
            id: "kexp",
            name: "KEXP",
            genre: "Indie",
            listenerCount: 0,
            artworkURL: URL(string: "http://example.com/artwork.png"),
            preferredStreamURL: URL(string: "http://example.com/live.mp3"),
        )
        let link = StationLink(station: station)
        let url = link.url()

        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        #expect(queryItems.contains(where: { $0.name == "streamURL" }) == false)
        #expect(queryItems.contains(where: { $0.name == "artworkURL" }) == false)
    }

    @Test
    func `parses minimal station links`() throws {
        let url = try #require(URL(string: "holmdel://station?name=KEXP&streamURL=https://example.com/live.mp3"))

        let parsed = StationLink(url: url)

        #expect(parsed?.station.id == "https://example.com/live.mp3")
        #expect(parsed?.station.name == "KEXP")
        #expect(parsed?.station.genre == "")
        #expect(parsed?.station.preferredStreamURL == URL(string: "https://example.com/live.mp3"))
        #expect(parsed?.autoPlay == true)
        #expect(parsed?.presentNowPlaying == true)
    }

    @Test
    func `parses play route with explicit flags`() throws {
        let url = try #require(URL(string: "holmdel://play?id=kexp&name=KEXP&autoPlay=0&presentNowPlaying=false"))

        let parsed = StationLink(url: url)

        #expect(parsed?.station.id == "kexp")
        #expect(parsed?.autoPlay == false)
        #expect(parsed?.presentNowPlaying == false)
    }

    @Test(arguments: [
        // Only the registered app scheme routes; universal-link-style URLs are
        // not configured (no associated domains) and must not parse.
        "https://example.com/station?id=kexp&name=KEXP",
        "file:///station?id=kexp&name=KEXP",
        // Unknown route hosts must not parse. `welcome` is a genre preset
        // handled before this parser, and must not become a station.
        "holmdel://settings?id=kexp&name=KEXP",
        "holmdel://welcome?genre=rock",
        // A station identified only by a cleartext stream URL has no usable
        // id or playable stream, so the whole link is rejected.
        "holmdel://station?name=KEXP&streamURL=http://example.com/live.mp3",
        // No id and no name.
        "holmdel://station?genre=News",
    ])
    func `rejects untrusted or malformed links`(urlString: String) throws {
        let url = try #require(URL(string: urlString))

        #expect(StationLink(url: url) == nil)
    }

    @Test
    func `drops cleartext remote UR ls but keeps identified station`() throws {
        let url = try #require(URL(
            string: "holmdel://station?id=kexp&streamURL=http://x.example/s.mp3&artworkURL=http://x.example/a.png",
        ))

        let parsed = StationLink(url: url)

        #expect(parsed?.station.id == "kexp")
        #expect(parsed?.station.preferredStreamURL == nil)
        #expect(parsed?.station.artworkURL == nil)
    }

    @Test(arguments: [
        // A punycode label that does not decode, and a percent escape in the
        // host (`%2541` is `%41` once the query is read): a favorites backup
        // refuses both, so a station saved from the link would not restore.
        "https://xn--a.example/live",
        "https://%2541.example/live",
        "https://",
        "https:live.example/x",
    ])
    func `drops remote UR ls a backup would refuse`(remote: String) throws {
        let url = try #require(URL(string: "holmdel://station?id=kexp&streamURL=\(remote)&artworkURL=\(remote)"))

        let parsed = StationLink(url: url)

        #expect(parsed?.station.id == "kexp")
        #expect(parsed?.station.preferredStreamURL == nil)
        #expect(parsed?.station.artworkURL == nil)
    }

    @Test
    func `round trips handoff user info`() {
        let station = Station(
            id: "kexp",
            name: "KEXP",
            genre: "Indie",
            tags: ["Seattle", "Alternative"],
            country: "US",
            codec: "mp3",
            language: "en",
            listenerCount: 1234,
            bitrate: 128,
            clickTrend: 9,
            votes: 88,
            artworkURL: URL(string: "https://example.com/artwork.png"),
            preferredStreamURL: URL(string: "https://example.com/live.mp3"),
        )
        let link = StationLink(station: station, autoPlay: false, presentNowPlaying: true)

        let parsed = StationLink(handoffUserInfo: link.handoffUserInfo)

        #expect(parsed == link)
    }

    @Test
    func `rejects handoff user info with mismatched station ID`() {
        let station = Station(
            id: "kexp",
            name: "KEXP",
            genre: "Indie",
            listenerCount: 1,
            preferredStreamURL: URL(string: "https://example.com/live.mp3"),
        )
        let link = StationLink(station: station)
        var userInfo = link.handoffUserInfo
        userInfo["stationID"] = "kcrw"

        #expect(StationLink(handoffUserInfo: userInfo) == nil)
    }
}
