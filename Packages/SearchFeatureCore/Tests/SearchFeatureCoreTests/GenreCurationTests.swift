import RadioDirectory
@testable import SearchFeatureCore
import Testing

struct GenreCurationTests {
    private func genres(_ names: String...) -> [Genre] {
        names.map { Genre(name: $0) }
    }

    private func labels(_ names: String...) -> [String] {
        let curated = GenreCuration.curate(names.map { Genre(name: $0) }, primaryLimit: 100)
        return curated.primary.map(\.label)
    }

    /// The top of Radio-Browser's tag list as the baseline screenshots showed
    /// it on 2026-12-23, in that order.
    private static let liveTags = [
        "Eclectic / Indie", "Pop", "Usa", "United States", "Music", "News",
        "South-America", "Rock", "Western-Europe", "Talk", "Hits", "Dance",
        "Oldies", "Public Radio", "Classical", "Jazz", "Entretenimiento", "Radio",
        "Christian", "Brazil", "Electronic", "Estación", "De", "Germany",
        "1980S", "México", "Local", "Community Radio", "Top 40", "Norteamérica",
        "Fm", "Br", "Classic Hits", "Country", "Música", "Moi Merino",
        "Classic Rock", "Adult Contemporary", "Co", "Español", "Latinoamérica", "House",
    ]

    @Test func `the live tag list is reduced to its genres in the directory's order`() {
        let curated = GenreCuration.curate(Self.liveTags.map { Genre(name: $0) }, primaryLimit: 100)

        #expect(curated.primary.map(\.label) == [
            "Eclectic / Indie", "Pop", "News", "Rock", "Talk", "Hits", "Dance",
            "Oldies", "Public Radio", "Classical", "Jazz", "Christian", "Electronic",
            "1980s", "Community Radio", "Top 40", "Classic Hits", "Country",
            "Classic Rock", "Adult Contemporary", "House",
        ])
        #expect(curated.remainder.isEmpty)
    }

    @Test func `the paint time seed passes through untouched`() {
        let curated = GenreCuration.curate(Genre.paintTimeDefaults)

        #expect(curated.primary.map(\.genre) == Genre.paintTimeDefaults)
        #expect(curated.primary.map(\.label) == Genre.paintTimeDefaults.map(\.name))
        #expect(curated.remainder.isEmpty)
    }

    @Test func `countries are dropped by name in the directory's languages`() {
        #expect(labels("Germany", "Deutschland", "Brasil", "México", "Espagne", "Italia", "Jazz") == ["Jazz"])
        #expect(labels("Usa", "United States Of America", "Uk", "England", "Holland", "Blues") == ["Blues"])
    }

    @Test func `two letter country codes are dropped but a format abbreviation is kept`() {
        #expect(labels("De", "Br", "Co", "Us", "It", "Dj", "Soul") == ["DJ", "Soul"])
    }

    @Test func `continents and regions are dropped however they are punctuated`() {
        #expect(labels(
            "South-America", "Western Europe", "Norteamérica", "Latinoamérica",
            "Europa", "Asia", "Middle East", "Rest-Europe", "Central-Europe", "Rest-Asia", "Folk",
        ) == ["Folk"])
    }

    @Test func `a region's adjective is a kind of music and stays`() {
        #expect(labels("Africa", "African", "Latin America", "Latin", "Americana") == ["African", "Latin", "Americana"])
    }

    @Test func `broadcast languages are dropped`() {
        #expect(labels("Español", "English", "Deutsch", "Français", "Portuguese", "Reggae") == ["Reggae"])
    }

    @Test func `words that only say it is a radio station are dropped`() {
        #expect(labels(
            "Fm", "Am", "Radio", "Music", "Música", "Estación", "Station",
            "Internet Radio", "Online Music", "Web Radio", "Metal",
        ) == ["Metal"])
    }

    @Test func `vague tags, stream formats and bare numbers are dropped`() {
        #expect(labels("Local", "Local Radio", "Entertainment", "Live", "Mp3", "24/7", "128", "Ambient") == ["Ambient"])
    }

    @Test func `bitrates and what a station's caption taught the rule are dropped, and decades stay`() {
        #expect(labels(
            "192Kbps", "128 Kbit/S", "320K", "Hls", "Dab+", "National", "Digital Radio", "House",
        ) == ["House"])
        // Under a station a decade gives way to a style. Here it is something to browse.
        #expect(labels("1980S", "90S", "80S Rock") == ["1980s", "90s", "80s Rock"])
    }

    @Test func `a known spam uploader's name is dropped`() {
        #expect(labels("Moi Merino", "Sports") == ["Sports"])
    }

    @Test func `formats that sound generic are kept`() {
        let kept = ["Hits", "Variety", "Public Radio", "Local News", "Top 40", "World", "Talk"]
        let curated = GenreCuration.curate(kept.map { Genre(name: $0) }, primaryLimit: 100)
        #expect(curated.primary.map(\.label) == kept)
    }

    @Test func `duplicates differing in case, accents or punctuation keep the first`() {
        let curated = GenreCuration.curate(
            [
                Genre(name: "Hip Hop", stationCount: 900),
                Genre(name: "hip hop", stationCount: 700),
                Genre(name: "Hip-Hop", stationCount: 500),
                Genre(name: "Hiphop", stationCount: 300),
                Genre(name: "Electrónica", stationCount: 200),
                Genre(name: "Electronica", stationCount: 100),
            ],
            primaryLimit: 100,
        )

        #expect(curated.primary.map(\.genre) == [
            Genre(name: "Hip Hop", stationCount: 900),
            Genre(name: "Electrónica", stationCount: 200),
        ])
    }

    @Test func `a tag that only adds radio or music to an earlier one is a duplicate`() {
        #expect(labels("Talk", "Talk Radio", "Pop Music", "Pop", "Christian", "Christian Music") == [
            "Talk", "Pop Music", "Christian",
        ])
    }

    @Test func `two tags that print the same are one chip`() {
        #expect(labels("R&B", "Rnb") == ["R&B"])
    }

    @Test func `the label is tidied and the tag sent to the directory is not`() {
        let tags = ["1980S", "80'S", "Edm", "Uk Garage", "Classic Rock", "Children's"]
        let curated = GenreCuration.curate(tags.map { Genre(name: $0) }, primaryLimit: 100)

        #expect(curated.primary.map(\.label) == ["1980s", "80's", "EDM", "UK Garage", "Classic Rock", "Children's"])
        #expect(curated.primary.map(\.genre.name) == tags)
        #expect(curated.primary.map(\.id) == tags)
    }

    @Test func `genres past the limit wait in the remainder`() {
        let names = (1 ... 30).map { "Genre\($0)" }
        let curated = GenreCuration.curate(names.map { Genre(name: $0) })

        #expect(curated.primary.map(\.label) == Array(names.prefix(GenreCuration.primaryLimit)))
        #expect(curated.remainder.map(\.label) == Array(names.dropFirst(GenreCuration.primaryLimit)))
        #expect(curated.visible(showingAll: false) == curated.primary)
        #expect(curated.visible(showingAll: true).map(\.label) == names)
    }

    @Test func `the limit counts genres, not tags`() {
        let curated = GenreCuration.curate(
            genres("Usa", "Pop", "De", "Rock", "Fm", "Jazz", "Radio", "Soul", "Folk", "Blues", "Metal"),
            primaryLimit: 3,
            minimumRemainder: 1,
        )

        #expect(curated.primary.map(\.label) == ["Pop", "Rock", "Jazz"])
        #expect(curated.remainder.map(\.label) == ["Soul", "Folk", "Blues", "Metal"])
    }

    @Test func `a remainder too short to be worth a disclosure is shown with the rest`() {
        let names = (1 ... 6).map { "Genre\($0)" }
        let folded = GenreCuration.curate(names.map { Genre(name: $0) }, primaryLimit: 4, minimumRemainder: 3)
        let split = GenreCuration.curate(names.map { Genre(name: $0) }, primaryLimit: 4, minimumRemainder: 2)

        #expect(folded.primary.count == 6)
        #expect(folded.remainder.isEmpty)
        #expect(split.primary.count == 4)
        #expect(split.remainder.count == 2)
    }

    @Test func `no tags, or only noise, is empty`() {
        #expect(GenreCuration.curate([]) == .empty)
        #expect(GenreCuration.curate([]).isEmpty)
        #expect(GenreCuration.curate(genres("Usa", "Fm", "Radio", "Español", "  ", "")).isEmpty)
    }
}
