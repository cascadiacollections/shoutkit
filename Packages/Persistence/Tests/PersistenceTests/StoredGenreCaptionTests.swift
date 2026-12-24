import Foundation
@testable import Persistence
import RadioDirectory
import Testing

/// Rows written before 2026-12-23 hold the directory's first tag as `genre`,
/// with every word capitalized. Nothing rewrites them, so the caption is
/// repaired when it is read (`Station.displayGenre`), from what each model
/// kept: a recent kept its tags, a favorite did not.
struct StoredGenreCaptionTests {
    @Test func `a recent stored with a year for a genre is captioned from its tags`() {
        let recent = RecentStation(
            stationID: "vinyl", name: "Classic Vinyl HD", genre: "1930",
            tagsCSV: "1930,1940,1950,1960,beautiful music,big band,hd,jazz",
        )

        #expect(recent.station.genre == "1930")
        #expect(recent.station.displayGenre == "Beautiful Music")
    }

    @Test func `a favorite's stored genre has its label repaired`() {
        let favorite = FavoriteStation(stationID: "eighties", name: ".977 80s", genre: "1980S")

        #expect(favorite.station.displayGenre == "1980s")
        #expect(FavoriteStation(stationID: "wave", name: "Dance Wave", genre: "Edm").station.displayGenre == "EDM")
    }

    @Test func `a favorite stored with a year keeps it, because nothing better was stored`() {
        let favorite = FavoriteStation(stationID: "vinyl", name: "Classic Vinyl HD", genre: "1930")

        #expect(favorite.station.displayGenre == "1930")
    }

    @Test func `a row written today reads back as it was written`() {
        let favorite = FavoriteStation(stationID: "vinyl", name: "Classic Vinyl HD", genre: "Beautiful Music")
        let recent = RecentStation(stationID: "wave", name: "Dance Wave", genre: "EDM", tagsCSV: "edm,uk garage")

        #expect(favorite.station.displayGenre == "Beautiful Music")
        #expect(recent.station.displayGenre == "EDM")
    }
}
