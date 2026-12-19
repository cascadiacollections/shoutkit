// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Observation
import SettingsFeatureCore
import UIKit

/// Shared shake-to-report state for Settings and the app root. Persistence
/// stays in this GPL package so MIT `Persistence` never learns about reports.
@MainActor
@Observable
public final class ShakeToReportController {
    public static let shared = ShakeToReportController()

    public enum PresentationHost: Equatable, Sendable {
        case root
        case settings
    }

    public private(set) var isEnabled: Bool
    public var isReportPresented = false
    public var presentationHost: PresentationHost = .root
    public var screenshotPNG: Data?
    public var includesScreenshot = false
    public var userDescription = ""
    public var logText = ""
    public var isCollectingLogs = false

    @ObservationIgnored private var gate = ShakeToReportTriggerGate()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let defaultsKey = "settings.shakeToReportEnabled"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = Self.resolvedEnabled(defaults: defaults, key: "settings.shakeToReportEnabled")
    }

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: defaultsKey)
    }

    public func settingsVisibilityChanged(_ isVisible: Bool) {
        presentationHost = isVisible ? .settings : .root
    }

    public func handleShake() {
        guard gate.acceptShake(at: Date(), isEnabled: isEnabled) else { return }
        beginReport(captureScreenshot: true)
    }

    public func openFromSettings() {
        presentationHost = .settings
        guard gate.acceptManualOpen() else { return }
        beginReport(captureScreenshot: true)
    }

    public func reportDismissed() {
        isReportPresented = false
        gate.reportDismissed()
        screenshotPNG = nil
        includesScreenshot = false
        userDescription = ""
        logText = ""
        isCollectingLogs = false
    }

    public func reportContext() -> DiagnosticReportContext {
        DiagnosticReportContext(
            versionString: AppInfo.versionString,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—",
            buildNumber: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—",
            systemName: UIDevice.current.systemName,
            systemVersion: UIDevice.current.systemVersion,
            deviceModel: ProblemReportCollector.deviceModel(),
            userDescription: userDescription,
            includesScreenshot: includesScreenshot && screenshotPNG != nil,
            logText: logText,
        )
    }

    private func beginReport(captureScreenshot: Bool) {
        if captureScreenshot {
            screenshotPNG = ProblemReportCollector.captureScreenshotPNG()
            includesScreenshot = screenshotPNG != nil
        }
        userDescription = ""
        isReportPresented = true
        isCollectingLogs = true
        Task { await collectLogs() }
    }

    private func collectLogs() async {
        let collected = await ProblemReportCollector.recentLogText()
        guard isReportPresented else { return }
        logText = collected
        isCollectingLogs = false
    }

    private static func resolvedEnabled(defaults: UserDefaults, key: String) -> Bool {
        let stored: Bool? = defaults.object(forKey: key) as? Bool
        let isDebugBuild: Bool
        #if DEBUG
            isDebugBuild = true
        #else
            isDebugBuild = false
        #endif
        let receipt = Bundle.main.appStoreReceiptURL?.lastPathComponent
        let defaultEnabled = ShakeToReportPolicy.defaultEnabled(
            isDebugBuild: isDebugBuild,
            receiptLastPathComponent: receipt,
        )
        return ShakeToReportPolicy.isEnabled(stored: stored, defaultEnabled: defaultEnabled)
    }
}
