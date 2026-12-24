import Foundation

/// Wire-format DTOs for the Radio-Browser JSON API. Decoding shapes only — the
/// mapping onto the domain `Station` lives in
/// RadioBrowserDirectoryClient+Mapping.swift.
///
/// Decoding is lenient field by field: a value of the wrong type (`"bitrate":
/// "128"`) or `null` reads as absent rather than failing the record, and
/// ``RadioBrowserList`` drops a record that still cannot be read rather than
/// failing the page. The directory is community-edited, and one bad entry used
/// to empty a whole search.
struct RadioBrowserStation: Decodable {
    let stationuuid: String
    let name: String?
    let url: String?
    let urlResolved: String?
    let favicon: String?
    let tags: String?
    let country: String?
    let state: String?
    let codec: String?
    let language: String?
    let bitrate: Int?
    let clickcount: Int?
    let clicktrend: Int?
    let votes: Int?

    enum CodingKeys: String, CodingKey {
        case stationuuid
        case name
        case url
        case urlResolved = "url_resolved"
        case favicon
        case tags
        case country
        case state
        case codec
        case language
        case bitrate
        case clickcount
        case clicktrend
        case votes
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // The one field a station cannot do without: it is the station's ID.
        stationuuid = try container.decode(String.self, forKey: .stationuuid)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = container.lenient(String.self, forKey: .name)
        url = container.lenient(String.self, forKey: .url)
        urlResolved = container.lenient(String.self, forKey: .urlResolved)
        favicon = container.lenient(String.self, forKey: .favicon)
        tags = container.lenient(String.self, forKey: .tags)
        country = container.lenient(String.self, forKey: .country)
        state = container.lenient(String.self, forKey: .state)
        codec = container.lenient(String.self, forKey: .codec)
        language = container.lenient(String.self, forKey: .language)
        bitrate = container.lenient(Int.self, forKey: .bitrate)
        clickcount = container.lenient(Int.self, forKey: .clickcount)
        clicktrend = container.lenient(Int.self, forKey: .clicktrend)
        votes = container.lenient(Int.self, forKey: .votes)
    }
}

struct RadioBrowserTag: Decodable {
    let name: String?
    let stationcount: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case stationcount
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = container.lenient(String.self, forKey: .name)
        stationcount = container.lenient(Int.self, forKey: .stationcount)
    }
}

/// A JSON array whose elements are decoded one at a time, keeping the ones
/// that decode. The response itself must still be an array.
struct RadioBrowserList<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while container.isAtEnd == false {
            let index = container.currentIndex
            if let element = try? container.decode(Element.self) {
                elements.append(element)
                continue
            }
            // A failed decode does not move `currentIndex`, so step over the
            // element: `null` through `decodeNil`, anything else as a value
            // that reads nothing. Stop if neither moved, rather than spin.
            if (try? container.decodeNil()) != true {
                _ = try? container.decode(SkippedElement.self)
            }
            guard container.currentIndex > index else { break }
        }
        self.elements = elements
    }

    private struct SkippedElement: Decodable {
        init(from _: any Decoder) {}
    }
}

private extension KeyedDecodingContainer {
    /// The value at `key`, or `nil` when it is missing, `null`, or of another type.
    func lenient<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

extension RadioBrowserDirectoryClient {
    /// Ceiling on one response body. The largest answer, a full page of
    /// stations, is a few hundred kilobytes; a mirror that streams without end
    /// fails over at this size instead of filling memory.
    static let maximumBodyBytes = 4 * 1024 * 1024

    /// Throws unless `data` opens like JSON (after whitespace and a UTF-8 byte
    /// order mark). A mirror's error page or a captive portal answers 200 with
    /// HTML, and an empty body is no answer at all ("no results" is `[]`):
    /// both fail over to the next mirror instead of failing the request as
    /// unparseable.
    static func validateBody(_ data: Data) throws {
        let first = data.first { byte in
            byte != 0xEF && byte != 0xBB && byte != 0xBF
                && byte != UInt8(ascii: " ") && byte != UInt8(ascii: "\t")
                && byte != UInt8(ascii: "\n") && byte != UInt8(ascii: "\r")
        }
        guard first == UInt8(ascii: "[") || first == UInt8(ascii: "{") else {
            throw HTTPTransportError.invalidResponse
        }
    }
}
