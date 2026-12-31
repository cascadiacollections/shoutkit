import Foundation

/// The playlist formats a station URL can point at instead of a stream.
public enum PlaylistFormat: String, CaseIterable, Sendable {
    /// `[playlist]` with `FileN=` keys (SHOUTcast, Icecast, SomaFM).
    case pls
    /// A plain list of URLs, extended (`#EXTM3U`/`#EXTINF`) or not. Never HLS;
    /// see ``PlaylistParsers/isHLS(_:)``.
    case m3u
    /// XML Shareable Playlist Format: each track's `<location>` (Icecast's
    /// `.xspf` mount listing).
    case xspf
    /// Windows Media metafile (`.asx`, `.wax`, `.wvx`): `<ref href>` and
    /// `<entryref href>`.
    case asx
}

/// The four playlist body formats, read with bounded, linear scans. Ported
/// from the browser extension's `playlist.ts` (shoutkit-browser-extension#287,
/// with #289's linear tag scans) and shoutkit-android#383, so the three
/// clients read the same files the same way.
///
/// XML is not handed to `XMLParser`: no DTD is processed, only the five
/// predefined entities and numeric references are decoded, and comments are
/// skipped, so an XXE or billion-laughs body is just text. Each parser returns
/// raw entries; ``StreamPlaylists`` decides which of them may be played.
enum PlaylistParsers {
    /// Characters a format is sniffed from, as in the extension.
    static let sniffLength = 1024
    /// Most characters between `<ref ` or `<entryref ` and its `>`.
    static let maximumASXAttributes = 2000
    /// Most characters between `<location` and its `>`.
    static let maximumLocationAttributes = 200

    /// Real HLS, master or media playlist: a line that starts with an
    /// `#EXT-X-` tag, after spaces or tabs.
    static func isHLS(_ text: String) -> Bool {
        let body = PlaylistText(text)
        var index = body.startIndex
        while index < body.count {
            if body.isLineStart(index) {
                let tag = body.skippingBlanks(from: index, before: body.count)
                if body.hasLiteral("#ext-x-", at: tag) {
                    return true
                }
                index = max(tag, index + 1)
            } else {
                index += 1
            }
        }
        return false
    }

    /// `FileN=` values from `[playlist]` (or from a headerless file), ordered
    /// by N and then by line. Keys are case-insensitive and blank values are skipped.
    static func parsePLS(_ text: String) -> [String] {
        let body = PlaylistText(text)
        var found: [(order: PLSOrder, url: String)] = []
        for (line, range) in plsEntryLines(in: body).enumerated() {
            guard let entry = plsEntry(in: body, range) else { continue }
            found.append((PLSOrder(number: entry.number, line: line), entry.value))
        }
        return found.sorted { $0.order < $1.order }.map(\.url)
    }

    private static func plsEntryLines(in body: PlaylistText) -> ArraySlice<Range<Int>> {
        func isSection(_ line: Range<Int>) -> Bool {
            let text = body.trimmed(line)
            return text.count >= 2 && body.scalars[text.lowerBound] == "[" && body.scalars[text.upperBound - 1] == "]"
        }

        let lines = body.lines
        guard let firstSection = lines.firstIndex(where: isSection) else { return lines[...] }
        guard let playlist = lines[firstSection...].firstIndex(where: { line in
            let text = body.trimmed(line)
            return text.count == 10 && body.hasLiteral("[playlist]", at: text.lowerBound)
        }) else { return [] }
        return lines[(playlist + 1)...].prefix { isSection($0) == false }
    }

    /// Where a `FileN=` entry goes: by N, then by line.
    private struct PLSOrder: Comparable {
        let number: Int
        let line: Int

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.number, lhs.line) < (rhs.number, rhs.line)
        }
    }

    /// `^\s*file(\d{1,9})\s*=(.*)$` on one line: the number and the trimmed value.
    private static func plsEntry(in body: PlaylistText, _ range: Range<Int>) -> (number: Int, value: String)? {
        let key = body.skippingSpaces(from: range.lowerBound, before: range.upperBound)
        guard body.hasLiteral("file", at: key), key + 4 <= range.upperBound else { return nil }
        let digitsEnd = body.skippingDigits(from: key + 4, before: range.upperBound)
        guard (1 ... 9).contains(digitsEnd - key - 4) else { return nil }
        let equals = body.skippingSpaces(from: digitsEnd, before: range.upperBound)
        guard body.scalar(at: equals) == "=", equals < range.upperBound,
              let number = Int(body.string(key + 4 ..< digitsEnd))
        else {
            return nil
        }
        let value = body.trimmed(equals + 1 ..< range.upperBound)
        return value.isEmpty ? nil : (number, body.string(value))
    }

    /// Plain and extended M3U: every line that is not blank or a `#` comment.
    static func parseM3U(_ text: String) -> [String] {
        let body = PlaylistText(text)
        return body.lines.compactMap { range in
            let line = body.trimmed(range)
            guard line.isEmpty == false, body.scalars[line.lowerBound] != "#" else { return nil }
            return body.string(line)
        }
    }

    /// Each track's `<location>`, not the playlist's own (which says where
    /// the list lives). An unclosed `<location>` ends the list.
    static func parseXSPF(_ text: String) -> [String] {
        let body = strippingXMLComments(text)
        let tracks = body.firstTag("<tracklist", from: 0) ?? 0
        var tagEnd = NextScalar(">", before: body.count)
        var urls: [String] = []
        var cursor = tracks
        while let contentStart = nextLocationOpen(in: body, from: cursor, tagEnd: &tagEnd),
              let close = nextLocationClose(in: body, from: contentStart) {
            let url = unwrappingCDATA(body, contentStart ..< close.lowerBound)
            if url.isEmpty == false {
                urls.append(url)
            }
            cursor = close.upperBound
        }
        return urls
    }

    /// Just past the `>` of the next `<location>` open tag at or after
    /// `start`. Matches what `<location(?:\s[^>]{0,200})?>` matches, without
    /// rescanning up to 200 characters from every `<location `.
    private static func nextLocationOpen(in body: PlaylistText, from start: Int, tagEnd: inout NextScalar) -> Int? {
        var search = start
        while let open = body.firstIndex(of: "<location", from: search) {
            let after = open + 9
            // No `>` from here on, so no later tag can close either.
            guard let end = tagEnd.index(in: body, from: after) else { return nil }
            if end == after {
                return end + 1
            }
            if let next = body.scalar(at: after), PlaylistText.isSpace(next),
               end - (after + 1) <= maximumLocationAttributes {
                return end + 1
            }
            search = after
        }
        return nil
    }

    /// The next `</location\s*>` at or after `start`.
    private static func nextLocationClose(in body: PlaylistText, from start: Int) -> Range<Int>? {
        var search = start
        while let close = body.firstIndex(of: "</location", from: search) {
            let end = body.skippingSpaces(from: close + 10, before: body.count)
            if body.scalar(at: end) == ">" {
                return close ..< end + 1
            }
            search = close + 1
        }
        return nil
    }

    /// `<ref href>` and `<entryref href>` in document order; ASX names are not
    /// case-sensitive.
    ///
    /// The extension's first `<(?:ref|entryref)\s([^>]{0,2000})>` rescanned up
    /// to 2000 characters from every `<ref `. Here each tag start is found once
    /// and each `>` once, with the same matches: a tag ends at the first `>`,
    /// at most 2000 characters on, and a tag start inside a matched tag is
    /// skipped.
    static func parseASX(_ text: String) -> [String] {
        let body = strippingXMLComments(text)
        var tagEnd = NextScalar(">", before: body.count)
        var urls: [String] = []
        var search = 0
        while let attributes = nextASXAttributes(in: body, from: search) {
            // No `>` from here on, so no later tag can close either.
            guard let end = tagEnd.index(in: body, from: attributes) else { break }
            guard end - attributes <= maximumASXAttributes else {
                search = attributes
                continue
            }
            search = end + 1
            if let url = href(in: body, attributes ..< end) {
                urls.append(url)
            }
        }
        return urls
    }

    /// Where the attributes of the next `<ref ` or `<entryref ` start.
    private static func nextASXAttributes(in body: PlaylistText, from start: Int) -> Int? {
        var search = start
        while let open = body.firstIndex(of: "<", from: search) {
            for name in ["ref", "entryref"] where body.hasLiteral(name, at: open + 1) {
                let space = open + 1 + name.utf8.count
                if let next = body.scalar(at: space), PlaylistText.isSpace(next) {
                    return space + 1
                }
            }
            search = open + 1
        }
        return nil
    }

    /// `(?:^|\s)href\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))` in one tag's
    /// attributes, decoded and trimmed.
    private static func href(in body: PlaylistText, _ range: Range<Int>) -> String? {
        var doubleQuote = NextScalar("\"", before: range.upperBound)
        var singleQuote = NextScalar("'", before: range.upperBound)
        var search = range.lowerBound
        while let name = body.firstIndex(of: "href", from: search, before: range.upperBound) {
            search = name + 1
            guard name == range.lowerBound || PlaylistText.isSpace(body.scalars[name - 1]) else { continue }
            let equals = body.skippingSpaces(from: name + 4, before: range.upperBound)
            guard equals < range.upperBound, body.scalars[equals] == "=" else { continue }
            let start = body.skippingSpaces(from: equals + 1, before: range.upperBound)
            guard let value = attributeValue(in: body, from: start, before: range.upperBound,
                                             quotes: &doubleQuote, &singleQuote)
            else {
                continue
            }
            let url = decodeXMLText(body.string(value))
            let trimmed = PlaylistText(url).trimmed(0 ..< url.unicodeScalars.count)
            return trimmed.isEmpty ? nil : PlaylistText(url).string(trimmed)
        }
        return nil
    }

    /// A quoted or bare attribute value starting at `start`, without its quotes.
    private static func attributeValue(
        in body: PlaylistText,
        from start: Int,
        before end: Int,
        quotes doubleQuote: inout NextScalar,
        _ singleQuote: inout NextScalar,
    ) -> Range<Int>? {
        guard let first = body.scalar(at: start), start < end else { return nil }
        if first == "\"" {
            return doubleQuote.index(in: body, from: start + 1).map { start + 1 ..< $0 }
        }
        if first == "'" {
            return singleQuote.index(in: body, from: start + 1).map { start + 1 ..< $0 }
        }
        var stop = start
        while stop < end, isBareValueScalar(body.scalars[stop]) {
            stop += 1
        }
        return stop > start ? start ..< stop : nil
    }

    private static func isBareValueScalar(_ scalar: Unicode.Scalar) -> Bool {
        PlaylistText.isSpace(scalar) == false && scalar != "\"" && scalar != "'" && scalar != ">"
    }

    /// The format `text` is written in, read from the body alone: servers
    /// often send a playlist under the wrong name, such as a bare URL list at
    /// `listen.pls`. M3U when nothing else fits.
    static func sniffFormat(_ text: String) -> PlaylistFormat {
        // As on Android, a byte-order mark is dropped before the whole-body
        // checks too, so a `File1=` on the first line still reads as PLS.
        let body = PlaylistText(text)
        let headEnd = min(body.startIndex + sniffLength, body.count)
        let head = body.skippingSpaces(from: body.startIndex, before: headEnd)
        if body.hasLiteral("[playlist]", at: head), head + 10 <= headEnd {
            return .pls
        }
        if body.hasLiteral("#extm3u", at: head), head + 7 <= headEnd {
            return .m3u
        }
        if body.firstTag("<asx", from: head, before: headEnd) != nil {
            return .asx
        }
        if body.firstTag("<playlist", from: head, before: headEnd) != nil {
            return .xspf
        }
        return sniffBody(body)
    }

    private static func sniffBody(_ body: PlaylistText) -> PlaylistFormat {
        if hasPLSKeyLine(body) {
            return .pls
        }
        if nextASXAttributes(in: body, from: body.startIndex) != nil {
            return .asx
        }
        if body.firstTag("<location", from: body.startIndex) != nil {
            return .xspf
        }
        return .m3u
    }

    /// A line matching `^[ \t]*file\d{1,9}[ \t]*=`.
    private static func hasPLSKeyLine(_ body: PlaylistText) -> Bool {
        var index = body.startIndex
        while let key = body.firstIndex(of: "file", from: index) {
            index = key + 1
            guard isAfterBlanksAtLineStart(body, key) else { continue }
            let digitsEnd = body.skippingDigits(from: key + 4, before: body.count)
            guard (1 ... 9).contains(digitsEnd - key - 4) else { continue }
            if body.scalar(at: body.skippingBlanks(from: digitsEnd, before: body.count)) == "=" {
                return true
            }
        }
        return false
    }

    /// Whether only spaces and tabs stand between the start of `index`'s line and `index`.
    private static func isAfterBlanksAtLineStart(_ body: PlaylistText, _ index: Int) -> Bool {
        var position = index
        while position > body.startIndex, body.scalars[position - 1] == " " || body.scalars[position - 1] == "\t" {
            position -= 1
        }
        return body.isLineStart(position)
    }

    /// The raw entries of `text` read as `format`, before any URL rule is applied.
    static func parse(_ text: String, as format: PlaylistFormat) -> [String] {
        switch format {
        case .pls: parsePLS(text)
        case .m3u: parseM3U(text)
        case .xspf: parseXSPF(text)
        case .asx: parseASX(text)
        }
    }

    /// A `<location>`'s text: the trimmed inside of a CDATA section, or
    /// anything else with its references decoded.
    private static func unwrappingCDATA(_ body: PlaylistText, _ range: Range<Int>) -> String {
        let trimmed = body.trimmed(range)
        // Case-sensitive, as XML is.
        if trimmed.count >= 12,
           body.string(trimmed.lowerBound ..< trimmed.lowerBound + 9) == "<![CDATA[",
           body.string(trimmed.upperBound - 3 ..< trimmed.upperBound) == "]]>" {
            return body.string(body.trimmed(trimmed.lowerBound + 9 ..< trimmed.upperBound - 3))
        }
        return decodeXMLText(body.string(trimmed))
    }
}
