import Foundation
@testable import Playback
import RadioDirectory
import Testing

// After shoutkit-android#383's StreamCandidatesTest.

private func urls(_ count: Int) -> [URL] {
    (1 ... count).compactMap { URL(string: "https://ice\($0).example.com/live") }
}

@Test
func `steps through the entries, then rewinds to the first`() throws {
    var candidates = try #require(StreamCandidates(playlistEntries: urls(3)))
    #expect(candidates.current == urls(3)[0])
    #expect(candidates.next() == urls(3)[1])
    #expect(candidates.next() == urls(3)[2])
    #expect(candidates.next() == nil)
    #expect(candidates.current == urls(3)[0])
    #expect(candidates.next() == urls(3)[1], "the reconnect walks the list again")
}

@Test
func `stays on an entry once it has played`() throws {
    var candidates = try #require(StreamCandidates(playlistEntries: urls(3)))
    _ = candidates.next()
    candidates.markPlayed()
    #expect(candidates.next() == nil)
    #expect(candidates.current == urls(3)[1])
}

@Test
func `a single stream has nothing to fall over to`() throws {
    var single = try StreamCandidates(single: #require(urls(1).first))
    #expect(single.next() == nil)
    #expect(single.isFromPlaylist == false)
    #expect(StreamCandidates(playlistEntries: []) == nil)
}

@Test
func `a playlist that yields no stream stands in for itself`() throws {
    let link = try #require(URL(string: "https://radio.example/listen.pls"))
    let unreachable = StreamCandidates(resolving: link, as: .failed(.unreachable))
    #expect(unreachable.urls == [link])
    #expect(unreachable.isProvisional, "read again on the reconnect")
    for resolution in [PlaylistResolution.notPlaylist, .hls, .failed(.noStream), .failed(.tooLarge), .streams([])] {
        let candidates = StreamCandidates(resolving: link, as: resolution)
        #expect(candidates.urls == [link])
        #expect(candidates.isProvisional == false)
        #expect(candidates.isFromPlaylist == false)
    }
    let streams = StreamCandidates(resolving: link, as: .streams(urls(2)))
    #expect(streams.urls == urls(2))
    #expect(streams.isFromPlaylist)
}
