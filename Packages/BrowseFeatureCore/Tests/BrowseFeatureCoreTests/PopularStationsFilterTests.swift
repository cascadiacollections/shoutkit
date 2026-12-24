@testable import BrowseFeatureCore
import RadioDirectory
import Testing

struct PopularStationsFilterTests {
    /// Ten stations, "s0" to "s9", in directory order.
    private let popular = (0 ..< 10).map { Station.fixture(id: Station.ID(rawValue: "s\($0)"), name: "Station \($0)") }

    private func ids(_ stations: [Station]) -> [String] {
        stations.map(\.id.rawValue)
    }

    // MARK: The pure filter

    @Test func `shelf stations are removed and the rest keep directory order`() {
        let result = PopularStationsFilter.stations(popular, excluding: ["s0", "s3", "s7"])

        #expect(ids(result) == ["s1", "s2", "s4", "s5", "s6", "s8", "s9"])
    }

    @Test func `an empty shelf returns the list unchanged`() {
        #expect(PopularStationsFilter.stations(popular, excluding: []) == popular)
    }

    @Test func `a shelf station the directory did not return changes nothing`() {
        #expect(PopularStationsFilter.stations(popular, excluding: ["elsewhere"]) == popular)
    }

    @Test func `a station added by URL does not remove a directory station`() {
        let named = [Station.fixture(id: "a", name: "Jazz FM")] + popular

        // Same name as a directory station, but its own `custom-` id.
        let result = PopularStationsFilter.stations(named, excluding: ["custom-1f0c", "s0"])

        #expect(ids(result) == ["a"] + (1 ..< 10).map { "s\($0)" })
    }

    @Test func `the smallest filtered grid is the minimum count`() {
        let eight = Array(popular.prefix(8))

        let result = PopularStationsFilter.stations(eight, excluding: ["s0", "s1"])

        #expect(result.count == PopularStationsFilter.minimumCount)
        #expect(ids(result) == ["s2", "s3", "s4", "s5", "s6", "s7"])
    }

    @Test func `a grid that would fall under the minimum is not filtered`() {
        let eight = Array(popular.prefix(8))

        #expect(PopularStationsFilter.stations(eight, excluding: ["s0", "s1", "s2"]) == eight)
    }

    @Test func `a shelf holding every popular station does not empty the grid`() {
        let three = Array(popular.prefix(3))

        #expect(PopularStationsFilter.stations(three, excluding: ["s0", "s1", "s2"]) == three)
    }

    @Test func `a short list with nothing to remove is returned as it is`() {
        let three = Array(popular.prefix(3))

        #expect(PopularStationsFilter.stations(three, excluding: ["elsewhere"]) == three)
    }

    @Test func `no popular stations is still no popular stations`() {
        #expect(PopularStationsFilter.stations([], excluding: ["s0"]).isEmpty)
    }

    @Test func `a station the directory returned twice is removed both times`() {
        let doubled = [popular[0]] + popular

        let result = PopularStationsFilter.stations(doubled, excluding: ["s0"])

        #expect(ids(result) == (1 ..< 10).map { "s\($0)" })
    }

    @Test func `a repeated station that is not on the shelf is left alone`() {
        let doubled = popular + [popular[9]]

        let result = PopularStationsFilter.stations(doubled, excluding: ["s0"])

        #expect(ids(result) == (1 ..< 10).map { "s\($0)" } + ["s9"])
    }

    // MARK: Settling

    @Test func `nothing is removed before the shelf has settled`() {
        let filter = PopularStationsFilter()

        #expect(filter.stations(from: popular) == popular)
    }

    @Test func `a settled shelf is removed from the grid`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s1", "s0"])

        #expect(ids(filter.stations(from: popular)) == (2 ..< 10).map { "s\($0)" })
    }

    @Test func `the same station twice on the shelf is one station`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0", "s0"])

        #expect(ids(filter.stations(from: popular)) == (1 ..< 10).map { "s\($0)" })
    }

    @Test func `a station played from the grid keeps its tile until the shelf settles again`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0"])

        // "s4" was tapped in the grid and is now at the front of the shelf.
        // Nothing tells the filter, so the grid cannot move.
        #expect(ids(filter.stations(from: popular)) == (1 ..< 10).map { "s\($0)" })

        filter.settle(shelf: ["s4", "s0"])
        #expect(ids(filter.stations(from: popular)) == ["s1", "s2", "s3", "s5", "s6", "s7", "s8", "s9"])
    }

    /// The shelf holds five. A sixth station played from the grid pushes the
    /// oldest off it, and that station must not reappear in the grid above the
    /// tile under the listener's finger.
    @Test func `a station pushed off a full shelf does not return to the grid until it settles`() {
        let wide = (0 ..< 24).map { Station.fixture(id: Station.ID(rawValue: "s\($0)"), name: "Station \($0)") }
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0", "s1", "s2", "s3", "s4"])
        let before = ids(filter.stations(from: wide))

        // "s9" is played; the shelf is now s9, s0, s1, s2, s3 and "s4" fell off.
        #expect(ids(filter.stations(from: wide)) == before)
        #expect(before.contains("s4") == false)

        filter.settle(shelf: ["s9", "s0", "s1", "s2", "s3"])
        #expect(ids(filter.stations(from: wide)).contains("s4"))
        #expect(ids(filter.stations(from: wide)).contains("s9") == false)
    }

    @Test func `a station dismissed from the shelf returns to the grid and undo removes it again`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0", "s1"])

        filter.dismiss("s0")
        #expect(ids(filter.stations(from: popular)) == ["s0"] + (2 ..< 10).map { "s\($0)" })

        filter.restore("s0")
        #expect(ids(filter.stations(from: popular)) == (2 ..< 10).map { "s\($0)" })
    }

    @Test func `dismissing a station that was never settled changes nothing`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0"])

        filter.dismiss("s5")
        #expect(ids(filter.stations(from: popular)) == (1 ..< 10).map { "s\($0)" })
    }

    @Test func `settling forgets earlier dismissals`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0", "s1"])
        filter.dismiss("s0")

        // The listener played "s0" again and came back to the screen.
        filter.settle(shelf: ["s0", "s1"])
        #expect(ids(filter.stations(from: popular)) == (2 ..< 10).map { "s\($0)" })
    }

    @Test func `settling an empty shelf clears what was removed`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["s0"])
        filter.settle(shelf: [])

        #expect(filter.stations(from: popular) == popular)
    }
}

/// The shelf as a column of rows, which is how it is drawn at the
/// accessibility text sizes.
struct PopularStationsFilterColumnTests {
    private func column(_ filter: PopularStationsFilter, of shelf: [Station.ID]) -> [String] {
        filter.settledEntries(of: shelf, id: \.self).map(\.rawValue)
    }

    @Test func `a play from the rows below does not add a row above them`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["a", "b"])

        // "s4" was played from the popular rows and is now the newest recent.
        #expect(column(filter, of: ["s4", "a", "b"]) == ["a", "b"])

        filter.settle(shelf: ["s4", "a", "b"])
        #expect(column(filter, of: ["s4", "a", "b"]) == ["s4", "a", "b"])
    }

    @Test func `a dismissal does not pull in the station the column had no room for`() {
        var filter = PopularStationsFilter()
        // Five recents; the column showed the first four.
        filter.settle(shelf: ["a", "b", "c", "d"])

        filter.dismiss("b")
        #expect(column(filter, of: ["a", "c", "d", "e"]) == ["a", "c", "d"])

        filter.restore("b")
        #expect(column(filter, of: ["a", "b", "c", "d", "e"]) == ["a", "b", "c", "d"])
    }

    @Test func `the column keeps the shelf's order, not the settle's`() {
        var filter = PopularStationsFilter()
        filter.settle(shelf: ["a", "b", "c"])

        #expect(column(filter, of: ["c", "a", "b"]) == ["c", "a", "b"])
    }

    @Test func `nothing is drawn before the shelf has settled`() {
        #expect(column(PopularStationsFilter(), of: ["a", "b"]).isEmpty)
    }
}
