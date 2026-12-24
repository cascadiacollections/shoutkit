import Persistence
import Playback
import RadioDirectory
import SwiftUI

/// One station as a focusable card: artwork, name and genre.
///
/// Select plays the station (or stops it, if it is the one playing). Holding
/// Select opens the context menu, which is where a station is added to or
/// removed from Favorites: the Siri Remote has no secondary button, so the
/// long press is the platform's place for a second action on a card.
struct TVStationCard: View {
    let station: Station

    @Environment(\.playbackController) private var playback
    @Environment(\.libraryStore) private var library

    var body: some View {
        Button {
            playback?.toggle(station)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                TVStationArtwork(station: station, size: 240)
                    .overlay(alignment: .topTrailing) { badges }

                Text(station.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(station.displayGenre)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 240)
        }
        .buttonStyle(.card)
        .contextMenu {
            if let library {
                TVFavoriteButton(station: station, library: library)
            }
        }
    }

    /// Search results sit on a tab with no now-playing banner, so the card
    /// itself has to say which station is on and which ones are already saved.
    private var badges: some View {
        HStack(spacing: 8) {
            if isCurrent {
                badge(systemImage: "speaker.wave.2.fill", label: "Playing")
            }
            if isFavorite {
                badge(systemImage: "heart.fill", label: "Favorite")
            }
        }
        .padding(10)
    }

    private func badge(systemImage: String, label: String) -> some View {
        Image(systemName: systemImage)
            .font(.callout)
            .padding(8)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(label)
    }

    private var isCurrent: Bool {
        playback?.currentStation?.id == station.id
    }

    private var isFavorite: Bool {
        library?.isFavorite(station) ?? false
    }
}

/// Adds the station to Favorites, or removes it. Shared by the card's context
/// menu and the now-playing banner so the two always read the same.
struct TVFavoriteButton: View {
    let station: Station
    let library: LibraryStore

    var body: some View {
        Button {
            library.toggleFavorite(station)
        } label: {
            if library.isFavorite(station) {
                Label("Remove from Favorites", systemImage: "heart.slash")
            } else {
                Label("Add to Favorites", systemImage: "heart")
            }
        }
    }
}

/// Square station artwork with the radio symbol as placeholder and fallback.
struct TVStationArtwork: View {
    let station: Station?
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(.quaternary)

            if let url = station?.artworkURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    symbol
                }
            } else {
                symbol
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var symbol: some View {
        Image(systemName: "dot.radiowaves.left.and.right")
            .font(.system(size: 48))
            .foregroundStyle(.secondary)
    }
}
