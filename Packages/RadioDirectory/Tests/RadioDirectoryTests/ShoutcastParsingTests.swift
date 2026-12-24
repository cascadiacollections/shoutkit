import Foundation
@testable import RadioDirectory
import Testing

@Test
func `parses station XML`() throws {
    let xml = """
    <stationlist>
        <station name="Midnight Jazz" id="1234" genre="Jazz" br="192" lc="42" />
    </stationlist>
    """

    let stations = try ShoutcastXMLParser.parseStations(from: Data(xml.utf8))

    #expect(stations == [
        Station(id: "1234", name: "Midnight Jazz", genre: "Jazz", listenerCount: 42, bitrate: 192),
    ])
}

@Test
func `a SHOUTcast genre gets the caption rules, in the capitals it came in`() throws {
    let xml = """
    <stationlist>
        <station name="A" id="1" genre=" Top 40 " />
        <station name="B" id="2" genre="JPOP" />
        <station name="C" id="3" genre="Misc" />
        <station name="D" id="4" genre="" />
        <station name="E" id="5" />
        <station name="F" id="6" genre="edm" />
        <station name="G" id="7" genre="80s" />
    </stationlist>
    """

    let stations = try ShoutcastXMLParser.parseStations(from: Data(xml.utf8))

    #expect(stations.map(\.genre) == ["Top 40", "JPOP", "Radio", "Radio", "Radio", "EDM", "80s"])
    #expect(stations.allSatisfy { $0.displayGenre == $0.genre })
}

@Test
func `parses genre XML`() throws {
    let xml = """
    <genrelist>
        <genre name="Electronic" count="128" />
    </genrelist>
    """

    let genres = try ShoutcastXMLParser.parseGenres(from: Data(xml.utf8))

    #expect(genres == [
        Genre(name: "Electronic", stationCount: 128),
    ])
}

@Test
func `extracts first PLS stream URL`() throws {
    let playlist = """
    [playlist]
    NumberOfEntries=2
    File1=http://stream.example.com/live
    Title1=Example Stream
    """

    let url = try PlaylistParser.firstStreamURL(in: playlist)

    #expect(url.absoluteString == "http://stream.example.com/live")
}

@Test
func `resolves relative PLS stream URL against playlist URL`() throws {
    let playlist = """
    [playlist]
    NumberOfEntries=2
    File1=/live
    File2=https://fallback.example.com/live
    """
    let playlistURL = try #require(URL(string: "https://directory.example.com/tunein-station.pls?id=1234"))

    let url = try PlaylistParser.firstStreamURL(in: playlist, playlistURL: playlistURL)

    #expect(url.absoluteString == "https://directory.example.com/live")
}

@Test
func `extracts first M 3 U stream URL`() throws {
    let playlist = """
    #EXTM3U
    #EXTINF:-1,Example Stream
    https://stream.example.com/live.m3u8
    """

    let url = try PlaylistParser.firstStreamURL(in: playlist)

    #expect(url.absoluteString == "https://stream.example.com/live.m3u8")
}

@Test
func `extracts uppercase scheme from raw M 3 U fallback`() throws {
    let playlist = """
    #EXTM3U
    HTTP://stream.example.com/live.mp3
    """

    let url = try PlaylistParser.firstStreamURL(in: playlist)

    #expect(url.absoluteString.lowercased() == "http://stream.example.com/live.mp3")
}

// MARK: - Found by fuzzing

/// `URL(string:)` reads `http:/live.mp3` and `http:live.mp3` as URLs with a
/// scheme and no host. They were returned as the station's stream.
@Test(arguments: [
    "#EXTM3U\nhttp:/live.mp3\nhttp://stream.example.com/live\n",
    "[playlist]\nFile1=http:live.mp3\nFile2=http://stream.example.com/live\n",
    "http:///live.mp3\nhttp://stream.example.com/live\n",
])
func `skips a playlist entry that names no host`(playlist: String) throws {
    let playlistURL = try #require(URL(string: "https://yp.example.com/tunein.pls"))

    for base in [nil, playlistURL] {
        let url = try PlaylistParser.firstStreamURL(in: playlist, playlistURL: base)
        #expect(url.absoluteString == "http://stream.example.com/live")
    }
}

@Test
func `a playlist of only host-less entries is empty`() throws {
    let playlistURL = try #require(URL(string: "https://yp.example.com/tunein.pls"))

    #expect(throws: RadioDirectoryError.emptyPlaylist) {
        try PlaylistParser.firstStreamURL(in: "#EXTM3U\nhttp:live.mp3\n", playlistURL: playlistURL)
    }
}

/// The name was checked before clean-up, so one that is only a clutter tag
/// became a station with an empty name.
@Test
func `skips a station whose name cleans up to nothing`() throws {
    let xml = """
    <stationlist>
        <station name="[HD]" id="1" genre="Jazz" />
        <station name="Midnight_Jazz (128k)" id="2" genre="Jazz" />
    </stationlist>
    """

    let stations = try ShoutcastXMLParser.parseStations(from: Data(xml.utf8))

    #expect(stations.map(\.name) == ["Midnight Jazz"])
}

// Found by the fuzz target `shoutcast-xml`: the directory's attribute values
// reached the station list as they came.

@Test
func `a SHOUTcast station with a blank ID is dropped, and an ID is listed once`() throws {
    let xml = """
    <stationlist>
        <station name="No ID" id="" />
        <station name="Blank ID" id=" &#9;" />
        <station name="First" id=" 77 " lc="3" />
        <station name="Second" id="77" lc="5" />
    </stationlist>
    """

    let stations = try ShoutcastXMLParser.parseStations(from: Data(xml.utf8))

    #expect(stations.map(\.id) == ["77"])
    #expect(stations.map(\.name) == ["First"])
}

@Test
func `a SHOUTcast count below zero is no count, and a zero bitrate is unknown`() throws {
    let xml = """
    <stationlist>
        <station name="Negative" id="1" lc="-5" br="-128" />
        <station name="Zero" id="2" lc="0" br="0" />
        <station name="Fallback" id="3" lc="-1" listeners="12" br=" 64 " />
    </stationlist>
    """

    let stations = try ShoutcastXMLParser.parseStations(from: Data(xml.utf8))

    #expect(stations.map(\.listenerCount) == [0, 0, 12])
    #expect(stations.map(\.bitrate) == [nil, nil, 64])
}

@Test
func `SHOUTcast genre names are trimmed, blank ones dropped, and each listed once`() throws {
    let xml = """
    <genrelist>
        <genre name=" Jazz " count="12" />
        <genre name="&#9;" count="3" />
        <genre name="Jazz" count="4" />
        <genre name="Talk" count="-2" />
    </genrelist>
    """

    let genres = try ShoutcastXMLParser.parseGenres(from: Data(xml.utf8))

    #expect(genres == [Genre(name: "Jazz", stationCount: 12), Genre(name: "Talk", stationCount: nil)])
}
