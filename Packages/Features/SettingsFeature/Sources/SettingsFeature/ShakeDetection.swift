// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted when the key window receives a system shake. No Motion permission.
    nonisolated static let shoutKitDeviceDidShake = Notification.Name("shoutKitDeviceDidShake")
}

extension UIWindow {
    override open nonisolated func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .shoutKitDeviceDidShake, object: nil)
        }
    }
}

/// Bridges system shake events into SwiftUI and presents the report sheet on
/// the host that is currently visible (the app root, or Settings).
struct ShakeToReportModifier: ViewModifier {
    var host: ShakeToReportController.PresentationHost
    @Bindable var controller: ShakeToReportController

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .shoutKitDeviceDidShake)) { _ in
                guard controller.presentationHost == host else { return }
                controller.handleShake()
            }
            .sheet(isPresented: presentationBinding) {
                ProblemReportView(controller: controller)
            }
    }

    private var presentationBinding: Binding<Bool> {
        Binding(
            get: { controller.isReportPresented && controller.presentationHost == host },
            set: { presented in
                if presented == false {
                    controller.reportDismissed()
                }
            },
        )
    }
}

public extension View {
    /// Listens for shakes and hosts the report sheet at the app root.
    /// watchOS and tvOS never call this.
    func shakeToReport() -> some View {
        modifier(
            ShakeToReportModifier(
                host: .root,
                controller: .shared,
            ),
        )
    }
}

extension View {
    func shakeToReportSettingsHost() -> some View {
        modifier(
            ShakeToReportModifier(
                host: .settings,
                controller: .shared,
            ),
        )
        .onAppear { ShakeToReportController.shared.settingsVisibilityChanged(true) }
        .onDisappear { ShakeToReportController.shared.settingsVisibilityChanged(false) }
    }
}
