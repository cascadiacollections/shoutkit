// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Default-on rules, persisted preference, and shake deduplication for
/// Shake to Report. Held here so host tests can exercise them without UIKit.
public enum ShakeToReportPolicy {
    /// App Store receipt file name used by TestFlight and sandbox installs.
    public static let sandboxReceiptName = "sandboxReceipt"

    /// Seconds to ignore a second shake after one has already opened the sheet.
    public static let shakeCooldown: TimeInterval = 2

    /// Debug and TestFlight builds start with shake-to-report on. App Store
    /// release builds start with it off. The Settings toggle can override either.
    public static func defaultEnabled(
        isDebugBuild: Bool,
        receiptLastPathComponent: String?,
    ) -> Bool {
        isDebugBuild || isTestFlight(receiptLastPathComponent: receiptLastPathComponent)
    }

    /// TestFlight and other sandbox installs use `sandboxReceipt`; App Store
    /// installs use `receipt`.
    public static func isTestFlight(receiptLastPathComponent: String?) -> Bool {
        receiptLastPathComponent == sandboxReceiptName
    }

    /// A stored toggle wins. Until the listener changes it, the build default
    /// applies, so a TestFlight install stays on and an App Store install stays
    /// off without writing a preference on first launch.
    public static func isEnabled(stored: Bool?, defaultEnabled: Bool) -> Bool {
        stored ?? defaultEnabled
    }
}

/// Deduplicates shake events: ignore when the feature is off, when the report
/// sheet is already up, and when another shake landed inside the cooldown.
public struct ShakeToReportTriggerGate: Equatable, Sendable {
    public var cooldown: TimeInterval
    public var lastAcceptedAt: Date?
    public var isReportPresented: Bool

    public init(
        cooldown: TimeInterval = ShakeToReportPolicy.shakeCooldown,
        lastAcceptedAt: Date? = nil,
        isReportPresented: Bool = false,
    ) {
        self.cooldown = cooldown
        self.lastAcceptedAt = lastAcceptedAt
        self.isReportPresented = isReportPresented
    }

    /// Whether a shake at `date` should open the report sheet.
    public mutating func acceptShake(at date: Date, isEnabled: Bool) -> Bool {
        guard isEnabled, isReportPresented == false else { return false }
        if let lastAcceptedAt, date.timeIntervalSince(lastAcceptedAt) < cooldown {
            return false
        }
        lastAcceptedAt = date
        isReportPresented = true
        return true
    }

    /// Settings' Report a Problem row. Works even when shake is off, and still
    /// refuses a second sheet while one is already presented.
    public mutating func acceptManualOpen() -> Bool {
        guard isReportPresented == false else { return false }
        isReportPresented = true
        return true
    }

    public mutating func reportDismissed() {
        isReportPresented = false
    }
}
