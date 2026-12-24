@testable import DesignSystem
import Foundation
import Testing

/// The generated identity a station with no artwork gets: a palette entry and
/// a set of rings, both from the station's name.
struct ArtworkPlaceholderTests {
    private static let names = [
        "KEXP 90.3 FM", "Groove Salad", "Jazz Sakura", "Instrumental Jazz", "RTL", "102.7 KIIS FM",
        "WALM Radio", "BBC Radio 6 Music", "Radio Paradise", "NPR 24 Hour Program Stream", "FIP",
        "Classic Vinyl HD", "SomaFM Drone Zone", "Radio Swiss Jazz", "Deutschlandfunk", "Triple J",
    ]

    @Test
    func `the hash is FNV-1a, so a station keeps its identity across launches`() {
        // Published test vectors for 64-bit FNV-1a.
        #expect(ArtworkPlaceholderIdentity.hash(for: "") == 0xCBF2_9CE4_8422_2325)
        #expect(ArtworkPlaceholderIdentity.hash(for: "a") == 0xAF63_DC4C_8601_EC8C)
        #expect(ArtworkPlaceholderIdentity.hash(for: "foobar") == 0x8594_4171_F739_67E8)
    }

    /// Pinned, so a change to the derivation or to the palette's order is a
    /// decision: either one recolours every listener's stations on update.
    @Test
    func `known names keep the colour and corner they have today`() {
        let kexp = ArtworkPlaceholderIdentity(seed: "KEXP 90.3 FM")
        #expect(kexp.toneIndex == 10)
        #expect(kexp.corner == 3)
        let sakura = ArtworkPlaceholderIdentity(seed: "Jazz Sakura")
        #expect(sakura.toneIndex == 1)
        #expect(sakura.corner == 0)
        let fip = ArtworkPlaceholderIdentity(seed: "FIP")
        #expect(fip.toneIndex == 4)
        #expect(fip.corner == 3)
    }

    @Test
    func `every identity is inside the palette and the ring ranges`() {
        for name in Self.names + ["", "?", "日本語ラジオ", String(repeating: "x", count: 500)] {
            let identity = ArtworkPlaceholderIdentity(seed: name)
            #expect(ArtworkPlaceholderTone.palette.indices.contains(identity.toneIndex))
            #expect((0 ..< 4).contains(identity.corner))
            #expect(identity.ringRadii.count == ArtworkPlaceholderIdentity.ringCount)
            #expect(identity.ringRadii.first.map(ArtworkPlaceholderIdentity.firstRadius.contains) == true)
            // Each ring is outside the one before it, by a gap in range.
            for (inner, outer) in zip(identity.ringRadii, identity.ringRadii.dropFirst()) {
                let gap = outer - inner
                #expect(gap >= ArtworkPlaceholderIdentity.ringGap.lowerBound - 0.000_001)
                #expect(gap <= ArtworkPlaceholderIdentity.ringGap.upperBound + 0.000_001)
            }
        }
    }

    /// Sixteen names cannot all get different colours from twelve. What the
    /// rings are for is that two which share a colour still do not share a tile.
    @Test
    func `stations that share a colour still differ in their rings`() {
        let identities = Self.names.map(ArtworkPlaceholderIdentity.init(seed:))
        for (index, identity) in identities.enumerated() {
            for other in identities[(index + 1)...] {
                #expect(identity != other)
            }
        }
        #expect(Set(identities.map(\.toneIndex)).count >= 8)
    }

    /// What is drawn: an opaque white monogram, on the lighter end of the
    /// tile's gradient. A small thumbnail has no rings and its monogram is
    /// body-sized, so the bare tone has to clear 4.5:1. Where a ring crosses
    /// a letter the tile is large and so is the type, and the line is 3:1.
    @Test
    func `every palette entry carries a white monogram, on a ring and off one`() {
        for tone in ArtworkPlaceholderTone.palette {
            let bare = Self.relativeLuminance(of: Self.channels(of: tone))
            #expect(1.05 / (bare + 0.05) >= 4.5)

            let ring = ArtworkPlaceholderTone.ringOpacity
            let underRing = Self.relativeLuminance(of: Self.channels(of: tone).map { $0 * (1 - ring) + ring })
            #expect(1.05 / (underRing + 0.05) >= 3)
        }
    }

    @Test
    func `no two palette entries are the same colour`() {
        let palette = ArtworkPlaceholderTone.palette
        for (index, tone) in palette.enumerated() {
            #expect(palette[(index + 1)...].contains(tone) == false)
        }
    }

    @Test
    @MainActor
    func `the monogram is the first letters of the first two words`() {
        #expect(ArtworkPlaceholder.monogram(for: "Groove Salad") == "GS")
        #expect(ArtworkPlaceholder.monogram(for: "RTL") == "RT")
        #expect(ArtworkPlaceholder.monogram(for: "102.7 KIIS FM") == "1K")
        #expect(ArtworkPlaceholder.monogram(for: "-- # TOP 100") == "T1")
        #expect(ArtworkPlaceholder.monogram(for: "") == "?")
    }

    /// A tone's red, green and blue, 0 to 1, gamma-encoded.
    private static func channels(of tone: ArtworkPlaceholderTone) -> [Double] {
        // The standard HSB conversion: channel n is brightness scaled by how
        // far round the wheel the hue is from that channel's primary.
        func channel(_ offset: Double) -> Double {
            let position = (offset + tone.hue * 6).truncatingRemainder(dividingBy: 6)
            return tone.brightness - tone.brightness * tone.saturation * max(0, min(position, 4 - position, 1))
        }
        return [channel(5), channel(3), channel(1)]
    }

    /// WCAG relative luminance of gamma-encoded red, green and blue.
    private static func relativeLuminance(of channels: [Double]) -> Double {
        let linear = channels.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}
