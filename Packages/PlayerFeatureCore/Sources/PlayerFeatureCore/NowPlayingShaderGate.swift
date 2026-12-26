/// Whether Now Playing should run the live aurora shader on the hero backdrop.
///
/// The shader is a GPU effect on top of the existing static wash. Any one of
/// Reduce Motion, Low Power Mode, a scene that is not active, playback that is
/// not running, or the visualizer setting being off is enough to leave the
/// static backdrop in place. The view reads those flags; this is the decision.
public enum NowPlayingShaderGate: Sendable {
    public static func shouldRun(
        reduceMotion: Bool,
        lowPowerMode: Bool,
        sceneIsActive: Bool,
        isPlaying: Bool,
        visualizerEnabled: Bool,
    ) -> Bool {
        reduceMotion == false
            && lowPowerMode == false
            && sceneIsActive
            && isPlaying
            && visualizerEnabled
    }
}

/// Maps live `AudioLevels` band data onto the aurora shader's intensity and
/// speed. Values stay inside the shader's documented sweet spots and stay
/// quiet: a silent meter still shows a faint wash, and a loud passage never
/// reaches the default demo intensity.
public enum NowPlayingShaderDrive: Sendable {
    public static func meanEnergy(bands: [Float]) -> Float {
        guard bands.isEmpty == false else { return 0 }
        let total = bands.reduce(Float(0)) { sum, band in
            guard band.isFinite, band > 0 else { return sum }
            return sum + band
        }
        return min(1, max(0, total / Float(bands.count)))
    }

    public static func intensity(energy: Float) -> Float {
        let level = energy.isFinite ? max(0, energy) : 0
        return min(0.42, 0.16 + level * 0.28)
    }

    public static func speed(energy: Float) -> Float {
        let level = energy.isFinite ? max(0, energy) : 0
        return min(1.4, 0.4 + level * 0.9)
    }
}
