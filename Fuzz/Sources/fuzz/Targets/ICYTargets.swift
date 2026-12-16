import Foundation
@testable import Playback
@testable import PlaybackEngineAudioStreaming

/// Stream metadata text, as an ICY block or an HLS ID3 frame carries it.
let icyTrackTarget = FuzzTarget(
    name: "icy-track",
    summary: "ICYMetadataParser and SongTitleFilter on any metadata text",
) { input in
    let text = input.restText
    let info = ICYMetadataParser.parseTrack(from: text)
    for (label, value) in [("title", info.title), ("artist", info.artist)] {
        guard let value else { continue }
        require(value.isEmpty == false, "empty \(label) from \(quoted(text))")
        require(
            value == value.trimmingCharacters(in: .whitespacesAndNewlines),
            "untrimmed \(label) \(quoted(value)) from \(quoted(text))",
        )
        // Wire format is never shown as a title or an artist.
        require(
            value.contains("=\"") == false && value.contains("='") == false,
            "\(label) \(quoted(value)) shown from \(quoted(text))",
        )
    }
    if let fields = ICYMetadataParser.fields(from: text) {
        require(fields.isEmpty == false, "no fields, but not nil, from \(quoted(text))")
        for key in fields.keys {
            require(key.isEmpty == false && key == key.lowercased(), "key \(quoted(key)) from \(quoted(text))")
        }
    }
    _ = SongTitleFilter.isLikelySongTitle(info, stationName: String(text.prefix(24)))
}

/// An artist and a title, wrapped the way a SHOUTcast server sends them, must
/// come back out of the demuxer and the parser unchanged.
let icyRoundTripTarget = FuzzTarget(
    name: "icy-roundtrip",
    summary: "an artist and title survive StreamTitle='…'; through demuxer and parser",
) { input in
    let lines = input.restLines
    guard lines.count >= 2 else { return }
    let artist = lines[0], title = lines[1]
    // No dialect defines escaping, so text with a quote, a separator or an
    // equals sign is ambiguous on the wire and promises nothing.
    let ambiguous = CharacterSet(charactersIn: "'\";=,\0").union(.newlines)
    for part in [artist, title] {
        guard part.isEmpty == false,
              part == part.trimmingCharacters(in: .whitespacesAndNewlines),
              part.rangeOfCharacter(from: ambiguous) == nil,
              // A combining mark at the start, or a prepending one at the
              // end, would join the quote beside it into one character, and
              // the block would no longer open or close with a quote.
              ("'" + part).first == "'", (part + "'").last == "'"
        else { return }
    }
    // Only when the first " - " is the one put between them.
    let combined = "\(artist) - \(title)"
    guard let separator = combined.range(of: " - "),
          combined[..<separator.lowerBound] == artist,
          combined[separator.upperBound...] == title
    else { return }

    var block = Data("StreamTitle='\(combined)';StreamUrl='https://example.com/a';".utf8)
    block.append(Data(count: (16 - block.count % 16) % 16))
    let streamTitle = ICYMetadataDemuxer.parse(block)?["StreamTitle"]
    require(streamTitle == combined, "demuxer gave \(quoted(streamTitle)) for \(quoted(combined))")

    let info = ICYMetadataParser.parseTrack(from: combined)
    require(
        info.artist == artist && info.title == title,
        "\(quoted(combined)) parsed as artist \(quoted(info.artist)), title \(quoted(info.title))",
    )
}

/// One metadata block's bytes, as cut out of a stream.
let icyBlockTarget = FuzzTarget(
    name: "icy-block",
    summary: "ICYMetadataDemuxer.parse on any block bytes, in any encoding",
) { input in
    let block = input.restData
    guard let fields = ICYMetadataDemuxer.parse(block) else { return }
    require(fields.isEmpty == false, "empty fields instead of nil")
    for key in fields.keys {
        require(
            key.isEmpty == false && key == key.trimmingCharacters(in: .whitespacesAndNewlines),
            "key \(quoted(key))",
        )
    }
    if let streamTitle = fields["StreamTitle"] {
        _ = ICYMetadataParser.parseTrack(from: streamTitle)
    }
}

/// What the demuxer must do, written the slow and obvious way: `step` bytes of
/// audio, a length byte, that many 16-byte units of metadata, and round again.
private func referenceDemux(_ stream: [UInt8], step: Int) -> (audio: [UInt8], blocks: [[UInt8]]) {
    var audio: [UInt8] = [], blocks: [[UInt8]] = []
    var index = 0
    while index < stream.count {
        let audioEnd = min(index + step, stream.count)
        audio += stream[index ..< audioEnd]
        index = audioEnd
        guard index < stream.count else { break }
        let length = Int(stream[index]) * 16
        index += 1
        if length > 0 {
            if index + length <= stream.count {
                blocks.append(Array(stream[index ..< index + length]))
            }
            index += length
        }
    }
    return (audio, blocks)
}

/// A stream body with metadata interleaved, delivered in pieces of any size.
let icyStreamTarget = FuzzTarget(
    name: "icy-stream",
    summary: "ICYMetadataDemuxer against a reference model, whole and in pieces",
) { input in
    var input = input
    let step = input.int(in: 0 ... 64)
    let stream = input.restData

    var whole = ICYMetadataDemuxer()
    whole.setMetadataStep(step)
    let expected = whole.process(stream)

    var pieces = ICYMetadataDemuxer()
    pieces.setMetadataStep(step)
    var audio = Data()
    var metadata: [[String: String]] = []
    for chunk in stream.chunked(by: input.chunkSizes(upTo: 48)) {
        let result = pieces.process(chunk)
        audio += result.audio
        metadata += result.metadata
    }
    require(audio == expected.audio, "audio depends on how the stream was cut (step \(step))")
    require(metadata == expected.metadata, "metadata depends on how the stream was cut (step \(step))")

    guard step > 0 else {
        require(expected.audio == stream && expected.metadata.isEmpty, "step 0 must pass the stream through")
        return
    }
    let model = referenceDemux(Array(stream), step: step)
    require(Array(expected.audio) == model.audio, "audio differs from the reference (step \(step))")
    require(
        expected.metadata == model.blocks.compactMap { ICYMetadataDemuxer.parse(Data($0)) },
        "metadata differs from the reference (step \(step))",
    )
}

/// The start of a response body from a server that answers `ICY 200 OK` in
/// the body, which URLSession then hands over as if it were audio.
let icyHeadersTarget = FuzzTarget(
    name: "icy-headers",
    summary: "ICYInBodyHeaders loses no bytes, then feeds the demuxer",
) { input in
    let body = input.restData
    // `icy-metaint` is 1 to 15 ASCII digits, or no metadata at all: a sign,
    // `0x`, a decimal point or an exponent was read as a count elsewhere.
    let value = String(decoding: body.prefix(24), as: UTF8.self)
    let step = ICYMetadataDemuxer.metadataStep(fromHeaderValue: value)
    let digits = value.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    if step > 0 {
        require(digits.utf8.allSatisfy { (0x30 ... 0x39).contains($0) }, "\(step) from \(quoted(value))")
        require(Int(digits) == step, "\(step) from \(quoted(value))")
    }

    var reader = ICYInBodyHeaders()
    var fields: ICYInBodyHeaders.Fields?
    var passed = Data()
    for chunk in body.chunked(by: input.chunkSizes(upTo: 64)) {
        let result = reader.process(chunk)
        if let found = result.fields {
            require(fields == nil, "two header blocks reported")
            fields = found
        }
        passed += result.remainder
    }
    passed += reader.takeBuffered()

    guard let fields else {
        require(passed == body, "no header found, but \(body.count) bytes in and \(passed.count) out")
        return
    }
    require(passed.count <= body.count && body.suffix(passed.count) == passed, "what follows the header changed")

    // SingleRequestStreamSource hands the step and the rest to the demuxer.
    // The step is the number the server sent, or 0 if it was not plain digits.
    var demuxer = ICYMetadataDemuxer()
    demuxer.setMetadataStep(fields.metadataStep)
    require(demuxer.metadataStep >= 0, "metadata step \(demuxer.metadataStep)")
    let audio = demuxer.process(passed).audio
    require(audio.count <= passed.count, "more audio out than bytes in")
}
