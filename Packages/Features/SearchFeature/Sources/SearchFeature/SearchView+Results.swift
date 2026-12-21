import DesignSystem
import Persistence
import Playback
import RadioDirectory
import SearchFeatureCore
import SwiftUI

/// Search results, split out of ``SearchView`` so the glow on a newly
/// favorited row has a home that stays under SwiftLint's `file_length`.
extension SearchView {
    func resultsList(_ stations: [Station]) -> some View {
        LazyVGrid(columns: ShoutKitLayout.stationColumns, spacing: ShoutKitSpacing.small) {
            ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                StationRow(
                    station: station,
                    phase: playback?.phase(for: station) ?? .idle,
                    isFavorite: library?.isFavorite(station) ?? false,
                    onTap: { playback?.toggle(station) },
                    onToggleFavorite: library.map { _ in { toggleFavorite(station) } },
                )
                .favoriteAddedGlow(
                    trigger: favoriteGlowTrigger,
                    isTarget: favoriteGlowStationID == station.id,
                    reduceMotion: reduceMotion,
                )
                .confirmationSparkle(
                    trigger: favoriteGlowTrigger,
                    color: .shoutKitHighlight,
                    isTarget: favoriteGlowStationID == station.id,
                    reduceMotion: reduceMotion,
                )
                .prefetchStationArtwork(after: index, in: stations, displayScale: displayScale)
            }
        }
    }

    /// Toggles a favorite from a context menu or VoiceOver action. The glow
    /// fires only when that tap added a favorite.
    func toggleFavorite(_ station: Station) {
        guard let library else { return }
        let becameFavorite = library.toggleFavorite(station)
        if FavoriteGlow.shouldPlay(becameFavorite: becameFavorite, reduceMotion: reduceMotion) {
            favoriteGlowStationID = station.id
            favoriteGlowTrigger += 1
        }
    }
}
