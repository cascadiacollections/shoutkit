// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
@testable import SettingsFeatureCore
import Testing

struct DiagnosticLogRedactorTests {
    @Test func `stream URLs become host and port labels`() {
        let line = "trying https://user:pw@ice1.example.com:8443/k/abc123/live.mp3?token=secret#x"
        let redacted = DiagnosticLogRedactor.redact(line)
        #expect(redacted.contains("ice1.example.com:8443"))
        #expect(redacted.contains("secret") == false)
        #expect(redacted.contains("user:pw") == false)
        #expect(redacted.contains("/k/abc123") == false)
    }

    @Test func `IPv6 hosts keep brackets after redaction`() {
        let redacted = DiagnosticLogRedactor.redact("stream http://[::1]:8000/live?token=secret")
        #expect(redacted.contains("[::1]:8000"))
        #expect(redacted.contains("secret") == false)
    }

    @Test func `bearer tokens and leftover query credentials are stripped`() {
        let text = "Authorization: Bearer abc.def.ghi leftover ?sid=session-token"
        let redacted = DiagnosticLogRedactor.redact(text)
        #expect(redacted.contains("abc.def.ghi") == false)
        #expect(redacted.contains("session-token") == false)
        #expect(redacted.contains("(redacted)"))
    }

    @Test func `non-bearer authorization headers and quoted query secrets are stripped on one line`() {
        let text = [
            "Authorization: Basic dXNlcjpwYXNz",
            "Proxy-Authorization: Digest username=\"alice\", response=\"deadbeef\"",
            "Authorization: Bearer",
            "stream started normally",
            "failed ?token=\"secret with spaces\"&mode=live",
        ].joined(separator: "\n")

        let redacted = DiagnosticLogRedactor.redact(text)
        let lines = redacted.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        #expect(lines.count == 5)
        #expect(redacted.contains("dXNlcjpwYXNz") == false)
        #expect(redacted.contains("deadbeef") == false)
        #expect(redacted.contains("secret") == false)
        #expect(redacted.contains("with spaces") == false)
        #expect(lines[3] == "stream started normally")
        #expect(lines[4].contains("&mode=live"))
    }

    @Test func `capped logs keep the newest suffix`() {
        let text = String(repeating: "a", count: 20) + "TAIL"
        let capped = DiagnosticLogRedactor.capped(text, maxCharacters: 4)
        #expect(capped.hasSuffix("TAIL"))
        #expect(capped.hasPrefix("…"))
    }

    @Test func `capped logs return empty for non-positive limits without trapping`() {
        #expect(DiagnosticLogRedactor.capped("hello", maxCharacters: 0).isEmpty)
        #expect(DiagnosticLogRedactor.capped("hello", maxCharacters: -5).isEmpty)
        #expect(DiagnosticLogRedactor.capped("", maxCharacters: 0).isEmpty)
    }
}

struct DiagnosticReportFormatterTests {
    @Test func `share text includes version device description and redacted logs`() {
        let text = DiagnosticReportFormatter.shareText(for: sampleContext())
        #expect(text.contains("0.5.1 (31) · abcdef0"))
        #expect(text.contains("iPhone18,1, iOS 26.1"))
        #expect(text.contains("station stalled"))
        #expect(text.contains("ice1.example.com"))
        #expect(text.contains("token=secret") == false)
        #expect(text.contains("Screenshot: included"))
    }

    @Test func `attachment summary names the screenshot only when included`() {
        let withShot = DiagnosticReportFormatter.attachmentSummary(
            includesScreenshot: true,
            logLineCount: 3,
        )
        #expect(withShot.contains("screenshot"))
        #expect(withShot.contains("Nothing is sent until you share it."))

        let withoutShot = DiagnosticReportFormatter.attachmentSummary(
            includesScreenshot: false,
            logLineCount: 1,
        )
        #expect(withoutShot.contains("screenshot") == false)
        #expect(withoutShot.contains("1 recent log line"))
    }
}

struct GitHubIssueURLBuilderTests {
    @Test func `issue URL uses the bug report template and prefilled fields`() throws {
        let url = GitHubIssueURLBuilder.url(for: sampleContext())
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })

        #expect(url.absoluteString.hasPrefix(GitHubIssueURLBuilder.newIssueBase))
        #expect(values["template"] == "bug_report.yml")
        #expect(values["device"] == "iPhone18,1, iOS 26.1")
        #expect(values["app-version"] == "0.5.1 (31) · abcdef0")
        let description = try #require(values["description"])
        #expect(description.contains("station stalled"))
        #expect(description.contains("attach it to this issue"))
        #expect(description.contains("token=secret") == false)
        #expect(url.absoluteString.count <= GitHubIssueURLBuilder.maxURLLength)
    }

    @Test(arguments: ["\n", "\r\n", "\r", "\u{2028}"])
    func `issue title uses only the first line`(lineBreak: String) throws {
        var context = sampleContext()
        context.userDescription = "station stalled\(lineBreak)after changing stations"
        let url = GitHubIssueURLBuilder.url(for: context)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let description = try #require(items.first { $0.name == "description" }?.value)

        #expect(items.first { $0.name == "title" }?.value == "station stalled")
        #expect(description.contains(context.userDescription))
    }

    @Test func `long Unicode reports fit the encoded URL length cap`() throws {
        let grapheme = "👩🏽‍🚀"
        var context = sampleContext()
        context.userDescription = String(repeating: grapheme, count: 1300)

        let url = GitHubIssueURLBuilder.url(for: context)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })

        #expect(url.absoluteString.utf8.count <= GitHubIssueURLBuilder.maxURLLength)
        #expect(values["template"] == "bug_report.yml")
        #expect(values["device"] == context.deviceAndOS)
        #expect(values["app-version"] == context.versionString)
        for field in ["title", "description"] {
            let text = try #require(values[field])
            let prefix = text.dropLast()
            #expect(text.last == "…")
            #expect(!prefix.isEmpty)
            #expect(prefix.allSatisfy { String($0) == grapheme })
        }
    }

    @Test func `long reports truncate to the URL length cap`() {
        var context = sampleContext()
        let line = "log line https://ice.example.com/live?token=secret\n"
        context.logText = String(repeating: line, count: 400)
        context.userDescription = String(repeating: "the player froze ", count: 200)
        let url = GitHubIssueURLBuilder.url(for: context)
        #expect(url.absoluteString.count <= GitHubIssueURLBuilder.maxURLLength)
        #expect(url.absoluteString.contains("token=secret") == false)
    }
}

private func sampleContext() -> DiagnosticReportContext {
    DiagnosticReportContext(
        versionString: "0.5.1 (31) · abcdef0",
        appVersion: "0.5.1",
        buildNumber: "31",
        systemName: "iOS",
        systemVersion: "26.1",
        deviceModel: "iPhone18,1",
        userDescription: "station stalled",
        includesScreenshot: true,
        logText: "failed https://ice1.example.com/live?token=secret",
    )
}
