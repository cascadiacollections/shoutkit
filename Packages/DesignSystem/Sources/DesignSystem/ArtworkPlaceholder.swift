import SwiftUI

/// The backdrop shown when a station has no usable artwork — and behind logos
/// too small to fill their tile.
///
/// Replaces a tinted rectangle with one generic radio glyph, which made every
/// artwork-less station look like every other one. A directory of a few thousand
/// community stations has a *lot* of these, so a grid of them was a grid of the
/// same square repeated. Everything here is derived from the station's own
/// name, so each one is recognisably itself and stays that way between
/// launches: a colour from a fixed palette, a monogram, and a set of rings
/// spreading from one corner, whose corner and spacing are the name's hash.
///
/// The palette is a list, not a hue computed from the hash. A free hue landed
/// three stations in a row on neighbouring olives ("Groove Salad", "Jazz
/// Sakura", "Instrumental Jazz"), and a third of the wheel is yellow-greens
/// that go muddy at the brightness white text needs. Twelve chosen colours
/// collide more often than 3,600 hues do, which is what the rings are for:
/// two stations that share a colour still do not share a tile.
///
/// Rings, not bars. The signature was first a row of bars standing on the
/// bottom edge, and on a screen that already uses an equalizer for "playing"
/// a tile with bars along the bottom looked like a station that was on.
public struct ArtworkPlaceholder: View {
    private let monogram: String
    private let identity: ArtworkPlaceholderIdentity

    public init(seed: String) {
        monogram = Self.monogram(for: seed)
        identity = ArtworkPlaceholderIdentity(seed: seed)
    }

    public var body: some View {
        LinearGradient(
            colors: [identity.tone.top, identity.tone.bottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing,
        )
        .overlay {
            SignatureRings(corner: identity.corner, radii: identity.ringRadii)
                // Faint enough that where a ring crosses the monogram the
                // letters still clear 3:1 on the lightest tone, the line for
                // type this large. Off a ring every tone is 4.5:1 or better.
                .fill(.white.opacity(ArtworkPlaceholderTone.ringOpacity))
        }
        .overlay {
            // Sized to the tile rather than to a font metric: this stands in for
            // artwork, and artwork fills its frame at every Dynamic Type size.
            GeometryReader { proxy in
                Text(monogram)
                    .font(.system(size: proxy.size.width * 0.34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                    .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        // The station name is already announced by the row or tile that owns
        // this; a monogram of it read out again is noise.
        .accessibilityHidden(true)
    }

    /// One or two letters, the way a contact card derives initials: the first
    /// letter of each of the first two words, or the first two letters when
    /// there is only one word. Digits count — a lot of stations are called
    /// things like "90.3" — but punctuation and emoji do not.
    static func monogram(for seed: String) -> String {
        let words = seed
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "_" })
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { $0.isEmpty == false }

        guard let first = words.first else { return "?" }
        if words.count >= 2, let second = words.dropFirst().first {
            return (first.prefix(1) + second.prefix(1)).uppercased()
        }
        return first.prefix(2).uppercased()
    }
}

/// What a station name turns into: which palette entry, which corner the
/// rings spread from, and how far apart they are.
///
/// A value of its own so the derivation can be tested without drawing anything.
/// `nonisolated` because the package defaults to the main actor and none of
/// this touches it.
nonisolated struct ArtworkPlaceholderIdentity: Equatable {
    /// How many rings the signature has. Each takes a byte of the hash; the
    /// low bits pick the colour, so the two are not the same number twice.
    static let ringCount = 4

    /// The innermost ring's radius, as a fraction of the tile's side.
    static let firstRadius: ClosedRange<Double> = 0.28 ... 0.52
    /// The distance from one ring to the next, as a fraction of the side.
    static let ringGap: ClosedRange<Double> = 0.16 ... 0.3

    let toneIndex: Int
    /// The corner the rings are centred on: 0 top-leading, then clockwise.
    let corner: Int
    /// Each ring's radius as a fraction of the tile's side, innermost first.
    let ringRadii: [Double]

    init(seed: String) {
        let hash = Self.hash(for: seed)
        toneIndex = Int(hash % UInt64(ArtworkPlaceholderTone.palette.count))
        corner = Int((hash >> 8) & 0x3)

        func fraction(ofByte index: Int) -> Double {
            Double((hash >> (UInt64(index) * 8)) & 0xFF) / 255
        }
        var radius = Self.firstRadius.lowerBound
            + (Self.firstRadius.upperBound - Self.firstRadius.lowerBound) * fraction(ofByte: 2)
        var radii = [radius]
        for ring in 1 ..< Self.ringCount {
            radius += Self.ringGap.lowerBound
                + (Self.ringGap.upperBound - Self.ringGap.lowerBound) * fraction(ofByte: 2 + ring)
            radii.append(radius)
        }
        ringRadii = radii
    }

    var tone: ArtworkPlaceholderTone {
        ArtworkPlaceholderTone.palette[toneIndex]
    }

    /// FNV-1a rather than `Hashable`: Swift seeds `Hasher` per process, so the
    /// same station would pick a different colour on every launch — the one
    /// thing a generated identity must not do.
    static func hash(for seed: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// One palette entry: a hue with the saturation and brightness that hue needs
/// to carry a white monogram. Yellows are held darker than blues for that
/// reason; a single brightness for every hue was what made them muddy.
nonisolated struct ArtworkPlaceholderTone: Equatable {
    let hue: Double
    let saturation: Double
    let brightness: Double

    var top: Color {
        Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// The same colour a step darker and a touch further round the wheel, so
    /// the tile has a direction of light rather than a flat fill.
    var bottom: Color {
        Color(
            hue: (hue + 0.03).truncatingRemainder(dividingBy: 1),
            saturation: min(1, saturation + 0.08),
            brightness: brightness * 0.66,
        )
    }

    /// How much white a ring lays over the tone.
    static let ringOpacity = 0.1

    /// Held under the saturation of a real logo on purpose. At full strength
    /// a row of these was louder than the artwork around it.
    static let palette: [ArtworkPlaceholderTone] = [
        ArtworkPlaceholderTone(hue: 0.99, saturation: 0.62, brightness: 0.68), // red
        ArtworkPlaceholderTone(hue: 0.07, saturation: 0.76, brightness: 0.68), // orange
        ArtworkPlaceholderTone(hue: 0.62, saturation: 0.56, brightness: 0.56), // navy
        ArtworkPlaceholderTone(hue: 0.38, saturation: 0.56, brightness: 0.52), // green
        ArtworkPlaceholderTone(hue: 0.47, saturation: 0.64, brightness: 0.51), // teal
        ArtworkPlaceholderTone(hue: 0.54, saturation: 0.68, brightness: 0.58), // cyan
        ArtworkPlaceholderTone(hue: 0.60, saturation: 0.64, brightness: 0.73), // blue
        ArtworkPlaceholderTone(hue: 0.67, saturation: 0.52, brightness: 0.72), // indigo
        ArtworkPlaceholderTone(hue: 0.75, saturation: 0.50, brightness: 0.68), // violet
        ArtworkPlaceholderTone(hue: 0.85, saturation: 0.50, brightness: 0.64), // magenta
        ArtworkPlaceholderTone(hue: 0.94, saturation: 0.57, brightness: 0.70), // rose
        ArtworkPlaceholderTone(hue: 0.60, saturation: 0.22, brightness: 0.46), // slate
    ]
}

/// Rings centred on one corner of the tile, the way a broadcast is drawn.
///
/// One `Shape` rather than a stack of stroked circles: a grid shows dozens of
/// these, and a single path is one layer where four views would be four.
/// `nonisolated` because `Shape` asks for a path off the main actor.
private nonisolated struct SignatureRings: Shape {
    /// 0 top-leading, then clockwise.
    let corner: Int
    /// Radii as fractions of the tile's shorter side.
    let radii: [Double]

    /// Under this a tile has no rings. On a 40 pt thumbnail the monogram is
    /// body-sized type, which needs the bare tone's 4.5:1, and a ring there
    /// is a 2 pt smudge that identifies nothing.
    static let minimumSide: CGFloat = 64

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        guard side >= Self.minimumSide else { return Path() }
        let centre = switch corner & 0x3 {
        case 0: CGPoint(x: rect.minX, y: rect.minY)
        case 1: CGPoint(x: rect.maxX, y: rect.minY)
        case 2: CGPoint(x: rect.maxX, y: rect.maxY)
        default: CGPoint(x: rect.minX, y: rect.maxY)
        }
        var rings = Path()
        for radius in radii {
            let length = side * CGFloat(radius)
            rings.addEllipse(in: CGRect(
                x: centre.x - length,
                y: centre.y - length,
                width: length * 2,
                height: length * 2,
            ))
        }
        // Stroked here so the line weight scales with the tile: a hairline on
        // a 280 pt hero and a band on a 40 pt thumbnail are not the same mark.
        //
        // Cut to the tile here, in the path, rather than left to a clip on
        // the view. The rings are centred on a corner, so three quarters of
        // each is outside the tile, and a view's accessibility frame follows
        // what its shape draws whatever clips it afterwards: VoiceOver put a
        // 322 pt box round a 136 pt tile, across its neighbours.
        return rings
            .strokedPath(StrokeStyle(lineWidth: side * 0.05))
            .intersection(Path(rect))
    }
}

#Preview {
    LazyVGrid(columns: ShoutKitLayout.artworkColumns, spacing: ShoutKitSpacing.medium) {
        ForEach(
            ["KEXP 90.3 FM", "RTL", "102.7 KIIS FM", "WALM Radio", "BBC Radio 6 Music", "Groove Salad", "Jazz Sakura"],
            id: \.self,
        ) { name in
            ArtworkPlaceholder(seed: name)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: ShoutKitRadius.card, style: .continuous))
        }
    }
    .padding()
}
