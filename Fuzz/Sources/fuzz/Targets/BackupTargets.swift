import Foundation
@testable import Persistence

/// A favorites backup the listener picks in Settings, from anywhere.
let favoritesBackupTarget = FuzzTarget(
    name: "favorites-backup",
    summary: "A favorites backup imports only playable, named, unique favorites, and its export imports the same",
) { input in
    let data = input.restData
    guard let favorites = try? FavoritesTransferDocument.importableFavorites(from: data) else { return }
    require(Set(favorites.map(\.id)).count == favorites.count, "the same favorite twice")
    for favorite in favorites {
        require(
            favorite.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
            "favorite with the id \(quoted(favorite.id))",
        )
        require(
            favorite.name.isEmpty == false
                && favorite.name == favorite.name.trimmingCharacters(in: .whitespacesAndNewlines),
            "favorite named \(quoted(favorite.name))",
        )
        if let stream = favorite.streamURL {
            let url = URL(string: stream)
            require(url.map(isWebScheme) == true && url.map(hasHost) == true, "stream URL \(quoted(stream))")
        }
        if let artwork = favorite.artworkURL {
            let url = URL(string: artwork)
            require(url?.scheme?.lowercased() == "https" && url.map(hasHost) == true, "artwork \(quoted(artwork))")
        }
    }
    // What was imported, backed up again, imports the same.
    guard let exported = try? FavoritesTransferDocument.encoded(FavoritesTransferDocument(favorites: favorites)) else {
        require(false, "imported favorites did not export")
        return
    }
    let again = try? FavoritesTransferDocument.importableFavorites(from: exported)
    require(again == favorites, "an exported backup imported as \(String(describing: again)), not \(favorites)")
}
