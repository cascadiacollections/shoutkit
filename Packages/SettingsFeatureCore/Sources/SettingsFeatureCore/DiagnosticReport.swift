// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Values that go into a problem report. Nothing here is sent anywhere until
/// the listener shares it.
public struct DiagnosticReportContext: Equatable, Sendable {
    public var versionString: String
    public var appVersion: String
    public var buildNumber: String
    public var systemName: String
    public var systemVersion: String
    public var deviceModel: String
    public var userDescription: String
    public var includesScreenshot: Bool
    public var logText: String

    public init(
        versionString: String,
        appVersion: String,
        buildNumber: String,
        systemName: String,
        systemVersion: String,
        deviceModel: String,
        userDescription: String,
        includesScreenshot: Bool,
        logText: String,
    ) {
        self.versionString = versionString
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.systemName = systemName
        self.systemVersion = systemVersion
        self.deviceModel = deviceModel
        self.userDescription = userDescription
        self.includesScreenshot = includesScreenshot
        self.logText = logText
    }

    public var deviceAndOS: String {
        "\(deviceModel), \(systemName) \(systemVersion)"
    }
}

/// Plain-text report shared through the system share sheet.
public enum DiagnosticReportFormatter {
    public static func shareText(for context: DiagnosticReportContext) -> String {
        let description = context.userDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let descriptionBlock = description.isEmpty ? "(no description)" : description
        let screenshotLine = context.includesScreenshot
            ? "Screenshot: included"
            : "Screenshot: not included"
        let logs = DiagnosticLogRedactor.capped(DiagnosticLogRedactor.redact(context.logText))
        let logBlock = logs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "(no recent logs)"
            : logs

        return """
        ShoutKit problem report

        What happened:
        \(descriptionBlock)

        App: \(context.versionString)
        Device: \(context.deviceAndOS)
        \(screenshotLine)

        Recent logs (redacted):
        \(logBlock)
        """
    }

    /// Short summary shown on the report sheet before anything is shared.
    public static func attachmentSummary(includesScreenshot: Bool, logLineCount: Int) -> String {
        var parts = [
            "app version and build",
            "device model and OS version",
            "\(logLineCount) recent log \(logLineCount == 1 ? "line" : "lines")",
        ]
        if includesScreenshot {
            parts.append("screenshot")
        }
        return "This report will include " + parts.joined(separator: ", ")
            + ". Nothing is sent until you share it."
    }
}
