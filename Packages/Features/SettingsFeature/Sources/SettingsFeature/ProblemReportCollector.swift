// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import OSLog
import SettingsFeatureCore
import UIKit

/// On-device capture for a problem report. Reads this process's unified logs
/// and the current window; it never talks to the network and never reads
/// MetricKit payloads from `DiagnosticsPayloadStore`.
enum ProblemReportCollector {
    nonisolated static let logLookback: TimeInterval = 5 * 60

    nonisolated static func deviceModel() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let identifier = withUnsafePointer(to: &systemInfo.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        return identifier.isEmpty ? "Unknown" : identifier
    }

    @MainActor
    static func captureScreenshotPNG() -> Data? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        guard let window else { return nil }

        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return image.pngData()
    }

    nonisolated static func recentLogText() async -> String {
        await Task.detached(priority: .utility) {
            collectRecentLogText()
        }.value
    }

    private nonisolated static func collectRecentLogText() -> String {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let start = store.position(date: Date().addingTimeInterval(-logLookback))
            let entries = try store.getEntries(at: start)
            var lines: [String] = []
            for entry in entries {
                guard let log = entry as? OSLogEntryLog else { continue }
                let stamp = log.date.formatted(date: .omitted, time: .standard)
                lines.append("\(stamp) [\(log.category)] \(log.composedMessage)")
            }
            let joined = lines.joined(separator: "\n")
            return DiagnosticLogRedactor.capped(DiagnosticLogRedactor.redact(joined))
        } catch {
            return "Recent logs could not be read on this device."
        }
    }
}
