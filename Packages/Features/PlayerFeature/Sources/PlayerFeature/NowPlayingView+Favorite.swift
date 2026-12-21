import DesignSystem
import Persistence
import PlayerFeatureCore
import Pow
import RadioDirectory
import SwiftUI

/// The Now Playing favorite heart, split out of ``NowPlayingView``.
///
/// A real seam: the heart is the only control that talks to the library.
/// The trigger is a tap counter, not `isFavorite`, so a station change or an
/// iCloud reload cannot replay the glow. List rows use the same rule in their
/// own feature packages; DesignSystem still does not import Pow.
extension NowPlayingView {
    /// Placed by `transportControls` in `NowPlayingView.swift`.
    @ViewBuilder
    func favoriteButton(station: Station) -> some View {
        if let library {
            Button {
                let becameFavorite = library.toggleFavorite(station)
                if FavoriteGlow.shouldPlay(becameFavorite: becameFavorite, reduceMotion: reduceMotion) {
                    favoriteGlowTrigger += 1
                }
            } label: {
                Image(systemName: library.isFavorite(station) ? "heart.fill" : "heart")
                    .font(.title2)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .glassEffectID(TransportGlassID.favorite, in: transportGlass)
            .tint(library.isFavorite(station) ? favoriteAccent : .primary)
            .changeEffect(
                .glow(color: favoriteAccent),
                value: favoriteGlowTrigger,
                isEnabled: reduceMotion == false,
            )
            .confirmationSparkle(
                trigger: favoriteGlowTrigger,
                color: favoriteAccent,
                reduceMotion: reduceMotion,
            )
            .accessibilityLabel(library.isFavorite(station) ? "Remove favorite" : "Add favorite")
        } else {
            Color.clear.frame(width: 44, height: 44)
        }
    }

    /// Artwork accent when the palette has loaded; otherwise the same highlight
    /// the filled heart already uses.
    private var favoriteAccent: Color {
        artworkAccent ?? .shoutKitHighlight
    }
}
