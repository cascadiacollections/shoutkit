import Foundation
@testable import RadioDirectory
import Testing

private func decodeStations(_ json: String) throws -> [RadioBrowserStation] {
    try JSONDecoder().decode([RadioBrowserStation].self, from: Data(json.utf8))
}

@Test
func `decodes radio browser station JSON`() throws {
    let json = """
    [{
        "stationuuid": "6a7508a9-27ab-11e8-91bf-52543be04c81",
        "name": "KEXP 90.3 Seattle, WA",
        "url": "http://live-mp3-128.kexp.org/kexp128.mp3",
        "url_resolved": "http://live-mp3-128.kexp.org/kexp128.mp3",
        "favicon": "http://www.kexp.org/static/assets/img/favicon-32x32.png",
        "tags": "alternative rock,indie,live",
        "country": "The United States Of America",
        "codec": "MP3",
        "language": "english",
        "bitrate": 128,
        "clickcount": 26,
        "clicktrend": 7,
        "votes": 42
    }]
    """

    let stations = try decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:))

    #expect(stations.count == 1)
    let station = try #require(stations.first)
    #expect(station.id == "6a7508a9-27ab-11e8-91bf-52543be04c81")
    #expect(station.name == "KEXP 90.3 Seattle, WA")
    #expect(station.genre == "Alternative Rock")
    #expect(station.tags == ["alternative rock", "indie", "live"])
    #expect(station.country == "The United States Of America")
    #expect(station.codec == "MP3")
    #expect(station.language == "english")
    #expect(station.bitrate == 128)
    #expect(station.clickTrend == 7)
    #expect(station.votes == 42)
    #expect(station.preferredStreamURL?.absoluteString == "http://live-mp3-128.kexp.org/kexp128.mp3")
}

@Test
func `falls back to raw URL when resolved is empty`() throws {
    let json = """
    [{
        "stationuuid": "445cbb3a-1c4e-49aa-a268-f5b6acfa8f2e",
        "name": "Fallback FM",
        "url": "https://stream.example.com/live.aac",
        "url_resolved": "",
        "tags": "",
        "bitrate": 0
    }]
    """

    let station = try #require(decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:)).first)

    #expect(station.preferredStreamURL?.absoluteString == "https://stream.example.com/live.aac")
    // bitrate 0 means "unknown" in Radio-Browser, not zero kbps.
    #expect(station.bitrate == nil)
}

@Test
func `drops stations without name or stream URL`() throws {
    let json = """
    [
        {"stationuuid": "a", "name": "  ", "url": "https://stream.example.com/a"},
        {"stationuuid": "d", "name": "[HD]", "url": "https://stream.example.com/d"},
        {"stationuuid": "b", "name": "No Stream", "url": "", "url_resolved": ""},
        {"stationuuid": "c", "name": "Keeper", "url": "https://stream.example.com/c"}
    ]
    """

    let stations = try decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:))

    #expect(stations.map(\.name) == ["Keeper"])
}

@Test
func `drops stations whose stream URL a backup would refuse`() throws {
    // Each is refused when a favorites backup is restored, so a station saved
    // from one of these records could be played but not restored. The record
    // is dropped like a nameless one; the rest of the list is kept.
    let json = """
    [
        {"stationuuid": "a", "name": "Undecodable Punycode", "url": "https://xn--a.example/live"},
        {"stationuuid": "b", "name": "Escaped Host", "url": "http://%41.example/live"},
        {"stationuuid": "c", "name": "No Host", "url": "http:///live"},
        {"stationuuid": "d", "name": "Other Scheme", "url": "ftp://stream.example.com/live"},
        {"stationuuid": "e", "name": "Relative", "url": "stream.example.com/live"},
        {"stationuuid": "f", "name": "Bad Resolved", "url": "https://x.example/f", "url_resolved": "http://"},
        {"stationuuid": "g", "name": "Keeper", "url": "https://stream.example.com/g"},
        {"stationuuid": "h", "name": "IDN Keeper", "url": "https://xn--bcher-kva.example/h"}
    ]
    """

    let stations = try decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:))

    #expect(stations.map(\.name) == ["Keeper", "IDN Keeper"])
    for station in stations {
        let stream = try #require(station.preferredStreamURL)
        #expect(StreamPlaylists.stationURL(from: stream.absoluteString) == stream)
        #expect((try? CustomStation.streamURL(from: stream.absoluteString)) != nil)
    }
}

@Test
func `genre falls back to country then placeholder`() throws {
    let json = """
    [
        {"stationuuid":"a","name":"Tagged","url":"https://x.example/a","tags":"jazz,smooth","country":"France"},
        {"stationuuid":"b","name":"Country Only","url":"https://x.example/b","tags":"","country":"France"},
        {"stationuuid":"c","name":"Bare","url":"https://x.example/c"}
    ]
    """

    let stations = try decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:))

    #expect(stations.map(\.genre) == ["Jazz", "France", "Radio"])
}

@Test
func `genre is the first tag that is one, and the country when none is`() throws {
    let json = """
    [
        {"stationuuid":"a","name":"Classic Vinyl HD","url":"https://x.example/a",
         "tags":"1930,1940,1950,1960,beautiful music,big band,hd,jazz","country":"The United States Of America"},
        {"stationuuid":"b","name":"Radio Paradise","url":"https://x.example/b","state":"California",
         "tags":"california,eclectic,free,internet","country":"The United States Of America"},
        {"stationuuid":"c","name":"Hard Rock Radio","url":"https://x.example/c","tags":"1980s,1990s,hard rock"},
        {"stationuuid":"d","name":".977 80s","url":"https://x.example/d","tags":"1980s"},
        {"stationuuid":"e","name":"Dance Wave","url":"https://x.example/e","tags":"edm,uk garage"},
        {"stationuuid":"f","name":"Noise","url":"https://x.example/f","tags":"usa,english,hd,128","country":"France"},
        {"stationuuid":"g","name":"All Noise, Nowhere","url":"https://x.example/g","tags":"aac,radio"},
        {"stationuuid":"h","name":"State Is A Number","url":"https://x.example/h","tags":"jazz","state":7}
    ]
    """

    let stations = try decodeStations(json).compactMap(RadioBrowserDirectoryClient.station(from:))

    #expect(stations.map(\.genre) == [
        "Beautiful Music", "Eclectic", "Hard Rock", "1980s", "EDM", "France", "Radio", "Jazz",
    ])
    // The tags themselves are untouched: filters and search still match on them.
    #expect(stations[0].tags?.first == "1930")
}

@Test
func `upgrades insecure favicons and drops empty ones`() {
    #expect(
        RadioBrowserDirectoryClient.artworkURL(from: "http://example.com/icon.png")?.absoluteString
            == "https://example.com/icon.png",
    )
    #expect(
        RadioBrowserDirectoryClient.artworkURL(from: "HTTP://example.com:8080/icon.png")?.absoluteString
            == "https://example.com/icon.png",
    )
    #expect(
        RadioBrowserDirectoryClient.artworkURL(from: "https://example.com/icon.png")?.absoluteString
            == "https://example.com/icon.png",
    )
    #expect(RadioBrowserDirectoryClient.artworkURL(from: "") == nil)
    #expect(RadioBrowserDirectoryClient.artworkURL(from: nil) == nil)
}

@Test(arguments: [
    "file:///etc/passwd",
    "javascript:alert(1)",
    "data:image/png;base64,iVBORw0KGgo=",
    "ftp://example.com/icon.png",
    "favicon.ico",
    "/static/icon.png",
    "//example.com/icon.png",
    "https://",
    "http://",
    "https:///icon.png",
    "https://xn--a.example/icon.png",
    "http://%41.example/icon.png",
])
func `drops non-web, relative, hostless, and invalid-host favicons`(favicon: String) {
    #expect(RadioBrowserDirectoryClient.artworkURL(from: favicon) == nil)
}

@Test
func `decodes tag list into genres`() throws {
    let json = """
    [{"name": "pop", "stationcount": 5767}, {"name": "  ", "stationcount": 3}]
    """

    let tags = try JSONDecoder().decode([RadioBrowserTag].self, from: Data(json.utf8))

    #expect(tags.count == 2)
    #expect(tags[0].name == "pop")
    #expect(tags[0].stationcount == 5767)
}
