@testable import RadioDirectory
import Testing

@Test
func `preferred stations lead top stations`() async throws {
    let directory = PreferredRadioDirectory(base: PreviewRadioDirectory(), preferredStations: PreferredStations.all)

    let stations = try await directory.topStations(limit: 4)

    #expect(stations.first?.name == "KEXP 90.3 FM")
    #expect(stations.map(\.id).contains("preferred-kexp-64-aac"))
}

@Test
func `preferred KEXP resolves direct stream URL`() async throws {
    let directory = PreferredRadioDirectory(base: PreviewRadioDirectory(), preferredStations: PreferredStations.all)

    let endpoint = try await directory.streamEndpoint(for: PreferredStations.kexpHighBandwidth)

    #expect(endpoint.url.absoluteString == "https://kexp.streamguys1.com/kexp160.aac")
    #expect(endpoint.format == .aac)
}

@Test
func `preferred search finds KEXP`() async throws {
    let directory = PreferredRadioDirectory(base: PreviewRadioDirectory(), preferredStations: PreferredStations.all)

    let stations = try await directory.searchStations(matching: "kexp", limit: 10)

    #expect(stations.map(\.id) == ["preferred-kexp-160-aac", "preferred-kexp-64-aac"])
}

@Test
func `preferred genre query forwards to base and layers matches`() async throws {
    let directory = PreferredRadioDirectory(base: PreviewRadioDirectory(), preferredStations: PreferredStations.all)

    // Preview's genre fallback is a search, which matches its sample stations'
    // genre field; no preferred station is in this genre.
    let electronic = try await directory.stations(inGenre: "Electronic", limit: 10)
    #expect(electronic.map(\.id) == ["ambient-current", "deep-orbit"])

    // Preferred stations whose genre matches lead the results.
    let indie = try await directory.stations(inGenre: "Indie", limit: 10)
    #expect(indie.first?.id == "preferred-kexp-160-aac")
}

@Test
func `station lookup by ID finds preferred then falls back to base`() async throws {
    let directory = PreferredRadioDirectory(base: PreviewRadioDirectory(), preferredStations: PreferredStations.all)

    let preferred = try await directory.station(id: "preferred-kexp-160-aac")
    let base = try await directory.station(id: "ambient-current")
    let missing = try await directory.station(id: "missing")

    #expect(preferred?.name == "KEXP 90.3 FM")
    #expect(base?.name == "Ambient Current")
    #expect(missing == nil)
}

@Test
func `bundled directory contains only curated live stations`() async throws {
    let directory = BundledRadioDirectory(stations: PreferredStations.all)

    let stations = try await directory.topStations(limit: 10)

    #expect(stations.map(\.id) == ["preferred-kexp-160-aac", "preferred-kexp-64-aac"])
}

@Test
func `bundled directory resolves KEXP without shoutcast key`() async throws {
    let directory = BundledRadioDirectory(stations: PreferredStations.all)

    let endpoint = try await directory.streamEndpoint(for: PreferredStations.kexpLowBandwidth)

    #expect(endpoint.url.absoluteString == "https://kexp.streamguys1.com/kexp64.aac")
    #expect(endpoint.format == .aac)
}

@Test
func `non-positive limits return empty without trapping`() async throws {
    let preferred = PreferredRadioDirectory(
        base: PreviewRadioDirectory(),
        preferredStations: PreferredStations.all,
    )
    let bundled = BundledRadioDirectory(stations: PreferredStations.all)
    let preview = PreviewRadioDirectory()

    for limit in [0, -1] {
        #expect(try await preferred.topStations(limit: limit).isEmpty)
        #expect(try await preferred.searchStations(matching: "kexp", limit: limit).isEmpty)
        #expect(try await preferred.stations(inGenre: "Indie", limit: limit).isEmpty)
        #expect(try await bundled.topStations(limit: limit).isEmpty)
        #expect(try await bundled.searchStations(matching: "kexp", limit: limit).isEmpty)
        #expect(try await preview.topStations(limit: limit).isEmpty)
        #expect(try await preview.searchStations(matching: "jazz", limit: limit).isEmpty)
        #expect(try await preview.searchStations(matching: "jazz", limit: limit, filters: .none).isEmpty)
        #expect(try await preview.stations(inGenre: "Jazz", limit: limit, filters: .none).isEmpty)
    }
}
