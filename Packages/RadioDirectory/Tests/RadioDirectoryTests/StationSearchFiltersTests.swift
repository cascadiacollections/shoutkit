@testable import RadioDirectory
import Testing

struct StationSearchFiltersTests {
    @Test
    func `bitrate filter does not exclude unknown bitrates`() {
        let filters = StationSearchFilters(bitrateMin: 128)
        let unknownBitrate = Station(id: "a", name: "Unknown", genre: "Jazz", listenerCount: 0)
        let lowBitrate = Station(id: "b", name: "Low", genre: "Jazz", listenerCount: 0, bitrate: 64)

        #expect(filters.matches(unknownBitrate))
        #expect(filters.matches(lowBitrate) == false)
    }

    @Test
    func `country filter does not exclude missing country`() {
        let filters = StationSearchFilters(countryCode: "us")
        let missingCountry = Station(id: "a", name: "Unknown", genre: "Jazz", listenerCount: 0)
        let mismatchedCountry = Station(id: "b", name: "Mismatch", genre: "Jazz", country: "France", listenerCount: 0)

        #expect(filters.matches(missingCountry))
        #expect(filters.matches(mismatchedCountry) == false)
    }

    /// Not locale-dependent: under a Turkish locale, localized folding maps
    /// "I" to dotless "ı" and "Indie" stopped matching the tag `indie`. CI runs
    /// in English, where both comparisons agree, so this pins the behavior
    /// rather than reproducing the Turkish failure.
    @Test
    func `tag filter matches tags case-insensitively`() {
        let filters = StationSearchFilters(tag: "Indie")
        let tagged = Station(id: "a", name: "Tagged", genre: "Rock", tags: ["rock", "indie"], listenerCount: 0)
        let untagged = Station(id: "b", name: "Untagged", genre: "Jazz", tags: ["jazz"], listenerCount: 0)

        #expect(filters.matches(tagged))
        #expect(filters.matches(untagged) == false)
    }
}
