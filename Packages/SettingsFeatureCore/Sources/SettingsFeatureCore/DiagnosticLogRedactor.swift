// SPDX-FileCopyrightText: 2026 Kevin T. Coughlin and ShoutKit contributors
//
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Playback

/// Redacts stream URLs and credential-looking tokens from diagnostic text
/// before it is shown or shared. URL replacement uses ``URL/playbackLogLabel``.
public enum DiagnosticLogRedactor {
    /// Soft cap for the recent-log section of a report.
    public static let defaultMaxCharacters = 48000

    private static let urlPattern = compiled(#"https?://[^\s<>"']+"#, options: [.caseInsensitive])
    private static let authorizationPattern = compiled(
        #"(?i)\b((?:proxy-)?authorization[ \t]*[:=][ \t]*)\S[^\r\n]*"#,
    )
    private static let credentialQueryPattern = compiled(
        #"(?i)([?&](?:token|sid|password|passwd|pwd|auth|key|api[_-]?key|access[_-]?token)=)"#
            + #"(?:"[^"\r\n]*"|'[^'\r\n]*'|[^&\s]+)"#,
    )

    /// Replaces URLs with host:port labels and strips leftover credentials.
    public static func redact(_ text: String) -> String {
        var result = replaceURLs(in: text)
        result = replace(authorizationPattern, in: result, template: "$1(redacted)")
        result = replace(credentialQueryPattern, in: result, template: "$1(redacted)")
        return result
    }

    /// Keeps the newest suffix of `text` when it exceeds `maxCharacters`.
    public static func capped(_ text: String, maxCharacters: Int = defaultMaxCharacters) -> String {
        guard maxCharacters > 0 else { return "" }
        guard text.count > maxCharacters else { return text }
        let start = text.index(text.endIndex, offsetBy: -maxCharacters)
        return "…\n" + text[start...]
    }

    private static func replaceURLs(in text: String) -> String {
        let nsText = text as NSString
        let matches = urlPattern.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard matches.isEmpty == false else { return text }

        var result = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            var raw = String(result[range])
            let trailing = trailingPunctuation(in: raw)
            if trailing.isEmpty == false {
                raw.removeLast(trailing.count)
            }
            let label = URL(string: raw)?.playbackLogLabel ?? "(redacted URL)"
            result.replaceSubrange(range, with: label + trailing)
        }
        return result
    }

    private static func trailingPunctuation(in raw: String) -> String {
        var trailing = ""
        for character in raw.reversed() {
            if "),.;]>\"'".contains(character) {
                trailing.insert(character, at: trailing.startIndex)
            } else {
                break
            }
        }
        return trailing
    }

    private static func replace(
        _ regex: NSRegularExpression,
        in text: String,
        template: String,
    ) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    private static func compiled(
        _ pattern: String,
        options: NSRegularExpression.Options = [],
    ) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            preconditionFailure("Invalid diagnostic redaction pattern: \(error)")
        }
    }
}
