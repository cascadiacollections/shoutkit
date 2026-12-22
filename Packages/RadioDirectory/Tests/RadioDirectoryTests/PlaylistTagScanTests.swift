import Foundation
@testable import RadioDirectory
import Testing

// The XSPF and ASX tag scans, after shoutkit-browser-extension#289: they must
// match exactly what #287's regular expressions matched, and run in linear
// time on hostile bodies. #287's expressions are kept here as the reference,
// run through NSRegularExpression. Generated bodies use only ASCII white
// space, where ICU's `\s` and JavaScript's agree.

private enum Legacy {
    static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        Range(match.range(at: index), in: text).map { String(text[$0]) }
    }

    static func stripComments(_ text: String) -> String {
        PlaylistParsers.strippingXMLComments(text).string(0 ..< PlaylistParsers.strippingXMLComments(text).count)
    }

    static func parseASX(_ text: String) -> [String] {
        let body = stripComments(text)
        let hrefPattern = "(?:^|\\s)href\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))"
        return matches("<(?:ref|entryref)\\s([^>]{0,2000})>", in: body).compactMap { match in
            guard let attributes = group(match, 1, in: body),
                  let href = matches(hrefPattern, in: attributes).first
            else {
                return nil
            }
            let raw = (1 ... 3).lazy.compactMap { group(href, $0, in: attributes) }.first ?? ""
            let url = PlaylistParsers.decodeXMLText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            return url.isEmpty ? nil : url
        }
    }

    static func parseXSPF(_ text: String) -> [String] {
        let body = stripComments(text)
        let tracks = matches("<trackList(?:\\s|>|/>)", in: body).first
            .flatMap { Range($0.range, in: body) }
            .map { String(body[$0.lowerBound...]) } ?? body
        let nsTracks = tracks as NSString
        guard let open = try? NSRegularExpression(pattern: "<location(?:\\s[^>]{0,200})?>", options: .caseInsensitive),
              let close = try? NSRegularExpression(pattern: "</location\\s*>", options: .caseInsensitive)
        else {
            return []
        }
        var urls: [String] = []
        var cursor = 0
        while let start = open.firstMatch(
            in: tracks,
            range: NSRange(location: cursor, length: nsTracks.length - cursor),
        ) {
            let contentStart = start.range.upperBound
            let rest = NSRange(location: contentStart, length: nsTracks.length - contentStart)
            guard let end = close.firstMatch(in: tracks, range: rest) else { break }
            let contentLength = end.range.location - contentStart
            let content = nsTracks.substring(with: NSRange(location: contentStart, length: contentLength))
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = trimmed.hasPrefix("<![CDATA[") && trimmed.hasSuffix("]]>") && trimmed.utf16.count >= 12
                ? String(trimmed.dropFirst(9).dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                : PlaylistParsers.decodeXMLText(trimmed)
            if url.isEmpty == false {
                urls.append(url)
            }
            cursor = end.range.upperBound
        }
        return urls
    }
}

private func repeated(_ pattern: String, toLength length: Int = StreamPlaylists.maximumBytes) -> String {
    String(String(repeating: pattern, count: length / pattern.count + 1).prefix(length))
}

private func elapsedMilliseconds(_ work: () -> Void) -> Double {
    let clock = ContinuousClock()
    let elapsed = clock.measure(work)
    return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
}

// MARK: - The same matches as #287

@Test
func `ends an ASX tag at the first >, at most 2000 characters on`() {
    let tag = { (length: Int) in "<ref href=u " + String(repeating: "a", count: length - 7) + ">" }
    for length in [1999, 2000, 2001, 2002] {
        #expect(PlaylistParsers.parseASX(tag(length)) == Legacy.parseASX(tag(length)), "\(length)")
    }
    #expect(PlaylistParsers.parseASX(tag(2000)) == ["u"])
    #expect(PlaylistParsers.parseASX(tag(2001)).isEmpty)
}

@Test
func `skips a tag start inside a matched ASX tag`() {
    let text = "<ref href=a <ref href=b><entryref href=next>"
    #expect(PlaylistParsers.parseASX(text) == ["a", "next"])
    #expect(PlaylistParsers.parseASX(text) == Legacy.parseASX(text))
}

@Test
func `moves past an ASX tag start whose > is too far away`() {
    for run in [1985, 1986, 1987, 2001] {
        let text = "<ref " + String(repeating: "a", count: run) + "<ref href=late>"
        #expect(PlaylistParsers.parseASX(text) == Legacy.parseASX(text), "\(run)")
    }
    #expect(PlaylistParsers.parseASX("<ref " + String(repeating: "a", count: 1990) + "<ref href=late>") == ["late"])
    #expect(PlaylistParsers.parseASX("<ref href=x").isEmpty)
}

@Test
func `ends an XSPF location tag at the first >, at most 200 characters on`() {
    for length in [199, 200, 201] {
        let text = "<trackList><location " + String(repeating: "a", count: length) + ">u</location>"
        #expect(PlaylistParsers.parseXSPF(text) == Legacy.parseXSPF(text), "\(length)")
    }
    #expect(PlaylistParsers.parseXSPF("<location " + String(repeating: "a", count: 199) + ">u</location>") == ["u"])
    #expect(PlaylistParsers.parseXSPF("<location " + String(repeating: "a", count: 201) + ">u</location>").isEmpty)
    #expect(PlaylistParsers.parseXSPF("<locationx>u</location><location>v</location>") == ["v"])
}

/// Tag pieces, long runs that straddle the limits, and noise.
private let soupTokens = [
    "<ref ", "<REF\t", "<entryref ", "<ref", "ref ", "href=", "HREF = \"", "href='", "http://a.example/s",
    "<location", "<location ", "<LOCATION>", "</location>", "</location >", "<trackList>", "<![CDATA[", "]]>",
    "<!--", "-->", "&amp;", "&#x41;", "\"", "'", ">", "/>", " ", "\n", "\t",
    String(repeating: "a", count: 190), String(repeating: "a", count: 1990),
]

@Test
func `reads any tag soup the same as #287`() {
    PlaylistProperty.forAll(salt: 289) { generator, run in
        var text = ""
        for _ in 0 ..< Int.random(in: 0 ..< 80, using: &generator) {
            if Int.random(in: 0 ..< 5, using: &generator) == 0 {
                text += String((0 ..< Int.random(in: 0 ..< 8, using: &generator)).map { _ in
                    Character(Unicode.Scalar(UInt8.random(in: 0x21 ..< 0x7F, using: &generator)))
                })
            } else {
                text += soupTokens.randomElement(using: &generator) ?? ""
            }
        }
        #expect(PlaylistParsers.parseASX(text) == Legacy.parseASX(text), "run \(run): \(String(reflecting: text))")
        #expect(PlaylistParsers.parseXSPF(text) == Legacy.parseXSPF(text), "run \(run): \(String(reflecting: text))")
    }
}

// MARK: - Time on hostile bodies

/// Generous: a debug build parses these in a few milliseconds.
private let budgetMilliseconds = 500.0

private let hostile: [PlaylistFormat: [String]] = [
    .pls: ["File1=", "file1" + String(repeating: " ", count: 500), String(repeating: " ", count: 200) + "file",
           "[playlist]\n", String(repeating: "a", count: 31) + "\n", "\r", " "],
    .m3u: ["#EXT-X-", String(repeating: " \t", count: 100) + "#EXT", "#EXTM3U\n", "\r", " "],
    .xspf: ["<location ", "<location>", "<location " + String(repeating: "a", count: 195), "</location ",
            "<trackList><location>x</location" + String(repeating: " ", count: 1000), "<trackList", "<!--",
            "<![CDATA[", "&#x1;"],
    .asx: ["<ref ", "<entryref ", "<REF\t", "<ref href=", "<ref href=\"",
           "<ref " + String(repeating: " href  \t", count: 200) + ">", "<ref " + String(repeating: "a", count: 1990),
           "<!--", "&#x"],
]

@Test(arguments: PlaylistFormat.allCases)
func `parses hostile 64 KiB bodies in bounded time`(format: PlaylistFormat) {
    for pattern in hostile[format] ?? [] {
        let text = repeated(pattern)
        let label = "\(format) on \(String(reflecting: String(pattern.prefix(24))))"
        #expect(elapsedMilliseconds { _ = PlaylistParsers.parse(text, as: format) } < budgetMilliseconds, "\(label)")
        #expect(elapsedMilliseconds {
            _ = StreamPlaylists.entries(in: text, base: PlaylistProperty.base)
        } < budgetMilliseconds, "entries: \(label)")
    }
}

/// shoutkit-android#383's adversarial repeats, through every parser.
@Test
func `parse a capped body of adversarial repeats in bounded time`() {
    let patterns = ["<ref ", "<location>", "<location ", "<!--", "<trackList", "File1=", "&#x1;", "#EXT-X-",
                    String(repeating: "a", count: 31) + "\n", "\r", "<asx <ref href=", "https://a.example/\n"]
    for pattern in patterns {
        let text = repeated(pattern)
        for format in PlaylistFormat.allCases {
            #expect(elapsedMilliseconds { _ = PlaylistParsers.parse(text, as: format) } < budgetMilliseconds,
                    "\(format) on \(String(reflecting: pattern))")
        }
    }
}

@Test
func `scans ASX and XSPF tags in linear time`() {
    // 16 times the cap, so a per-tag rescan shows: #287's ASX expression
    // costs about 2000 steps per tag start here, the scan one.
    for (format, pattern) in [(PlaylistFormat.asx, "<ref "), (.asx, "<entryref\t"), (.xspf, "<location ")] {
        let text = repeated(pattern, toLength: 16 * StreamPlaylists.maximumBytes)
        #expect(elapsedMilliseconds { _ = PlaylistParsers.parse(text, as: format) } < 4 * budgetMilliseconds,
                "\(format) on 1 MiB of \(String(reflecting: pattern))")
    }
}
