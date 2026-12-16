import Foundation
import RadioDirectory

/// Supplemental, best-effort resources resolved for a track from an external
/// catalog: album artwork and a link to open the track in Apple Music. Both
/// are independently optional — a lookup may yield one, both, or neither.
public struct TrackResources: Sendable, Equatable {
    public var artworkURL: URL?
    public var appleMusicURL: URL?

    public init(artworkURL: URL? = nil, appleMusicURL: URL? = nil) {
        self.artworkURL = artworkURL
        self.appleMusicURL = appleMusicURL
    }

    /// No resources — the value returned when a lookup fails or is disabled.
    public static let none = TrackResources()
}

/// A track the listener heard on a station, handed to the app layer's local
/// listening-history log. Emitted at parse time (before any Apple Music link
/// is known) and again once resource resolution attaches one.
public struct HeardTrack {
    public let station: Station
    public let track: NowPlayingMetadata
    public let artworkURL: URL?
    public let appleMusicURL: URL?

    public init(station: Station, track: NowPlayingMetadata, artworkURL: URL?, appleMusicURL: URL?) {
        self.station = station
        self.track = track
        self.artworkURL = artworkURL
        self.appleMusicURL = appleMusicURL
    }
}
