// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Builds a prefilled GitHub bug-report URL that matches
/// `.github/ISSUE_TEMPLATE/bug_report.yml`. Screenshots cannot ride in the URL;
/// the body notes that they can be attached on GitHub.
public enum GitHubIssueURLBuilder {
    public static let newIssueBase = "https://github.com/cascadiacollections/shoutkit/issues/new"
    public static let bugReportTemplate = "bug_report.yml"
    /// Conservative cap: GitHub and Safari both reject very long URLs.
    public static let maxURLLength = 7500

    public static func url(for context: DiagnosticReportContext) -> URL {
        let title = issueTitle(from: context.userDescription)
        var description = issueDescription(for: context, includeLogs: true)
        var built = makeURL(
            title: title,
            description: description,
            device: context.deviceAndOS,
            appVersion: context.versionString,
        )

        if built.absoluteString.utf8.count > maxURLLength {
            description = issueDescription(for: context, includeLogs: false)
            built = makeURL(
                title: title,
                description: description,
                device: context.deviceAndOS,
                appVersion: context.versionString,
            )
        }

        if built.absoluteString.utf8.count > maxURLLength {
            // One UTF-8 byte can become three URL bytes ("%XX"). These
            // budgets leave room for the base URL and fixed query fields.
            built = makeURL(
                title: truncatedUTF8(title, limit: 320),
                description: truncatedUTF8(description, limit: 1200),
                device: truncatedUTF8(context.deviceAndOS, limit: 256),
                appVersion: truncatedUTF8(context.versionString, limit: 256),
            )
        }

        return built
    }

    private static func issueTitle(from description: String) -> String {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Problem report"
        }
        let firstLine = String(trimmed.prefix { !$0.isNewline })
        return truncated(firstLine, limit: 80)
    }

    private static func issueDescription(
        for context: DiagnosticReportContext,
        includeLogs: Bool,
    ) -> String {
        let description = context.userDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = [
            description.isEmpty ? "(no description)" : description,
            "",
            "App: \(context.versionString)",
            "Device: \(context.deviceAndOS)",
        ]
        if context.includesScreenshot {
            lines.append("A screenshot was captured in the app. Please attach it to this issue.")
        }
        if includeLogs {
            let logs = DiagnosticLogRedactor.capped(
                DiagnosticLogRedactor.redact(context.logText),
                maxCharacters: 2500,
            )
            if logs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                lines.append("")
                lines.append("Recent logs (redacted):")
                lines.append(logs)
            }
        } else {
            lines.append("")
            lines.append("Recent logs were omitted because the GitHub URL length limit was reached.")
        }
        return lines.joined(separator: "\n")
    }

    private static func makeURL(
        title: String,
        description: String,
        device: String,
        appVersion: String,
    ) -> URL {
        var components = URLComponents(string: newIssueBase) ?? URLComponents()
        components.queryItems = [
            URLQueryItem(name: "template", value: bugReportTemplate),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "description", value: description),
            URLQueryItem(name: "device", value: device),
            URLQueryItem(name: "app-version", value: appVersion),
        ]
        return components.url ?? URL(fileURLWithPath: "/")
    }

    /// Fits the byte budget without splitting a visible character.
    private static func truncatedUTF8(_ text: String, limit: Int) -> String {
        guard text.utf8.count > limit else { return text }
        let ellipsis = "…"
        var remaining = limit - ellipsis.utf8.count
        let prefix = text.prefix { character in
            remaining -= String(character).utf8.count
            return remaining >= 0
        }
        return String(prefix) + ellipsis
    }

    private static func truncated(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: max(0, limit - 1))
        return String(text[..<end]) + "…"
    }
}
