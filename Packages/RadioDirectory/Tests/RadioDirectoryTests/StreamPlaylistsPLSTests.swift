@testable import RadioDirectory
import Testing

// MARK: - PLS

@Test
func `reads a SomaFM playlist in order`() throws {
    #expect(try PlaylistParsers.parsePLS(playlistFixture("somafm-groovesalad.pls")) == [
        "https://ice1.somafm.com/groovesalad-128-mp3",
        "https://ice2.somafm.com/groovesalad-128-mp3",
        "https://ice4.somafm.com/groovesalad-128-mp3",
        "https://ice5.somafm.com/groovesalad-128-mp3",
        "https://ice6.somafm.com/groovesalad-128-mp3",
    ])
}

@Test
func `reads mixed-case keys, CRLF, and out-of-order numbers`() throws {
    #expect(try PlaylistParsers.parsePLS(playlistFixture("shoutcast-tunein.pls")) == [
        "http://203.0.113.10:8000/;stream.nsv",
        "http://203.0.113.20:8010/stream",
        "http://203.0.113.30:8000/",
    ])
}

@Test
func `ignores titles, lengths and blank entries`() {
    #expect(PlaylistParsers.parsePLS("[playlist]\nTitle1=http://not.example/\nFile1=\nFile2= x ") == ["x"])
}

@Test
func `reads PLS entries only from the playlist section`() throws {
    let text = """
    [metadata]
    File1=https://radio.example/preview
      [Playlist]
    File3=https://radio.example/backup
    File2=https://radio.example/live
    [archive]
    File4=https://radio.example/old
    """
    #expect(try entries(text) == ["https://radio.example/live", "https://radio.example/backup"])
}

@Test
func `detects the PLS section after a comment and another section`() throws {
    let text = """
    ; Station directory export
    [metadata]
    Title=Radio Example
      [Playlist]
    \u{00A0}File1=https://radio.example/live
    """
    #expect(try entries(text) == ["https://radio.example/live"])
}

@Test
func `keeps supporting headerless PLS entries`() throws {
    #expect(try entries("File2=https://radio.example/backup\nFile1=https://radio.example/live") == [
        "https://radio.example/live",
        "https://radio.example/backup",
    ])
}
