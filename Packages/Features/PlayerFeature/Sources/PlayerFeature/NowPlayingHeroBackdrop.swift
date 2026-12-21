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
