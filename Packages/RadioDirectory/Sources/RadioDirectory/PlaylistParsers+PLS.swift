import Foundation

extension PlaylistParsers {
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
        guard let playlist = lines[firstSection...].firstIndex(where: { isPLSHeader(in: body, $0) }) else { return [] }
        return lines[(playlist + 1)...].prefix { isSection($0) == false }
    }

    static func isPLSHeader(in body: PlaylistText, _ line: Range<Int>) -> Bool {
        let text = body.trimmed(line)
        return text.count == 10 && body.hasLiteral("[playlist]", at: text.lowerBound)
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
}
