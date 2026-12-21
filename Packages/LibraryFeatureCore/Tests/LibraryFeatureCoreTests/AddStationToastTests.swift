@testable import LibraryFeatureCore
import Testing

struct AddStationToastTests {
    @Test func `saving a station by url shows the toast`() {
        #expect(AddStationToast.shouldShow(added: true))
    }

    @Test func `a refused add does not show the toast`() {
        #expect(AddStationToast.shouldShow(added: false) == false)
    }

    @Test func `the toast names the station that was saved`() {
        #expect(AddStationToast.message(stationName: "KEXP") == "Saved KEXP")
        #expect(AddStationToast.message(stationName: "Radio Paradise") == "Saved Radio Paradise")
    }
}
