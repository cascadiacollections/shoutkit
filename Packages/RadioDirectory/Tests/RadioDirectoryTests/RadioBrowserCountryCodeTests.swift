import Foundation
@testable import RadioDirectory
import Testing

struct RadioBrowserCountryCodeTests {
    @Test(arguments: ["en_001", "es_419", "en_EU", "en_EZ", "en_UN"])
    func `locale macroregions use the global directory`(identifier: String) {
        let filter = RadioBrowserGeoFilter(locale: Locale(identifier: identifier))
        #expect(filter.countryCode == nil)
        #expect(filter.snapshotIdentity == "country=any")
    }

    @Test(arguments: ["USA", "U1", "ß"])
    func `country codes must be two ASCII letters before uppercasing`(code: String) {
        #expect(RadioBrowserGeoFilter(countryCode: code).countryCode == nil)
    }
}
