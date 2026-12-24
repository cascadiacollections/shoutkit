import AudioLevels
import DesignSystem
import PlayerFeatureCore
import SwiftUI
import SwiftUIShaders

/// Now Playing hero wash, with a gated aurora shader on top of the existing
/// static ``AmbientArtworkBackdrop``.
///
/// DesignSystem stays MIT and does not import SwiftUIShaders. The live
/// effect is completely off — falling back to that static backdrop — when
/// Reduce Motion, Low Power Mode, an inactive scene, paused playback, or
/// the visualizer setting says so. Band energy from the existing audio
/// meter only nudges intensity and speed while the shader is running.
struct NowPlayingHeroBackdrop: View {
    let artworkURL: URL?
    let fallbackArtworkURL: URL?
    let isPlaying: Bool
    let visualizerEnabled: Bool
    let audioLevels: () -> AsyncStream<AudioLevels>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var bandEnergy: Float = 0

    var body: some View {
        let backdrop = AmbientArtworkBackdrop(
            artworkURL: artworkURL,
            fallbackArtworkURL: fallbackArtworkURL,
            brightnessCeiling: NowPlayingStage.washCeiling,
        )
        Group {
            if shaderEnabled {
                backdrop
                    .bcsAurora(
                        intensity: NowPlayingShaderDrive.intensity(energy: bandEnergy),
                        bands: 3.5,
                        speed: NowPlayingShaderDrive.speed(energy: bandEnergy),
                        colorShift: 0.42,
                    )
            } else {
                backdrop
            }
        }
        // Above the shader as well as the wash, so the ceiling holds whichever
        // is drawing.
        .overlay { stageScrim }
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: shaderEnabled) {
            guard shaderEnabled else {
                bandEnergy = 0
                return
            }
            for await levels in audioLevels() {
                bandEnergy = NowPlayingShaderDrive.meanEnergy(bands: levels.bands)
            }
        }
    }

    /// What makes white controls legible on any artwork.
    ///
    /// The wash under this is the artwork's own colours, as light as a white
    /// logo or a yellow album sleeve. It is held under a ceiling of its own
    /// that keeps its hue (`NowPlayingStage.washCeiling`), and that is what
    /// decides the stage's colour. These two layers are over everything:
    ///
    /// - A **ceiling**, not a dimmer. A mid grey composited with `.darken`
    ///   keeps the smaller of the two values in each channel, so a backdrop
    ///   already darker than the grey is untouched and one brighter is brought
    ///   down to it. White on the ceiling itself is 4.8:1. This is the
    ///   guarantee, and it is the only step that sees the material and the
    ///   aurora's light: a shader round the backdrop is run on the layers
    ///   under and over the material one at a time, never on what the
    ///   material makes of them. It works a channel at a time, which bends
    ///   a hue, so the wash's own ceiling is set to leave it nothing to do
    ///   except where the aurora is brightest. A flat black overlay strong
    ///   enough to do this to a white sleeve (about 80%) turned every other
    ///   station's stage black, which is what the first pass did.
    /// - A gentle gradient under the title and transport row, where the
    ///   smallest glyphs are. With it the title sits at 7:1 or better on any
    ///   artwork.
    private var stageScrim: some View {
        ZStack {
            Color(white: NowPlayingStage.backdropCeiling)
                .blendMode(.darken)
            LinearGradient(
                colors: [.black.opacity(0.08), .black.opacity(0.4)],
                startPoint: .top,
                endPoint: .bottom,
            )
        }
        .ignoresSafeArea()
    }

    private var shaderEnabled: Bool {
        NowPlayingShaderGate.shouldRun(
            reduceMotion: reduceMotion,
            lowPowerMode: lowPowerMode,
            sceneIsActive: scenePhase == .active,
            isPlaying: isPlaying,
            visualizerEnabled: visualizerEnabled,
        )
    }
}
