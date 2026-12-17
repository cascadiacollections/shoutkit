import Foundation
@testable import RadioDirectory
import Testing

// What a misbehaving mirror or a bad community record does to a request: one
// record must not fail a page, and a page that is not JSON, or is too large,
// must fail over to the next mirror.

/// Answers each request with the next queued body, as HTTP 200, and records
/// which mirror it went to.
private actor MirrorTransport: HTTPTransporting {
    private var bodies: [Data]
    private(set) var hosts: [String] = []

    init(_ bodies: [Data]) {
        self.bodies = bodies
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = request.url ?? URL(fileURLWithPath: "/")
        hosts.append(url.host ?? "")
        guard bodies.isEmpty == false else {
            throw HTTPTransportError.transport("No queued response")
        }
        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
            throw HTTPTransportError.invalidResponse
        }
        return (bodies.removeFirst(), response)
    }
}

private let mirrors = [
    URL(string: "https://one.example")!,
    URL(string: "https://two.example")!,
]

private func client(_ transport: MirrorTransport) -> RadioBrowserDirectoryClient {
    RadioBrowserDirectoryClient(
        hosts: mirrors,
        transport: transport,
        retryPolicy: RetryPolicy(maximumRetries: 2, timeout: 1, baseDelay: 0),
    )
}

private let keeperJSON = """
{"stationuuid": "c", "name": "Keeper", "url": "https://stream.example.com/c"}
"""

struct RadioBrowserRobustnessTests {
    @Test(arguments: [
        // A field of the wrong type keeps the record, without that field.
        #"{"stationuuid": "w", "name": "Wrong Types", "url": "https://s.example/w", "bitrate": "128", "votes": {}}"#,
        // A record with no usable ID is dropped, not the page.
        #"{"stationuuid": null, "name": "No ID", "url": "https://s.example/n"}"#,
        #"{"stationuuid": 7, "name": "Numeric ID", "url": "https://s.example/n"}"#,
        "null",
        "42",
        #""text""#,
        "[]",
    ])
    func `one bad record does not fail the page`(record: String) async throws {
        let transport = MirrorTransport([Data("[\(record), \(keeperJSON)]".utf8)])

        let stations = try await client(transport).searchStations(matching: "x", limit: 10)

        #expect(stations.last?.name == "Keeper")
        #expect(stations.count <= 2)
        if record.contains("Wrong Types") {
            #expect(stations.first?.name == "Wrong Types")
            #expect(stations.first?.bitrate == nil)
        }
        #expect(await transport.hosts.count == 1)
    }

    @Test func `a null or mistyped tag is dropped, not the genre list`() async throws {
        let body = #"[{"name": null, "stationcount": 3}, {"name": "jazz", "stationcount": "many"}, 5]"#
        let transport = MirrorTransport([Data(body.utf8)])

        let genres = try await client(transport).genres()

        #expect(genres.map(\.name) == ["Jazz"])
        #expect(genres.first?.stationCount == nil)
    }

    @Test func `tags that read the same once capitalized are one genre`() async throws {
        // Found by the fuzz target `radio-browser`: two genres with one name
        // are two rows with one identity in the genre strip.
        let body = #"[{"name": "rock", "stationcount": 9}, {"name": "Rock ", "stationcount": 4}, {"name": "jazz"}]"#
        let transport = MirrorTransport([Data(body.utf8)])

        let genres = try await client(transport).genres()

        #expect(genres.map(\.name) == ["Rock", "Jazz"])
        #expect(genres.first?.stationCount == 9)
    }

    @Test(arguments: [
        "<!DOCTYPE html><html><body>502 Bad Gateway</body></html>",
        "",
        "   \n",
        "Service Unavailable",
    ])
    func `a page that is not JSON fails over to the next mirror`(body: String) async throws {
        let transport = MirrorTransport([Data(body.utf8), Data("[\(keeperJSON)]".utf8)])

        let stations = try await client(transport).searchStations(matching: "x", limit: 10)

        #expect(stations.map(\.name) == ["Keeper"])
        #expect(await transport.hosts == ["one.example", "two.example"])
    }

    @Test func `JSON after a byte order mark and whitespace is accepted`() async throws {
        let body = Data([0xEF, 0xBB, 0xBF]) + Data(" \n[\(keeperJSON)]".utf8)
        let transport = MirrorTransport([body])

        let stations = try await client(transport).searchStations(matching: "x", limit: 10)

        #expect(stations.map(\.name) == ["Keeper"])
    }

    @Test func `a page over the size cap fails over to the next mirror`() async throws {
        let padding = String(repeating: " ", count: RadioBrowserDirectoryClient.maximumBodyBytes)
        let oversized = Data("[\(keeperJSON)\(padding)]".utf8)
        let transport = MirrorTransport([oversized, Data("[\(keeperJSON)]".utf8)])

        let stations = try await client(transport).searchStations(matching: "x", limit: 10)

        #expect(stations.map(\.name) == ["Keeper"])
        #expect(await transport.hosts == ["one.example", "two.example"])
    }

    @Test func `every mirror answering HTML is an invalid response`() async {
        let html = Data("<html></html>".utf8)
        let transport = MirrorTransport([html, html])

        await #expect(throws: RadioDirectoryError.invalidResponse) {
            _ = try await client(transport).searchStations(matching: "x", limit: 10)
        }
    }

    @Test func `padded stream URLs and IDs are trimmed`() throws {
        let json = #"""
        [{"stationuuid": " p ", "name": "Padded", "url": " https://s.example/u ", \#
        "url_resolved": "\thttps://s.example/r\n"}]
        """#
        let records = try JSONDecoder().decode(RadioBrowserList<RadioBrowserStation>.self, from: Data(json.utf8))
        let station = try #require(records.elements.compactMap(RadioBrowserDirectoryClient.station(from:)).first)

        #expect(station.id == "p")
        #expect(station.preferredStreamURL?.absoluteString == "https://s.example/r")
    }
}
