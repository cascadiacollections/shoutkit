import RadioDirectory
@testable import SearchFeatureCore
import Testing

struct SearchResultRankingTests {
    // MARK: - The reported case

    /// The directory's first ten answers to a name search for "jazz", in the
    /// order it gave them on 2026-12-23, as the app holds them: bracketed
    /// suffixes already removed by `StationNameFormatter`, and the three
    /// keyword lists cut short after the word that matched (the real ones run
    /// to 180, 254 and 327 characters).
    static let jazzNames = [
        "101 SMOOTH JAZZ",
        "Smooth Jazz Lounge",
        "Radio Swiss Jazz",
        "IBIZA CHILLOUT LOUNGE - Ambient, Deep House, Balearic, Smooth Jazz, Acoustic, Chill House",
        "-- # TOP 100 CHARTS --- DJ MIXES -- Pop, Rock, Dance, House, Techno, Trance, Latin, Jazz, Blues",
        "Jazz Sakura",
        "Instrumental Jazz",
        "Jazz Radio Soul",
        "0R - COFFEE LOUNGE || Background Music, Jazz, Lounge, Chill, Smooth, Acoustic, Soft Pop",
        "0R - PIANO JAZZ LOUNGE || Jazz, Piano, Lounge, Smooth, Chill, Relax, Soft, Acoustic",
    ]

    @Test func `jazz puts the stations called jazz above the keyword lists`() {
        let ranked = SearchResultRanking.rank(Self.stations(named: Self.jazzNames), for: "jazz")

        #expect(ranked.map(\.name) == [
            "101 SMOOTH JAZZ",
            "Smooth Jazz Lounge",
            "Radio Swiss Jazz",
            "Jazz Sakura",
            "Instrumental Jazz",
            "Jazz Radio Soul",
            "0R - PIANO JAZZ LOUNGE || Jazz, Piano, Lounge, Smooth, Chill, Relax, Soft, Acoustic",
            "IBIZA CHILLOUT LOUNGE - Ambient, Deep House, Balearic, Smooth Jazz, Acoustic, Chill House",
            "-- # TOP 100 CHARTS --- DJ MIXES -- Pop, Rock, Dance, House, Techno, Trance, Latin, Jazz, Blues",
            "0R - COFFEE LOUNGE || Background Music, Jazz, Lounge, Chill, Smooth, Acoustic, Soft Pop",
        ])
    }

    /// Why the head of the name is part of the rule: in a keyword list the
    /// match starts a word like any other, so "a word starts with the query"
    /// alone would have left these two exactly where they were.
    @Test func `a word that matches deep in a keyword list is a mention, not the name`() {
        #expect(Self.tier(of: Self.jazzNames[3], for: "jazz") == .mentioned)
        #expect(Self.tier(of: Self.jazzNames[4], for: "jazz") == .mentioned)
        #expect(Self.tier(of: "Ella Radio - Christmas Jazz", for: "jazz") == .named)
    }

    // MARK: - Tiers

    @Test func `the three tiers come out in order and keep the directory's order inside each`() {
        let list = "Lounge Radio - Ambient, Deep House, Balearic, Chill, Jazz"
        let names = ["No Match One", list, "SmoothJazz.com", "Jazz24", "No Match Two", "Acid Jazz"]

        let ranked = SearchResultRanking.rank(Self.stations(named: names), for: "jazz")

        #expect(ranked.map(\.name) == [
            "SmoothJazz.com", "Jazz24", "Acid Jazz",
            list,
            "No Match One", "No Match Two",
        ])
    }

    /// A name that holds the query inside a word is still that station's
    /// name. Ranked below the names where it starts a word, "Skyrock", the
    /// directory's second answer to "rock", went to the bottom of forty.
    @Test func `a match inside a word in the head is the name, wherever the word starts`() {
        #expect(Self.tier(of: "Jazz24", for: "jaz") == .named)
        #expect(Self.tier(of: "1.FM - Bay Smooth Jazz Radio", for: "1.fm") == .named)
        #expect(Self.tier(of: "SmoothJazz.com", for: "jazz") == .named)
        #expect(Self.tier(of: "Skyrock", for: "rock") == .named)
        #expect(Self.tier(of: "Blue Note Radio", for: "jazz") == .unmatched)
    }

    @Test func `popular names with the query inside a word keep the directory's place`() {
        let names = ["Rock Antenne", "Skyrock", "Classic Rock Florida", "Radio Bob"]

        let ranked = SearchResultRanking.rank(Self.stations(named: names), for: "rock")

        #expect(ranked.map(\.name) == ["Rock Antenne", "Skyrock", "Classic Rock Florida", "Radio Bob"])
    }

    @Test func `the first place a name says it is the one that counts`() {
        let early = "Jazz FM - Soul, Funk, Blues, Latin, Fusion, Swing and more Jazz"
        #expect(Self.tier(of: early, for: "jazz") == .named)
    }

    @Test(arguments: ["JAZZ", "jazz", "Jazz", "ｊａｚｚ"])
    func `case and width do not matter`(query: String) {
        #expect(Self.tier(of: "Jazz Sakura", for: query) == .named)
        #expect(Self.tier(of: "JAZZ SAKURA", for: query) == .named)
    }

    @Test func `accents do not matter on either side`() {
        #expect(Self.tier(of: "Café del Mar", for: "cafe") == .named)
        #expect(Self.tier(of: "Cafe del Mar", for: "café") == .named)
        #expect(Self.tier(of: "Rádio Comercial", for: "RADIO COMERCIAL") == .named)
    }

    /// Word boundaries play no part, so a script that does not space its
    /// words is ranked by the same rule as one that does.
    @Test func `a script without word spaces matches at the start and inside`() {
        #expect(Self.tier(of: "ジャズ東京", for: "ジャズ") == .named)
        #expect(Self.tier(of: "東京ジャズ", for: "ジャズ") == .named)
        #expect(Self.tier(of: "東京ラジオ", for: "ジャズ") == .unmatched)
    }

    /// These scripts write a vowel or tone as a mark on the consonant before
    /// it, and Swift reads the pair as one character. A query that stops
    /// between the two is still part of the word, and the directory, which
    /// matches the text as typed, returns the station for it.
    @Test func `a query that stops before a combining mark still matches the word`() {
        #expect(Self.tier(of: "แจ๊ส เรดิโอ", for: "แจ") == .named)
        #expect(Self.tier(of: "जाज़ रेडियो", for: "ज") == .named)
        #expect(Self.tier(of: "เรดิโอ แจ๊ส", for: "เรดิโอ แจ") == .named)
        #expect(Self.tier(of: "วิทยุแจ๊ส", for: "แจ") == .named)
    }

    /// The stations being typed towards used to sink below every other
    /// result until the syllable was finished.
    @Test func `a half-typed syllable does not push its own stations to the bottom`() {
        let names = ["วิทยุ เอฟเอ็ม", "แจ๊ส เรดิโอ", "วิทยุแจ๊ส", "แจ๊ส เอฟเอ็ม"]
        let stations = Self.stations(named: names)

        let ranked = SearchResultRanking.rank(stations, for: "แจ")

        #expect(ranked.map(\.name) == ["แจ๊ส เรดิโอ", "วิทยุแจ๊ส", "แจ๊ส เอฟเอ็ม", "วิทยุ เอฟเอ็ม"])
    }

    // MARK: - Queries of several words

    @Test func `several words are one piece of text, punctuation and spacing aside`() {
        #expect(Self.tier(of: "101 SMOOTH JAZZ", for: "smooth jazz") == .named)
        #expect(Self.tier(of: "Smooth-Jazz FM", for: "smooth jazz") == .named)
        #expect(Self.tier(of: "Smooth Jazz Lounge", for: "smooth ja") == .named)
        #expect(Self.tier(of: "Radio Paradise", for: "  radio   par ") == .named)
    }

    @Test func `words out of order, apart, or cut short before the last do not match`() {
        #expect(Self.tier(of: "Jazz Smooth", for: "smooth jazz") == .unmatched)
        #expect(Self.tier(of: "Smooth Radio Jazz", for: "smooth jazz") == .unmatched)
        #expect(Self.tier(of: "Smoothie Jazz", for: "smooth jazz") == .unmatched)
        #expect(Self.tier(of: "Ultrasmooth Jazz", for: "smooth jazz") == .named)
    }

    /// The head is measured to where the match begins, not to where it ends.
    @Test func `a match that begins on the last scalar of the head is the name`() {
        let padding = String(repeating: "a", count: SearchResultRanking.headLength - 1)
        #expect(Self.tier(of: padding + "jazz", for: "jazz") == .named)
        #expect(Self.tier(of: padding + "ajazz", for: "jazz") == .mentioned)
    }

    // MARK: - Leaving the list alone

    @Test(arguments: ["", "   ", "\n\t", "-- !! --"])
    func `a query with nothing to match returns the input unchanged`(query: String) {
        let stations = Self.stations(named: Self.jazzNames)
        #expect(SearchResultRanking.rank(stations, for: query) == stations)
    }

    @Test func `a query no name holds returns the input unchanged`() {
        let stations = Self.stations(named: Self.jazzNames)
        #expect(SearchResultRanking.rank(stations, for: "kexp") == stations)
    }

    @Test func `a list whose names all match the same way is returned unchanged`() {
        let stations = Self.stations(named: ["Jazz Radio", "FIP Jazz", "Jazz London Radio", "TSF Jazz"])
        #expect(SearchResultRanking.rank(stations, for: "jazz") == stations)
    }

    @Test func `an empty list stays empty`() {
        #expect(SearchResultRanking.rank([], for: "jazz").isEmpty)
    }

    /// Ranking moves stations; it does not edit them. The untidy names here
    /// come back character for character.
    @Test func `every station comes back once and exactly as it went in`() {
        let stations = Self.stations(named: ["  SOFT JAZZ: Sax, piano  ", "Blue Note", "ＪＡＺＺ fm", "Café JAZZ"])

        let ranked = SearchResultRanking.rank(stations, for: "jazz")

        #expect(ranked.count == stations.count)
        #expect(Set(ranked) == Set(stations))
        #expect(ranked.map(\.name).contains("  SOFT JAZZ: Sax, piano  "))
    }

    // MARK: - Pages

    /// Search is one response today. This pins the rule for the day it is
    /// not: each page ranked by itself and appended, so nothing already on
    /// screen moves.
    @Test func `ranking each page as it arrives never moves a row already shown`() {
        let firstPage = Self.stations(named: ["Blue Note Radio", "Jazz FM", "Lounge Hits"], idPrefix: "p1")
        let secondPage = Self.stations(named: ["Soul Train", "Jazz24", "Jazz Radio"], idPrefix: "p2")

        let shown = SearchResultRanking.rank(firstPage, for: "jazz")
        let afterSecondPage = shown + SearchResultRanking.rank(secondPage, for: "jazz")

        #expect(Array(afterSecondPage.prefix(shown.count)) == shown)
        #expect(afterSecondPage.map(\.name) == [
            "Jazz FM", "Blue Note Radio", "Lounge Hits",
            "Jazz24", "Jazz Radio", "Soul Train",
        ])
    }

    /// The alternative, shown failing the property above: ranking everything
    /// loaded so far lifts the second page's name matches over rows the
    /// listener is already looking at.
    @Test func `ranking the accumulated list would move rows already shown`() {
        let firstPage = Self.stations(named: ["Blue Note Radio", "Jazz FM", "Lounge Hits"], idPrefix: "p1")
        let secondPage = Self.stations(named: ["Soul Train", "Jazz24", "Jazz Radio"], idPrefix: "p2")

        let shown = SearchResultRanking.rank(firstPage, for: "jazz")
        let reranked = SearchResultRanking.rank(shown + secondPage, for: "jazz")

        #expect(Array(reranked.prefix(shown.count)) != shown)
    }

    @Test func `ranking a ranked list again changes nothing`() {
        let once = SearchResultRanking.rank(Self.stations(named: Self.jazzNames), for: "jazz")
        #expect(SearchResultRanking.rank(once, for: "jazz") == once)
    }

    // MARK: - Helpers

    /// Stations in the given order, with ids that say where each one started.
    static func stations(named names: [String], idPrefix: String = "s") -> [Station] {
        names.enumerated().map { index, name in
            .fixture(id: Station.ID("\(idPrefix)\(index)"), name: name)
        }
    }

    private static func tier(of name: String, for query: String) -> SearchResultRanking.Tier {
        SearchResultRanking.tier(ofName: name, matching: SearchResultRanking.words(in: query))
    }
}
