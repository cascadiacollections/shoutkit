import Foundation

/// The bytes libFuzzer hands a target, with helpers to read them as the
/// shapes the targets need. Every helper is total: when the input runs out it
/// returns zeros and empty values, so no input is ever rejected.
struct FuzzInput: Sendable {
    private let bytes: [UInt8]
    private var cursor = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Everything not yet read.
    var rest: ArraySlice<UInt8> {
        bytes[cursor...]
    }

    var restData: Data {
        Data(rest)
    }

    /// The rest as text. Invalid UTF-8 becomes U+FFFD, as it does where the
    /// app decodes a response body with `String(decoding:as:)`.
    var restText: String {
        String(decoding: rest, as: UTF8.self)
    }

    /// The rest as lines of text, for a target that needs several strings.
    /// A seed file for such a target is plain text with one value a line.
    var restLines: [String] {
        restText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    mutating func byte() -> UInt8 {
        guard cursor < bytes.count else { return 0 }
        defer { cursor += 1 }
        return bytes[cursor]
    }

    mutating func bool() -> Bool {
        byte() & 1 == 1
    }

    /// A value in `range`, from one byte. `range` must span at most 256 values.
    mutating func int(in range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(byte()) % (range.upperBound - range.lowerBound + 1)
    }

    /// Eight bytes as an `Int`, so the extremes are reachable.
    mutating func wideInt() -> Int {
        var value: UInt64 = 0
        for _ in 0 ..< 8 {
            value = value << 8 | UInt64(byte())
        }
        return Int(truncatingIfNeeded: value)
    }

    mutating func float() -> Float {
        var pattern: UInt32 = 0
        for _ in 0 ..< 4 {
            pattern = pattern << 8 | UInt32(byte())
        }
        return Float(bitPattern: pattern)
    }

    mutating func take(_ count: Int) -> [UInt8] {
        let end = min(bytes.count, cursor + max(0, count))
        defer { cursor = end }
        return Array(bytes[cursor ..< end])
    }

    var isEmpty: Bool {
        cursor >= bytes.count
    }

    /// Sizes to cut the rest into, fixed by the input itself (FNV-1a over its
    /// bytes), so a target that feeds data in pieces splits one input the same
    /// way on every run.
    func chunkSizes(upTo maximum: Int) -> ChunkSizes {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in bytes {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return ChunkSizes(state: hash, maximum: max(1, maximum))
    }
}

struct ChunkSizes: Sendable {
    fileprivate var state: UInt64
    fileprivate let maximum: Int

    mutating func next() -> Int {
        // SplitMix64.
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return 1 + Int((mixed ^ (mixed >> 31)) % UInt64(maximum))
    }
}

extension Data {
    /// This data cut into the pieces `sizes` gives.
    func chunked(by sizes: ChunkSizes) -> [Data] {
        var sizes = sizes
        var chunks: [Data] = []
        var start = startIndex
        while start < endIndex {
            let end = Swift.min(endIndex, start + sizes.next())
            chunks.append(Data(self[start ..< end]))
            start = end
        }
        return chunks
    }
}
