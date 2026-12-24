import RadioDirectory

/// Which popular stations Listen Now's grid shows under the Recently Played
/// shelf: the directory's list, minus the stations the shelf already shows.
///
/// The shelf and the grid are both drawn from stations the listener is likely
/// to want, so they overlap: whatever was played from the grid yesterday is at
/// the front of the shelf today and still near the top of the grid. The grid is
/// the screen's discovery space, and a tile repeating one that is visible a few
/// points above it discovers nothing.
///
/// Stations are matched on ``Station/id``, the identity the rest of the app
/// uses to equate a recent with a directory station (playback phase, the
/// favorite set, `RecentStation.latestByStationID`). Not on name, which several
/// stations share, and not on stream URL, which a recent stores as a snapshot
/// the directory's own value can drift from. A station added by URL has a
/// `custom-` id no directory issues, so it never removes a directory station.
/// The cost is the other way round and is the safe one: a station listed twice
/// by a directory under two ids is still shown twice.
///
/// `nonisolated` because this package defaults to the main actor and this is a
/// pure value the host tests use from a nonisolated suite.
public nonisolated struct PopularStationsFilter: Equatable, Sendable {
    /// The fewest stations a filtered grid may hold: two rows of three, the
    /// grid's narrowest layout on a phone.
    ///
    /// Below this the grid stops reading as a section, and at zero the screen
    /// would have a "Popular Stations" header over nothing. So when removing
    /// the shelf's stations would leave fewer than this, nothing is removed.
    /// All or nothing rather than topping up with some of the removed
    /// stations: a partial list would need a rule for which repeats come back.
    /// With 24 popular stations and a shelf of at most five this only happens
    /// when the directory's answer is short.
    public static let minimumCount = 6

    /// The shelf as it was the last time the screen settled.
    ///
    /// Only these can be removed from the grid. A station played from the grid
    /// joins the shelf at once, and removing its tile then would slide the next
    /// station under the listener's finger, where a second tap meant as pause
    /// starts something else. It stays in the grid until the next ``settle(shelf:)``.
    public private(set) var settledShelfIDs: Set<Station.ID> = []

    /// Stations the listener has dismissed from the shelf since it settled.
    public private(set) var dismissedIDs: Set<Station.ID> = []

    public init() {}

    /// Records the shelf. Call when the grid is not being touched: when the
    /// screen appears, on a pull to refresh, on returning to the app, when the
    /// grid is swapped for a genre's and back.
    public mutating func settle(shelf: some Sequence<Station.ID>) {
        settledShelfIDs = Set(shelf)
        dismissedIDs = []
    }

    /// The listener removed a station from the shelf. It is no longer on
    /// screen, so its tile comes back to the grid. Their finger is on the
    /// shelf's menu at that moment, not on the grid.
    public mutating func dismiss(_ id: Station.ID) {
        dismissedIDs.insert(id)
    }

    /// The dismissal was undone: the station is on the shelf again.
    public mutating func restore(_ id: Station.ID) {
        dismissedIDs.remove(id)
    }

    /// `popular` without the stations that were on the shelf when it settled,
    /// other than the ones dismissed since.
    ///
    /// Deliberately not "the stations on the shelf now". A play from the grid
    /// with the shelf full pushes the oldest station off it, and a recent can
    /// arrive from another device at any moment. If leaving the shelf brought
    /// a tile back, either would insert one above the tile being tapped, which
    /// is the shift ``settledShelfIDs`` exists to prevent. The cost is that a
    /// station pushed off the shelf is on neither until the next settle.
    public func stations(from popular: [Station]) -> [Station] {
        Self.stations(popular, excluding: settledShelfIDs.subtracting(dismissedIDs))
    }

    /// `shelf` without the entries that joined it after it settled: what to
    /// draw when the shelf is a column of rows over the popular rows, as it is
    /// at the accessibility text sizes.
    ///
    /// A carousel has one height however many stations it holds. A column
    /// grows by a row for each, and a play from the popular rows adds one: the
    /// row that was tapped moves down and the one above it is under the finger.
    /// The same rule keeps a dismissal from pulling in the station the column
    /// had no room for, which the grid was never told to leave out. A station
    /// that arrives this way is on the shelf at the next ``settle(shelf:)``.
    public func settledEntries<Entry>(of shelf: [Entry], id: (Entry) -> Station.ID) -> [Entry] {
        shelf.filter { settledShelfIDs.contains(id($0)) }
    }

    /// `popular` in its own order, without the stations in `shelf`, unless that
    /// leaves fewer than ``minimumCount``, in which case `popular` unchanged.
    ///
    /// Nothing else about the list changes: a station the directory returned
    /// twice is still there twice, so an empty shelf returns exactly `popular`.
    public static func stations(_ popular: [Station], excluding shelf: Set<Station.ID>) -> [Station] {
        guard shelf.isEmpty == false else { return popular }
        let remaining = popular.filter { shelf.contains($0.id) == false }
        return remaining.count < minimumCount ? popular : remaining
    }
}
