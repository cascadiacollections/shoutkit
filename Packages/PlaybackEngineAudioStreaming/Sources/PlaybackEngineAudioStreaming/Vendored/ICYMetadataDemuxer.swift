//
//  Adapted from AudioStreaming 1.4.5 (MIT), unchanged at c5ce6c5,
//  `MetadataStreamProcessor.swift` and
//  `MetadataParser.swift`, which are `internal` there and so can't be referenced
//  (DECISIONS.md, 2026-11-14). Changes: a value type with no delegate or
//  `AnyParser`, parsed metadata returned instead of called back, and a changed
//  metadata step resets the position.
//
//  Original: Created by Dimitrios Chatzieleftheriou on 28-29/05/2020.
//  Copyright © 2020 Decimal. All rights reserved.
//  Copyright (c) 2020 Dimitris C. Copyright (c) 2012-2014 Thong Nguyen.
//

import Foundation

/// Splits a Shoutcast/Icecast stream into audio and in-band metadata.
///
/// With `icy-metaint: N`, every N audio bytes are followed by one length byte
/// (×16) and that many bytes of metadata (`StreamTitle='…';`):
/// ```
/// [ audio data ][byte][metadata][ audio data ]
/// ```
/// Reference: the SmackFu Shoutcast write-up, archived at
/// https://web.archive.org/web/20190521203350/https://www.smackfu.com/stuff/programming/shoutcast.html
struct ICYMetadataDemuxer {
    /// Audio bytes between metadata blocks; 0 means the stream carries none.
    private(set) var metadataStep = 0

    private var metadata = Data()
    private var metadataLength = 0
    private var audioBytesRead = 0

    var carriesMetadata: Bool {
        metadataStep > 0
    }

    /// The interval an `icy-metaint` value names, or 0 (no metadata) for
    /// anything but 1 to 15 ASCII digits around optional spaces or tabs.
    /// `Int(_:)` also takes a sign, so `+16` read as 16; a server sending
    /// that is not one whose bytes should be cut every 16. The rule is
    /// shoutkit-browser-extension#290's `parseCount`.
    static func metadataStep(fromHeaderValue value: String?) -> Int {
        guard let value else { return 0 }
        let digits = value.utf8.drop { $0 == 0x20 || $0 == 0x09 }
            .reversed().drop { $0 == 0x20 || $0 == 0x09 }.reversed()
        guard (1 ... 15).contains(digits.count), digits.allSatisfy({ (0x30 ... 0x39).contains($0) }) else {
            return 0
        }
        return digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
    }

    /// A new step starts a new stream: the old position counts against the
    /// old interval. Without the reset, a step below the audio bytes already
    /// read made `process` append a negative count and trap.
    mutating func setMetadataStep(_ step: Int) {
        let step = max(0, step)
        if step != metadataStep {
            reset()
        }
        metadataStep = step
    }

    mutating func reset() {
        metadata = Data()
        metadataLength = 0
        audioBytesRead = 0
    }

    /// Returns the audio in `data`, and every metadata block completed by it.
    /// Blocks and the audio around them may be split across calls.
    mutating func process(_ data: Data) -> (audio: Data, metadata: [[String: String]]) {
        guard carriesMetadata, data.isEmpty == false else { return (data, []) }
        var audio = Data()
        audio.reserveCapacity(data.count)
        var parsed: [[String: String]] = []

        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var bytesRead = 0
            while bytesRead < buffer.count {
                let remaining = buffer.count - bytesRead
                let pointer = base + bytesRead
                if metadataLength > 0 {
                    // Inside a metadata block: collect it, parse when complete.
                    let count = min(metadataLength - metadata.count, remaining)
                    metadata.append(pointer, count: count)
                    if metadata.count == metadataLength {
                        if let fields = Self.parse(metadata) {
                            parsed.append(fields)
                        }
                        metadata.removeAll(keepingCapacity: true)
                        metadataLength = 0
                        audioBytesRead = 0
                    }
                    bytesRead += count
                } else if audioBytesRead == metadataStep {
                    // The length byte; zero means no metadata this interval.
                    let length = Int(pointer.pointee) * 16
                    if length > 0 {
                        metadataLength = length
                    } else {
                        audioBytesRead = 0
                    }
                    bytesRead += 1
                } else {
                    let count = min(metadataStep - audioBytesRead, remaining)
                    audio.append(pointer, count: count)
                    audioBytesRead += count
                    bytesRead += count
                }
            }
        }
        return (audio, parsed)
    }

    /// `StreamTitle='Artist - Title';StreamUrl='…';` → `["StreamTitle": "Artist - Title", …]`.
    /// `nil` for undecodable or empty blocks, as the original's `.failure` cases.
    ///
    /// Not the original's split on every `;` with every `'` deleted: that turned
    /// `StreamTitle='Journey - Don't Stop Believin'';` into "Dont Stop Believin"
    /// and cut `'Earth; Wind & Fire - September'` at "Earth". A quoted value ends
    /// at the first `'` followed by `;` and then the end of the block or the next
    /// `key=`, the same boundary `ICYMetadataParser.fields(from:)` uses.
    static func parse(_ block: Data) -> [String: String]? {
        let string = ICYText.decode(block).trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        var fields: [String: String] = [:]
        var rest = Substring(string)
        while let equals = rest.firstIndex(of: "=") {
            // Text before the `=` that isn't a key (a stray segment with no
            // `=` of its own) ends at its last `;`.
            var key = rest[..<equals]
            if let separator = key.lastIndex(of: ";") {
                key = key[key.index(after: separator)...]
            }
            let afterEquals = rest[rest.index(after: equals)...]
            let trimmedAfterEquals = afterEquals.drop { $0.isWhitespace }
            rest = trimmedAfterEquals.first == "'" ? trimmedAfterEquals : afterEquals

            let value: Substring
            if rest.first == "'" {
                let quoted = rest.dropFirst()
                if let close = closingQuote(in: quoted) {
                    value = quoted[..<close]
                    rest = quoted[quoted.index(after: close)...]
                } else {
                    value = quoted
                    rest = quoted[quoted.endIndex...]
                }
            } else {
                let end = rest.firstIndex(of: ";") ?? rest.endIndex
                value = rest[..<end]
                rest = rest[end...]
            }

            let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedKey.isEmpty == false {
                fields[trimmedKey] = String(value)
            }
            rest = rest.drop { $0 == ";" || $0.isWhitespace }
        }
        return fields.isEmpty ? nil : fields
    }

    /// The `'` that closes a quoted value: the first one at the end of the
    /// block, or followed by optional whitespace and `;` and then the end of
    /// the block or a `key=`. Any other `'` is part of the value.
    private static func closingQuote(in text: Substring) -> Substring.Index? {
        var searchFrom = text.startIndex
        while let quote = text[searchFrom...].firstIndex(of: "'") {
            let after = text[text.index(after: quote)...].drop { $0.isWhitespace }
            if after.isEmpty {
                return quote
            }
            if after.first == ";" {
                let next = after.dropFirst().drop { $0 == ";" || $0.isWhitespace }
                if next.isEmpty || startsWithKey(next) {
                    return quote
                }
            }
            searchFrom = text.index(after: quote)
        }
        return nil
    }

    private static func startsWithKey(_ text: Substring) -> Bool {
        guard let equals = text.firstIndex(of: "=") else { return false }
        var keyEnd = equals
        while keyEnd > text.startIndex, text[text.index(before: keyEnd)].isWhitespace {
            keyEnd = text.index(before: keyEnd)
        }
        let key = text[..<keyEnd]
        return key.isEmpty == false && key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }
}
