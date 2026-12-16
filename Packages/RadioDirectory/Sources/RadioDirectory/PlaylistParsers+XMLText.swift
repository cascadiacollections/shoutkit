import Foundation

// The XML text rules the XSPF and ASX parsers share: character references
// and comments. Nothing here reads a DTD, so an entity a DOCTYPE declares
// stays as text.

extension PlaylistParsers {
    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
    ]

    /// XML's five predefined entities and numeric references. Anything else,
    /// including entities a DOCTYPE declares, is left as text: nothing is ever
    /// loaded or expanded.
    static func decodeXMLText(_ text: String) -> String {
        let body = PlaylistText(text)
        var output = String.UnicodeScalarView()
        var index = 0
        while index < body.count {
            let scalar = body.scalars[index]
            if scalar == "&", let reference = reference(in: body, at: index) {
                output.append(contentsOf: reference.decoded)
                index = reference.end
            } else {
                output.append(scalar)
                index += 1
            }
        }
        return String(output)
    }

    /// `&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z]{2,4});` at `index`, ignoring case:
    /// what it decodes to (itself when it names nothing) and where it ends.
    private static func reference(
        in body: PlaylistText,
        at index: Int,
    ) -> (decoded: [Unicode.Scalar], end: Int)? {
        let isNumeric = body.scalar(at: index + 1) == "#"
        let isHex = isNumeric && (body.scalar(at: index + 2) == "x" || body.scalar(at: index + 2) == "X")
        let nameStart = isHex ? index + 3 : isNumeric ? index + 2 : index + 1
        var nameEnd = nameStart
        while let scalar = body.scalar(at: nameEnd), referenceScalar(scalar, isHex: isHex, isNumeric: isNumeric) {
            nameEnd += 1
        }
        let length = nameEnd - nameStart
        let allowed = isHex ? 1 ... 6 : nameStart == index + 2 ? 1 ... 7 : 2 ... 4
        guard allowed.contains(length), body.scalar(at: nameEnd) == ";" else { return nil }
        let name = body.string(nameStart ..< nameEnd)
        let whole = Array(body.scalars[index ... nameEnd])
        let decoded: String? = if nameStart == index + 1 {
            namedEntities[name.lowercased()]
        } else {
            UInt32(name, radix: isHex ? 16 : 10)
                .flatMap(Unicode.Scalar.init)
                .flatMap { $0.value == 0 ? nil : String($0) }
        }
        return (decoded.map { Array($0.unicodeScalars) } ?? whole, nameEnd + 1)
    }

    private static func referenceScalar(_ scalar: Unicode.Scalar, isHex: Bool, isNumeric: Bool) -> Bool {
        if isHex {
            return scalar.properties.isASCIIHexDigit
        }
        if isNumeric {
            return ("0" ... "9").contains(scalar)
        }
        return ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    /// The text without `<!-- … -->`, so a commented-out entry is not played.
    /// Linear; an unclosed comment ends the text.
    static func strippingXMLComments(_ text: String) -> PlaylistText {
        let body = PlaylistText(text)
        var output: [Unicode.Scalar] = []
        output.reserveCapacity(body.count)
        var cursor = 0
        while cursor < body.count {
            let open = body.firstIndex(of: "<!--", from: cursor) ?? body.count
            output.append(contentsOf: body.scalars[cursor ..< open])
            guard open < body.count, let close = body.firstIndex(of: "-->", from: open + 4) else { break }
            cursor = close + 3
        }
        return PlaylistText(scalars: output)
    }
}
