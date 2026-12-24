import RadioDirectory
@testable import SearchFeatureCore
import Testing

struct ActiveFilterCountTests {
    @Test func `no filters count as none`() {
        #expect(ActiveFilterCount.of(.none) == 0)
    }

    @Test func `each filter that is set counts once`() {
        #expect(ActiveFilterCount.of(StationSearchFilters(bitrateMin: 128)) == 1)
        #expect(ActiveFilterCount.of(StationSearchFilters(bitrateMin: 128, bitrateMax: 320)) == 2)
        #expect(ActiveFilterCount.of(
            StationSearchFilters(bitrateMin: 128, bitrateMax: 320, tag: "jazz", countryCode: "US"),
        ) == 4)
    }

    /// The sheet writes a field's raw text into the filters while it is being
    /// typed, so a tag of spaces can be sitting there. It filters nothing.
    @Test func `a blank text filter is not counted`() {
        var filters = StationSearchFilters()
        filters.tag = "   "
        filters.countryCode = " "

        #expect(ActiveFilterCount.of(filters) == 0)
    }
}
