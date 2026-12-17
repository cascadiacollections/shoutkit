import Foundation

extension FavoritesTransferDocument.Favorite {
    init(favorite: FavoriteStation) {
        self.init(
            id: favorite.stationID,
            name: favorite.name,
            streamURL: favorite.streamURLString,
            genre: favorite.genre,
            artworkURL: favorite.artworkURLString,
            sortIndex: favorite.sortIndex,
        )
    }
}

@MainActor
public extension LibraryStore {
    func exportFavoritesJSONData() throws -> Data {
        let document = FavoritesTransferDocument(
            favorites: orderedFavorites().map(FavoritesTransferDocument.Favorite.init(favorite:)),
        )

        return try FavoritesTransferDocument.encoded(document)
    }

    func importFavoritesJSONData(_ data: Data) throws -> FavoritesImportResult {
        let sortedImportedFavorites = try FavoritesTransferDocument.importableFavorites(from: data)

        let existingFavorites = orderedFavorites()
        var existingIDs = Set(existingFavorites.map(\.stationID))
        let nextSortIndexStart = (existingFavorites.map(\.sortIndex).max() ?? -1) + 1

        var addedCount = 0
        var skippedExistingCount = 0

        for favorite in sortedImportedFavorites {
            guard existingIDs.contains(favorite.id) == false else {
                skippedExistingCount += 1
                continue
            }

            context.insert(
                FavoriteStation(
                    stationID: favorite.id,
                    name: favorite.name,
                    genre: favorite.genre,
                    artworkURLString: favorite.artworkURL,
                    streamURLString: favorite.streamURL,
                    sortIndex: nextSortIndexStart + addedCount,
                ),
            )
            existingIDs.insert(favorite.id)
            addedCount += 1
        }

        if addedCount > 0 {
            guard save(operation: "import favorites backup") else {
                throw FavoritesTransferError.saveFailed(
                    lastErrorMessage ?? "Could not save imported favorites.",
                )
            }
            // Resync from what actually persisted rather than tracking inserts as we
            // go, so a failed save can't leave the cache claiming favorites the store
            // does not have.
            reloadFavoriteIDs()
        }

        return FavoritesImportResult(
            addedCount: addedCount,
            skippedExistingCount: skippedExistingCount,
        )
    }
}
