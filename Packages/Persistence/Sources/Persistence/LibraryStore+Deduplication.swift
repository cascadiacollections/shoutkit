import Foundation
import RadioDirectory
import SwiftData

public extension LibraryStore {
    /// Merges rows that share a station ID, leaving one favorite and one recent
    /// per station.
    ///
    /// `stationID` stopped being unique in ``ShoutKitSchemaV2``, because CloudKit
    /// does not support unique attributes. This store never inserts a second
    /// row for a station, but two devices can each add the same one before they
    /// sync, and both rows then arrive. Runs when the store is created; call it
    /// again after remote changes are merged.
    ///
    /// - Returns: The number of rows deleted.
    @discardableResult
    func mergeDuplicateStations() -> Int {
        let deleted = mergeDuplicateFavorites() + mergeDuplicateRecents()
        guard deleted > 0, save(operation: "merge duplicate stations") else { return 0 }
        reloadFavoriteIDs()
        return deleted
    }

    /// Keeps the oldest favorite, at the highest position any copy had.
    ///
    /// Both devices must pick the same row to keep, or each deletes the
    /// other's and the station disappears everywhere once the deletes sync.
    /// That rules out choosing by `sortIndex`: it changes on every reorder, so
    /// a device whose reorder hasn't uploaded yet holds a different value from
    /// the device it is merging with. `createdAt` is set once at insert and
    /// never changes, so it is the same on every device. The list position is
    /// kept by moving the survivor up to the best `sortIndex` among the copies.
    private func mergeDuplicateFavorites() -> Int {
        let descriptor = FetchDescriptor<FavoriteStation>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward), SortDescriptor(\.sortIndex, order: .forward)],
        )
        guard let favorites = fetch(descriptor, operation: "find duplicate favorites") else { return 0 }

        var keepers: [String: FavoriteStation] = [:]
        var deleted = 0
        for favorite in favorites {
            guard let keeper = keepers[favorite.stationID] else {
                keepers[favorite.stationID] = favorite
                continue
            }
            if favorite.sortIndex < keeper.sortIndex {
                keeper.sortIndex = favorite.sortIndex
            }
            context.delete(favorite)
            deleted += 1
        }
        return deleted
    }

    /// Collapses each station's recents into one row, chosen the same way on
    /// every device (``RecentStation/outranksAsSurvivor(_:)``).
    private func mergeDuplicateRecents() -> Int {
        guard let recents = fetch(FetchDescriptor<RecentStation>(), operation: "find duplicate recents") else {
            return 0
        }

        var deleted = 0
        for group in Dictionary(grouping: recents, by: \.stationID).values where group.count > 1 {
            collapseRecents(group)
            deleted += group.count - 1
        }
        return deleted
    }
}

extension LibraryStore {
    /// Collapses the rows for one station into one and returns it. Deletes the
    /// others without saving. Nil when `recents` is empty.
    ///
    /// The row kept is not the most recently played one. Both devices must
    /// keep the same row, or each deletes the other's and the station drops out
    /// of recents everywhere once the deletes sync, and `playedAt` changes on
    /// every play: a device that played the station again before the other's
    /// row arrived disagrees about which is newest. The kept row is chosen by
    /// `syncID`, which never changes, and then takes the newest play's time and
    /// details, and the sum of the play counts: each row counted plays the
    /// others never saw.
    @discardableResult
    func collapseRecents(_ recents: [RecentStation]) -> RecentStation? {
        guard recents.count > 1 else { return recents.first }
        guard let keeper = recents.min(by: { $0.outranksAsSurvivor($1) }),
              let latest = recents.max(by: { $0.playedAt < $1.playedAt })
        else { return nil }

        let playCount = recents.reduce(0) { $0 + $1.playCount }
        if latest !== keeper {
            keeper.takePlayDetails(from: latest)
        }
        keeper.playCount = playCount
        for recent in recents where recent !== keeper {
            context.delete(recent)
        }
        return keeper
    }
}

extension RecentStation {
    /// Whether the duplicate merge keeps this row rather than `other`.
    ///
    /// The smaller `syncID` wins. A row with one beats a row without, which
    /// was written before ``ShoutKitSchemaV3`` or by a build older than it.
    /// Only when neither has one does it fall back to the later `playedAt`,
    /// the rule every build before version 3 used, which two devices can
    /// disagree on.
    func outranksAsSurvivor(_ other: RecentStation) -> Bool {
        switch (syncID, other.syncID) {
        case let (mine?, theirs?): mine < theirs
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): playedAt > other.playedAt
        }
    }

    /// Copies everything a play writes from `latest`, leaving `syncID` and
    /// `playCount` alone, so the kept row reads as the newest play did.
    func takePlayDetails(from latest: RecentStation) {
        playedAt = latest.playedAt
        isHiddenFromListenNow = latest.isHiddenFromListenNow
        name = latest.name
        genre = latest.genre
        tagsCSV = latest.tagsCSV
        country = latest.country
        codec = latest.codec
        language = latest.language
        clickTrend = latest.clickTrend
        votes = latest.votes
        bitrate = latest.bitrate
        artworkURLString = latest.artworkURLString
        streamURLString = latest.streamURLString
    }
}

public extension RecentStation {
    /// One row per station: the most recently played, so a station that
    /// briefly has two rows (from sync, before ``LibraryStore/mergeDuplicateStations()``
    /// runs) never traps a `Dictionary(uniqueKeysWithValues:)`.
    static func latestByStationID(_ recents: some Sequence<RecentStation>) -> [Station.ID: RecentStation] {
        Dictionary(recents.map { ($0.typedStationID, $0) }) { first, second in
            first.playedAt >= second.playedAt ? first : second
        }
    }
}
