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

    /// Keeps the most recently played row and adds the play counts of the
    /// others to it: each row counted plays the other never saw.
    private func mergeDuplicateRecents() -> Int {
        let descriptor = FetchDescriptor<RecentStation>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)],
        )
        guard let recents = fetch(descriptor, operation: "find duplicate recents") else { return 0 }

        var keepers: [String: RecentStation] = [:]
        var deleted = 0
        for recent in recents {
            guard let keeper = keepers[recent.stationID] else {
                keepers[recent.stationID] = recent
                continue
            }
            keeper.playCount += recent.playCount
            context.delete(recent)
            deleted += 1
        }
        return deleted
    }
}

extension LibraryStore {
    /// Collapses the rows for one station into the most recently played,
    /// adding the others' play counts to it, and returns that row. Deletes the
    /// others without saving. Nil when `recents` is empty.
    func collapseRecents(_ recents: [RecentStation]) -> RecentStation? {
        guard let keeper = recents.max(by: { $0.playedAt < $1.playedAt }) else { return nil }
        for recent in recents where recent !== keeper {
            keeper.playCount += recent.playCount
            context.delete(recent)
        }
        return keeper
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
