import Foundation
@testable import RadioDirectory

/// `text` as an XML attribute value: the markup characters and line breaks
/// as references, and the characters XML 1.0 has no place for left out.
///
/// The documents are well formed on purpose. Foundation's `XMLParser` on
/// Linux traps on some malformed ones (see README.md), which would hide
/// what this target is for: what the directory's attribute values do to
/// the stations the app shows.
private func xmlAttribute(_ text: String) -> String {
    var output = ""
    for scalar in text.unicodeScalars {
        switch scalar {
        case "&": output += "&amp;"
        case "<": output += "&lt;"
        case ">": output += "&gt;"
        case "\"": output += "&quot;"
        case "'": output += "&apos;"
        case "\t", "\n", "\r": output += "&#\(scalar.value);"
        default:
            let value = scalar.value
            if value >= 0x20, value != 0xFFFE, value != 0xFFFF {
                output.unicodeScalars.append(scalar)
            }
        }
    }
    return output
}

/// A SHOUTcast `stationlist` and `genrelist` response, built from the input:
/// one byte per element picks its name's spelling and which attributes it
/// has, and the attribute values are the input's lines, in turn.
let shoutcastTarget = FuzzTarget(
    name: "shoutcast-xml",
    summary: "ShoutcastXMLParser gives stations and genres the app can show, whatever the attribute values",
) { input in
    var input = input
    let count = input.int(in: 0 ... 12)
    let shapes = input.take(count)
    let values = input.restLines
    var next = 0
    func value() -> String {
        defer { next += 1 }
        return values.isEmpty ? "" : xmlAttribute(values[next % values.count])
    }
    let spellings = ["station", "Station", "STATION", "stations"]

    var stations = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<stationlist>"
    stations += "<tunein base=\"/sbin/tunein-station.pls\"/>"
    var genres = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<genrelist>"
    for shape in shapes {
        var attributes = ""
        let names = ["name", "id", "genre", "lc", "br", "listeners", "ct", "mt"]
        for (bit, name) in names.enumerated() where shape >> bit & 1 == 1 {
            attributes += " \(name)=\"\(value())\""
        }
        stations += "<\(spellings[Int(shape) % spellings.count])\(attributes)/>"
        let genreName = shape & 1 == 1 ? " name=\"\(value())\"" : ""
        let genreCount = shape & 2 == 2 ? " count=\"\(value())\"" : ""
        genres += "<\(shape & 4 == 4 ? "Genre" : "genre")\(genreName)\(genreCount)/>"
    }
    stations += "</stationlist>"
    genres += "</genrelist>"

    if let parsed = try? ShoutcastXMLParser.parseStations(from: Data(stations.utf8)) {
        require(Set(parsed.map(\.id)).count == parsed.count, "the same station twice in \(quoted(stations))")
        for station in parsed {
            let id = station.id.rawValue
            require(
                id.isEmpty == false && id == id.trimmingCharacters(in: .whitespacesAndNewlines),
                "station id \(quoted(id)) from \(quoted(stations))",
            )
            require(
                station.name.isEmpty == false
                    && station.name == station.name.trimmingCharacters(in: .whitespacesAndNewlines),
                "station named \(quoted(station.name)) from \(quoted(stations))",
            )
            require(station.listenerCount >= 0, "\(station.listenerCount) listeners from \(quoted(stations))")
            if let bitrate = station.bitrate {
                require(bitrate > 0, "bitrate \(bitrate) from \(quoted(stations))")
            }
        }
    }

    if let parsed = try? ShoutcastXMLParser.parseGenres(from: Data(genres.utf8)) {
        require(Set(parsed.map(\.name)).count == parsed.count, "the same genre twice in \(quoted(genres))")
        for genre in parsed {
            require(
                genre.name.isEmpty == false
                    && genre.name == genre.name.trimmingCharacters(in: .whitespacesAndNewlines),
                "genre named \(quoted(genre.name)) from \(quoted(genres))",
            )
            if let count = genre.stationCount {
                require(count >= 0, "\(count) stations in a genre from \(quoted(genres))")
            }
        }
    }
}
