@testable import SettingsFeatureCore
import Testing

struct ImportToastTests {
    @Test func `importing new favorites shows the toast`() {
        #expect(ImportToast.shouldShow(addedCount: 2))
    }

    @Test func `an import that adds nothing does not show the toast`() {
        #expect(ImportToast.shouldShow(addedCount: 0) == false)
    }

    @Test func `a single imported favorite uses the singular toast`() {
        #expect(ImportToast.message(addedCount: 1) == "Imported 1 favorite")
    }

    @Test func `several imported favorites use the plural toast`() {
        #expect(ImportToast.message(addedCount: 12) == "Imported 12 favorites")
    }
}
