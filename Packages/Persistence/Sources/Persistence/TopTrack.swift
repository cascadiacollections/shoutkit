import Foundation

/// How far back a Top Tracks report looks. `nil` from ``since(from:)`` means
/// "no lower bound" — the whole retained history.
public enum TopTracksTimeframe: String, CaseIterable, Identifiable, Sendable {
    case week
    case month
    case allTime

    public var id: String {
        rawValue
    }

    public func since(from now: Date = .now) -> Date? {
        switch self {
        case .week:
            Calendar.current.date(byAdding: .day, value: -7, to: now)
        case .month:
            Calendar.current.date(byAdding: .month, value: -1, to: now)
        case .allTime:
            nil
        }
    }
}

/// One row of a "most played" report: a (title, artist) pair collapsed across
/// every ``RecentlyHeardTrack`` row that matches it, with a play count and the
/// most recently seen cover art / Apple Music link.
public struct TopTrack: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let artist: String
    public let playCount: Int
    public let lastHeardAt: Date
    public let artworkURLString: String?
    public let appleMusicURLString: String?

    public var artworkURL: URL? {
        artworkURLString.flatMap(URL.init(string:))
    }

    public var appleMusicURL: URL? {
        appleMusicURLString.flatMap(URL.init(string:))
    }
}

/// Aggregates local listening history into a "most played" ranking.
///
/// Pure and free of SwiftData: it operates on the array a `@Query` already
/// hands the view, so a Top Tracks screen recomputes reactively for free
/// whenever `RecentlyHeardTrack` rows change, with no separate fetch/store
/// plumbing to keep in sync.
public enum TopTracksAggregator {
    /// - Parameters:
    ///   - tracks: Recently heard rows, in any order.
    ///   - timeframe: How far back to look; `.allTime` considers every row.
    ///   - limit: Maximum rows to return, most-played first.
    ///   - now: Injectable for deterministic tests.
    /// - Returns: Rows sorted by play count descending, ties broken by most
    ///   recently heard. A track needs both a title and an artist to be
    ///   counted — one-sided ICY metadata can't be matched across plays.
    public static func aggregate(
        _ tracks: [RecentlyHeardTrack],
        timeframe: TopTracksTimeframe,
        limit: Int = 20,
        now: Date = .now,
    ) -> [TopTrack] {
        guard limit > 0 else { return [] }
        let since = timeframe.since(from: now)
        var buckets: [String: Bucket] = [:]

        for track in tracks {
            guard let title = track.title, let artist = track.artist,
                  title.isEmpty == false, artist.isEmpty == false else { continue }
            if let since, track.heardAt < since {
                continue
            }

            // Prefix the title's length so a separator inside either field
            // cannot collide with the separator between fields. Normalize before
            // counting bytes so equivalent Unicode spellings still group together.
            let normalizedTitle = title.lowercased().precomposedStringWithCanonicalMapping
            let key = "\(normalizedTitle.utf8.count):\(normalizedTitle)\u{1F}\(artist.lowercased())"
            if var existing = buckets[key] {
                existing.merge(track, title: title, artist: artist)
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(id: key, title: title, artist: artist, track: track)
            }
        }

        let ranked = buckets.values.sorted { lhs, rhs in
            lhs.playCount == rhs.playCount ? lhs.lastHeardAt > rhs.lastHeardAt : lhs.playCount > rhs.playCount
        }
        return ranked.prefix(limit).map(\.topTrack)
    }
}

private struct Bucket {
    let id: String
    var title: String
    var artist: String
    var playCount: Int
    var lastHeardAt: Date
    var artworkURLString: String?
    var artworkHeardAt: Date?
    var appleMusicURLString: String?
    var appleMusicHeardAt: Date?

    init(id: String, title: String, artist: String, track: RecentlyHeardTrack) {
        self.id = id
        self.title = title
        self.artist = artist
        playCount = 1
        lastHeardAt = track.heardAt
        artworkURLString = track.artworkURLString
        artworkHeardAt = track.artworkURLString == nil ? nil : track.heardAt
        appleMusicURLString = track.appleMusicURLString
        appleMusicHeardAt = track.appleMusicURLString == nil ? nil : track.heardAt
    }

    mutating func merge(_ track: RecentlyHeardTrack, title: String, artist: String) {
        playCount += 1
        if track.heardAt > lastHeardAt {
            self.title = title
            self.artist = artist
            lastHeardAt = track.heardAt
        }
        if let artwork = track.artworkURLString, artworkHeardAt.map({ track.heardAt > $0 }) ?? true {
            artworkURLString = artwork
            artworkHeardAt = track.heardAt
        }
        if let appleMusic = track.appleMusicURLString, appleMusicHeardAt.map({ track.heardAt > $0 }) ?? true {
            appleMusicURLString = appleMusic
            appleMusicHeardAt = track.heardAt
        }
    }

    var topTrack: TopTrack {
        TopTrack(
            id: id,
            title: title,
            artist: artist,
            playCount: playCount,
            lastHeardAt: lastHeardAt,
            artworkURLString: artworkURLString,
            appleMusicURLString: appleMusicURLString,
        )
    }
}
