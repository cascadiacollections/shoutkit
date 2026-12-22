import Foundation

/// A playlist body as Unicode scalars, for the parsers' linear scans.
///
/// Scalars rather than `Character`s: a grapheme cluster joins `\r\n` into one
/// character and a combining mark onto the `>` before it, which moved tag and
/// line boundaries. Every delimiter the parsers look for is ASCII, so a scan
/// over scalars sees exactly what the extension's and Android's scans over
/// UTF-16 see.
struct PlaylistText {
    let scalars: [Unicode.Scalar]

    init(_ text: String) {
        scalars = Array(text.unicodeScalars)
    }

    init(scalars: [Unicode.Scalar]) {
        self.scalars = scalars
    }

    var count: Int {
        scalars.count
    }

    /// Where the text starts once a byte-order mark is dropped.
    var startIndex: Int {
        scalars.first == Self.byteOrderMark ? 1 : 0
    }

    func string(_ range: Range<Int>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars[range])
        return String(view)
    }

    /// The scalar at `index`, or `nil` past either end.
    func scalar(at index: Int) -> Unicode.Scalar? {
        index >= 0 && index < scalars.count ? scalars[index] : nil
    }

    /// Whether `literal`, given in lowercase ASCII, is at `index`, ignoring ASCII case.
    func hasLiteral(_ literal: String, at index: Int) -> Bool {
        let utf8 = literal.utf8
        guard index >= 0, index + utf8.count <= scalars.count else { return false }
        var position = index
        for byte in utf8 {
            guard Self.foldedASCII(scalars[position]) == UInt32(byte) else { return false }
            position += 1
        }
        return true
    }

    /// The first index at or after `start`, and before `end`, where `literal`
    /// (lowercase ASCII) begins, ignoring ASCII case.
    func firstIndex(of literal: String, from start: Int, before end: Int? = nil) -> Int? {
        let limit = min(end ?? scalars.count, scalars.count) - literal.utf8.count
        guard let first = literal.utf8.first, start <= limit else { return nil }
        var index = max(start, 0)
        while index <= limit {
            if Self.foldedASCII(scalars[index]) == UInt32(first), hasLiteral(literal, at: index) {
                return index
            }
            index += 1
        }
        return nil
    }

    /// The first index at or after `start`, and before `end`, holding `scalar`.
    func firstIndex(of scalar: Unicode.Scalar, from start: Int, before end: Int? = nil) -> Int? {
        let limit = min(end ?? scalars.count, scalars.count)
        var index = max(start, 0)
        while index < limit {
            if scalars[index] == scalar {
                return index
            }
            index += 1
        }
        return nil
    }

    /// The first index at or after `start` where `literal` begins as a tag
    /// name: followed by white space, `>`, or `/>`, inside `end`.
    func firstTag(_ literal: String, from start: Int, before end: Int? = nil) -> Int? {
        let limit = min(end ?? scalars.count, scalars.count)
        var search = start
        while let index = firstIndex(of: literal, from: search, before: limit) {
            let after = index + literal.utf8.count
            if after < limit {
                let next = scalars[after]
                let isSelfClosing = next == "/" && after + 1 < limit && scalars[after + 1] == ">"
                if next == ">" || Self.isSpace(next) || isSelfClosing {
                    return index
                }
            }
            search = index + 1
        }
        return nil
    }

    /// `range` without the white space at either end.
    func trimmed(_ range: Range<Int>) -> Range<Int> {
        var lower = range.lowerBound
        var upper = range.upperBound
        while lower < upper, Self.isSpace(scalars[lower]) {
            lower += 1
        }
        while upper > lower, Self.isSpace(scalars[upper - 1]) {
            upper -= 1
        }
        return lower ..< upper
    }

    /// The index of the first scalar at or after `index` that is not a space
    /// or tab, or `end`.
    func skippingBlanks(from index: Int, before end: Int) -> Int {
        var position = index
        while position < end, scalars[position] == " " || scalars[position] == "\t" {
            position += 1
        }
        return position
    }

    /// The index of the first scalar at or after `index` that is not white
    /// space, or `end`.
    func skippingSpaces(from index: Int, before end: Int) -> Int {
        var position = index
        while position < end, Self.isSpace(scalars[position]) {
            position += 1
        }
        return position
    }

    /// The index after a run of ASCII digits starting at `index`, before `end`.
    func skippingDigits(from index: Int, before end: Int) -> Int {
        var position = index
        while position < end, ("0" ... "9").contains(scalars[position]) {
            position += 1
        }
        return position
    }

    /// The lines of the text, split at `\r\n`, `\r` and `\n`, after any
    /// byte-order mark. Ranges exclude the line breaks.
    var lines: [Range<Int>] {
        var lines: [Range<Int>] = []
        var lineStart = startIndex
        var index = lineStart
        while index < scalars.count {
            let current = scalars[index]
            guard current == "\n" || current == "\r" else {
                index += 1
                continue
            }
            lines.append(lineStart ..< index)
            index += current == "\r" && scalar(at: index + 1) == "\n" ? 2 : 1
            lineStart = index
        }
        lines.append(lineStart ..< scalars.count)
        return lines
    }

    /// Whether a multiline `^` matches at `index`: the start of the text
    /// (after any byte-order mark) or just after a line terminator.
    func isLineStart(_ index: Int) -> Bool {
        guard index > startIndex else { return index == startIndex }
        return Self.lineTerminators.contains(scalars[index - 1])
    }

    static let byteOrderMark: Unicode.Scalar = "\u{FEFF}"

    private static let lineTerminators: Set<Unicode.Scalar> = ["\n", "\r", "\u{85}", "\u{2028}", "\u{2029}"]

    /// JavaScript's `\s`, which the browser extension's patterns use: ASCII
    /// white space, the Unicode space separators, the line and paragraph
    /// separators and the byte-order mark. U+0085 too, as Android refuses it.
    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09 ... 0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000 ... 0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
            true
        default:
            false
        }
    }

    /// The scalar's value, with ASCII capitals folded to lowercase.
    private static func foldedASCII(_ scalar: Unicode.Scalar) -> UInt32 {
        ("A" ... "Z").contains(scalar) ? scalar.value + 32 : scalar.value
    }
}

/// The first `>` at or after a position, remembered, so a run of tag starts
/// with no `>` between them shares one search. Positions asked for must not
/// go backwards; then the text is scanned once in all.
struct NextScalar {
    private let target: Unicode.Scalar
    private let end: Int
    /// The last answer: `nil` before the first search, `-1` when there is none.
    private var found: Int?

    init(_ target: Unicode.Scalar, before end: Int) {
        self.target = target
        self.end = end
    }

    mutating func index(in text: PlaylistText, from start: Int) -> Int? {
        if found == nil || (found != -1 && (found ?? 0) < start) {
            found = text.firstIndex(of: target, from: start, before: end) ?? -1
        }
        return found == -1 ? nil : found
    }
}
