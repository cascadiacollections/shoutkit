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

    @ObservationIgnored private var activeReportID: UUID?
    @ObservationIgnored private let logProvider: @MainActor () async -> String
    @ObservationIgnored private let screenshotProvider: @MainActor () -> Data?
    @ObservationIgnored private(set) var collectionTask: Task<Void, Never>?

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(
            defaults: defaults,
            logProvider: ProblemReportCollector.recentLogText,
            screenshotProvider: ProblemReportCollector.captureScreenshotPNG,
        )
    }

    init(
        defaults: UserDefaults,
        logProvider: @escaping @MainActor () async -> String,
        screenshotProvider: @escaping @MainActor () -> Data?,
    ) {
        self.defaults = defaults
        self.logProvider = logProvider
        self.screenshotProvider = screenshotProvider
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
        activeReportID = nil
        collectionTask = nil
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
        let reportID = UUID()
        activeReportID = reportID
        if captureScreenshot {
            screenshotPNG = screenshotProvider()
            includesScreenshot = screenshotPNG != nil
        }
        userDescription = ""
        logText = ""
        isReportPresented = true
        isCollectingLogs = true
        collectionTask = Task { await collectLogs(for: reportID) }
    }

    private func collectLogs(for reportID: UUID) async {
        let collected = await logProvider()
        guard activeReportID == reportID, isReportPresented else { return }
        logText = collected
        isCollectingLogs = false
        collectionTask = nil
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
