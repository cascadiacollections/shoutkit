import Foundation
@testable import RadioDirectory
import Testing

/// The caption under a station: the first tag that is a genre, printed the way
/// Search prints its chips. The tag lists are real ones, copied from
/// Radio-Browser's most-clicked stations on 2026-12-23.
struct StationGenreTests {
    private func tags(_ csv: String) -> [String]? {
        Station.tags(fromCSV: csv)
    }

    // MARK: - Choosing the tag

    @Test(arguments: [
        // Classic Vinyl HD, which was captioned "1930".
        ("1930,1940,1950,1960,beautiful music,big band,classic hits,crooners,hd,jazz", "Beautiful Music"),
        // France Info: a stream format sorts first.
        ("aac,information,public radio,radio france", "Information"),
        // A frequency, a country, a language, and only then what it plays.
        ("99.9 fm,argentina,español,estación,fm,pop latino", "Pop Latino"),
        ("england,english,uk,world news", "World News"),
        ("192kbps,128 kbit/s,320k,hls,m3u8,dab+,flac,mp3,lounge", "Lounge"),
        ("radio,fm,online,music,24/7,live,national,digital radio,soul", "Soul"),
        // Nothing to skip: the first tag, as before.
        ("jazz,smooth jazz", "Jazz"),
    ])
    func `tags that are not genres are passed over for the first that is`(csv: String, caption: String) {
        #expect(StationGenre.first(in: tags(csv)) == caption)
    }

    @Test(arguments: ["1930,1940", "usa,english,radio,fm", "aac,hd,128,320k", "de", ""])
    func `a list with no genre in it has no caption of its own`(csv: String) {
        #expect(StationGenre.first(in: tags(csv)) == nil)
    }

    @Test func `no tags at all is no caption`() {
        #expect(StationGenre.first(in: nil) == nil)
        #expect(StationGenre.first(in: []) == nil)
    }

    @Test func `a number is a bitrate only with a bitrate's unit after it`() {
        for bitrate in ["128", "320k", "192kbps", "192 Kbps", "128 kbit/s", "64kb/s"] {
            #expect(StationGenre.isGenre(bitrate) == false, "\(bitrate)")
        }
        for genre in ["90s", "80s rock", "78-rpm", "2 step", "4 the floor", "k-pop"] {
            #expect(StationGenre.isGenre(genre), "\(genre)")
        }
    }

    // MARK: - Decades

    @Test func `a decade gives way to a style tagged after it`() {
        #expect(StationGenre.first(in: tags("1980s,1990s,hard rock,heavy metal")) == "Hard Rock")
        #expect(StationGenre.first(in: tags("00s,70s,80's,90s music,pop,rock")) == "Pop")
    }

    @Test func `a station tagged with nothing but decades is captioned with the first`() {
        #expect(StationGenre.first(in: tags("1980s")) == "1980s")
        #expect(StationGenre.first(in: tags("usa,80s,90s")) == "80s")
    }

    @Test func `slash-separated decades give way to a style but remain a fallback`() {
        #expect(StationGenre.first(in: tags("80s/90s,hard rock")) == "Hard Rock")
        #expect(StationGenre.first(in: tags("80s / 90's music,hard rock")) == "Hard Rock")
        #expect(StationGenre.first(in: tags("80s/90s,2000s")) == "80s/90s")
        #expect(StationGenre.first(in: tags("80s/rock,pop")) == "80s/Rock")
    }

    @Test func `a decade with a style in the same tag is that style's genre`() {
        #expect(StationGenre.first(in: tags("1990s,90s hip hop,rap")) == "90s Hip Hop")
    }

    // MARK: - The station's own place

    @Test func `a tag that repeats the station's state or country is where it is, not what it plays`() {
        // Radio Paradise. No list says California is a place; its record does.
        let paradise = tags("california,eclectic,free,internet,non-commercial")
        let california = ["The United States Of America", "California"]
        #expect(StationGenre.first(in: paradise, apartFrom: california) == "Eclectic")
        #expect(StationGenre.first(in: paradise) == "California")

        let laCien = tags("buenos-aires,rock nacional")
        #expect(StationGenre.first(in: laCien, apartFrom: ["Argentina", "Buenos Aires"]) == "Rock Nacional")
    }

    @Test func `an empty state or country rules nothing out`() {
        #expect(StationGenre.first(in: tags("jazz"), apartFrom: ["", "  "]) == "Jazz")
    }

    // MARK: - How it is printed

    @Test(arguments: [
        ("80s/90s", "80s/90s"),
        ("1980s", "1980s"), ("80's", "80's"), ("edm", "EDM"), ("uk garage", "UK Garage"),
        ("rnb", "R&B"), ("classic rock", "Classic Rock"), ("hip-hop", "Hip-Hop"), ("children's", "Children's"),
    ])
    func `a lowercase tag is printed as Search prints its chip`(tag: String, caption: String) {
        #expect(StationGenre.first(in: [tag]) == caption)
    }

    @Test(arguments: [("1980S", "1980s"), ("80'S", "80's"), ("Edm", "EDM"), ("Uk Garage", "UK Garage"), ("Dj", "DJ")])
    func `the label repairs what capitalizing every word does`(capitalized: String, label: String) {
        #expect(StationGenre.label(for: capitalized) == label)
    }

    @Test func `genre labels recognize words separated by non-space whitespace`() {
        #expect(StationGenre.label(for: "Uk\tGarage") == "UK Garage")
        #expect(StationGenre.first(in: ["90s\u{00A0}edm"]) == "90s EDM")
    }

    @Test(arguments: ["1980s", "EDM", "R&B", "Classic Rock", "Alternative / Indie", "Top 40", "", "DJs"])
    func `a label that is already right is left alone`(label: String) {
        #expect(StationGenre.label(for: label) == label)
    }
}

/// `Station.displayGenre`, for the stations a build before 2026-12-23 stored:
/// `genre` was the directory's first tag with every word capitalized.
struct StoredStationGenreTests {
    @Test func `a stored year gives way to the genre among the stored tags`() {
        // A recent, or a station in a cached directory list: tags were kept.
        let station = Station(
            id: "vinyl", name: "Classic Vinyl HD", genre: "1930",
            tags: ["1930", "1940", "beautiful music", "big band", "hd"], listenerCount: 0,
        )
        #expect(station.displayGenre == "Beautiful Music")
    }

    @Test(arguments: [("Aac", "Information"), ("England", "World News"), ("", "Information"), ("Radio", "Information")])
    func `so does any stored value that is not a genre`(stored: String, caption: String) {
        let tags = stored == "England" ? ["england", "english", "world news"] : ["aac", "information"]
        let station = Station(id: "a", name: "A", genre: stored, tags: tags, listenerCount: 0)
        #expect(station.displayGenre == caption)
    }

    @Test(arguments: [("1980S", "1980s"), ("Edm", "EDM"), ("Uk Garage", "UK Garage"), ("Classic Rock", "Classic Rock")])
    func `a stored genre keeps its place and has its label repaired`(stored: String, caption: String) {
        // A favorite: no tags were stored with it.
        #expect(Station(id: "a", name: "A", genre: stored, listenerCount: 0).displayGenre == caption)
        // With tags, a stored genre is still the caption: only noise is replaced.
        let tagged = Station(id: "a", name: "A", genre: stored, tags: ["ambient"], listenerCount: 0)
        #expect(tagged.displayGenre == caption)
    }

    @Test(arguments: ["1930", "France", "The United States Of America", "Radio", "stream.example.com", ""])
    func `a stored value with nothing better behind it is printed as it is`(stored: String) {
        #expect(Station(id: "a", name: "A", genre: stored, listenerCount: 0).displayGenre == stored)
        let noisyTags = Station(id: "a", name: "A", genre: stored, tags: ["1930", "usa"], listenerCount: 0)
        #expect(noisyTags.displayGenre == stored)
    }

    @Test(arguments: [
        "1930,1940,beautiful music", "1980s,1990s,hard rock", "1980s", "edm,uk garage", "usa,english",
        "california,eclectic", "rnb", "",
    ])
    func `what a record is mapped to today is printed unchanged`(tags: String) throws {
        let json = """
        [{"stationuuid":"a","name":"A","url":"https://x.example/a","tags":"\(tags)",
          "country":"France","state":"California"}]
        """
        let dtos = try JSONDecoder().decode([RadioBrowserStation].self, from: Data(json.utf8))
        let station = try #require(dtos.compactMap(RadioBrowserDirectoryClient.station(from:)).first)

        #expect(station.displayGenre == station.genre)
    }
}
