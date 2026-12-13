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
