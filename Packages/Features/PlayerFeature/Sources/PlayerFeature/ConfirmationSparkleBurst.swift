import SwiftUI
import UIKit
import Vortex

extension View {
    /// Sub-second sparkle burst in `color`, fired by the same tap counter as
    /// the Pow glow. Reduce Motion leaves the view untouched. The overlay
    /// ignores hits and is hidden from VoiceOver so existing labels stay.
    func confirmationSparkle(
        trigger: Int,
        color: Color,
        isTarget: Bool = true,
        reduceMotion: Bool,
    ) -> some View {
        overlay {
            ConfirmationSparkleBurst(
                trigger: trigger,
                color: color,
                isTarget: isTarget,
                reduceMotion: reduceMotion,
            )
        }
    }
}

/// Mounts Vortex only for the burst, so an idle Now Playing control is not
/// running a 60 Hz particle canvas.
private struct ConfirmationSparkleBurst: View {
    let trigger: Int
    let color: Color
    let isTarget: Bool
    let reduceMotion: Bool

    @State private var burstID = 0
    @State private var isBursting = false

    var body: some View {
        ZStack {
            if isBursting {
                sparkleCanvas
                    .id(burstID)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { _, newValue in
            guard newValue > 0, isTarget, reduceMotion == false else { return }
            burstID += 1
            isBursting = true
        }
        .task(id: burstID) {
            guard isBursting else { return }
            try? await Task.sleep(for: .milliseconds(700))
            isBursting = false
        }
    }

    private var sparkleCanvas: some View {
        VortexViewReader { proxy in
            VortexView(sparkleSystem, targetFrameRate: 30) {
                sparkleSymbol
            }
            .onAppear { proxy.burst() }
        }
    }

    /// Explicit symbols keep `.tag` in this module. Vortex's default symbols
    /// compile `.tag` inside the package, and the Release link then misses the
    /// opaque return type of `View.tag`.
    private var sparkleSymbol: some View {
        Image(systemName: "sparkle")
            .resizable()
            .frame(width: 16, height: 16)
            .blendMode(.plusLighter)
            .tag("sparkle")
    }

    private var sparkleSystem: VortexSystem {
        VortexSystem(
            tags: ["sparkle"],
            birthRate: 0,
            burstCount: 12,
            lifespan: 0.55,
            speed: 0.18,
            speedVariation: 0.08,
            angleRange: .degrees(360),
            dampingFactor: 1.2,
            angularSpeedVariation: [0, 0, 6],
            colors: .ramp(vortexColor, vortexColor.opacity(0)),
            size: 0.28,
            sizeVariation: 0.12,
            sizeMultiplierAtDeath: 0.05,
        )
    }

    private var vortexColor: VortexSystem.Color {
        VortexSystem.Color(swiftUI: color)
    }
}

private extension VortexSystem.Color {
    init(swiftUI color: Color) {
        let resolved = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.init(red: Double(red), green: Double(green), blue: Double(blue), opacity: Double(alpha))
    }
}
