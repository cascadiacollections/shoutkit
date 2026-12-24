import Foundation
@testable import Persistence
import Testing

struct TopTracksAggregatorTests {
    private func track(
        title: String?,
        artist: String?,
        heardAt: Date,
        artworkURLString: String? = nil,
        appleMusicURLString: String? = nil,
    ) -> RecentlyHeardTrack {
        RecentlyHeardTrack(
            stationID: "kexp",
            stationName: "KEXP",
            title: title,
            artist: artist,
            heardAt: heardAt,
            appleMusicURLString: appleMusicURLString,
            artworkURLString: artworkURLString,
        )
    }

    @Test func `counts repeated plays of the same track`() {
        let now = Date()
        let tracks = [
            track(title: "Song", artist: "Band", heardAt: now),
            track(title: "Song", artist: "Band", heardAt: now.addingTimeInterval(-60)),
            track(title: "Other", artist: "Band", heardAt: now.addingTimeInterval(-120)),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.count == 2)
        #expect(top.first?.title == "Song")
        #expect(top.first?.playCount == 2)
    }

    @Test func `matching is case insensitive on title and artist`() {
        let now = Date()
        let tracks = [
            track(title: "Song", artist: "Band", heardAt: now),
            track(title: "SONG", artist: "band", heardAt: now.addingTimeInterval(-60)),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.count == 1)
        #expect(top.first?.playCount == 2)
    }

    @Test func `a separator in metadata does not merge different title and artist pairs`() {
        let now = Date()
        let tracks = [
            track(title: "Médley\u{1F}Reprise", artist: "Band", heardAt: now),
            track(title: "Médley", artist: "Reprise\u{1F}Band", heardAt: now.addingTimeInterval(-1)),
            track(title: "ME\u{0301}DLEY\u{1F}REPRISE", artist: "band", heardAt: now.addingTimeInterval(-2)),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.map(\.title) == ["Médley\u{1F}Reprise", "Médley"])
        #expect(top.map(\.artist) == ["Band", "Reprise\u{1F}Band"])
        #expect(top.map(\.playCount) == [2, 1])
        #expect(Set(top.map(\.id)).count == 2)
    }

    @Test func `tracks missing title or artist are excluded`() {
        let now = Date()
        let tracks = [
            track(title: "Song", artist: nil, heardAt: now),
            track(title: nil, artist: "Band", heardAt: now),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.isEmpty)
    }

    @Test func `timeframe excludes plays outside the window`() {
        let now = Date()
        let tracks = [
            track(title: "Recent", artist: "Band", heardAt: now.addingTimeInterval(-3600)),
            track(title: "Old", artist: "Band", heardAt: now.addingTimeInterval(-60 * 60 * 24 * 30)),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .week, now: now)

        #expect(top.map(\.title) == ["Recent"])
    }

    @Test func `most recent artwork wins when plays disagree`() {
        let now = Date()
        let olderArt = "https://example.com/old.jpg"
        let newerArt = "https://example.com/new.jpg"
        let tracks = [
            track(title: "Song", artist: "Band", heardAt: now, artworkURLString: newerArt),
            track(title: "Song", artist: "Band", heardAt: now.addingTimeInterval(-60), artworkURLString: olderArt),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.first?.artworkURLString == newerArt)
    }

    @Test func `sorts by play count then recency`() {
        let now = Date()
        let tracks = [
            track(title: "Once", artist: "Band", heardAt: now),
            track(title: "Twice", artist: "Band", heardAt: now.addingTimeInterval(-60)),
            track(title: "Twice", artist: "Band", heardAt: now.addingTimeInterval(-120)),
        ]

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, now: now)

        #expect(top.map(\.title) == ["Twice", "Once"])
    }

    @Test func `limit caps the returned row count`() {
        let now = Date()
        let tracks = (0 ..< 5).map { index in
            track(title: "Song \(index)", artist: "Band", heardAt: now.addingTimeInterval(TimeInterval(-index)))
        }

        let top = TopTracksAggregator.aggregate(tracks, timeframe: .allTime, limit: 2, now: now)

        #expect(top.count == 2)
    }

    @Test func `most recent artwork and apple music link win regardless of input order`() {
        let now = Date()
        let oldest = track(
            title: "Song",
            artist: "Band",
            heardAt: now.addingTimeInterval(-120),
            artworkURLString: "https://example.com/old.jpg",
            appleMusicURLString: "https://music.apple.com/old",
        )
        let middle = track(
            title: "Song",
            artist: "Band",
            heardAt: now.addingTimeInterval(-60),
            artworkURLString: "https://example.com/mid.jpg",
            appleMusicURLString: "https://music.apple.com/mid",
        )
        let newestWithoutMetadata = track(
            title: "Song",
            artist: "Band",
            heardAt: now,
            artworkURLString: nil,
            appleMusicURLString: nil,
        )

        let top = TopTracksAggregator.aggregate(
            [newestWithoutMetadata, oldest, middle],
            timeframe: .allTime,
            now: now,
        )

        #expect(top.count == 1)
        #expect(top.first?.artworkURLString == "https://example.com/mid.jpg")
        #expect(top.first?.appleMusicURLString == "https://music.apple.com/mid")
        #expect(top.first?.lastHeardAt == now)
        #expect(top.first?.playCount == 3)
    }

    @Test func `non-positive limit returns empty without trapping`() {
        let now = Date()
        let tracks = [track(title: "Song", artist: "Band", heardAt: now)]

        #expect(TopTracksAggregator.aggregate(tracks, timeframe: .allTime, limit: 0, now: now).isEmpty)
        #expect(TopTracksAggregator.aggregate(tracks, timeframe: .allTime, limit: -1, now: now).isEmpty)
    }
}
