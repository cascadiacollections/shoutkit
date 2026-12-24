import Foundation
import RadioDirectory

/// Puts the stations a typed query names ahead of the ones that only mention it.
///
/// The directory answers a name search in order of popularity, and its name
/// field is free text. Some stations use it as a keyword list: "IBIZA CHILLOUT
/// LOUNGE - Ambient, Deep House, Balearic, Smooth Jazz, …" is a real name, and
/// it is popular enough to sit fourth for "jazz", above "Jazz Sakura" and
/// "Instrumental Jazz". A listener typing a name is looking for the station
/// called that, so those rows read as wrong results.
///
/// This is a stable partition, not a sort. Stations fall into three tiers
/// (``Tier``) and keep the directory's order inside each one, because that
/// order is popularity and it is the only signal there is about which of two
/// equally good matches more people want.
///
/// **Where in the name the match begins decides the tier, and nothing else
/// does.** "A word of the name starts with the query" was the first rule
/// tried, and it moves nothing: a keyword list is made of words, so "Smooth
/// Jazz" in the middle of one starts a word as well as any name does. What
/// sets the lists apart is that the match is far into the name, past what a
/// row prints before it truncates. The evidence rows showed "IBIZA CHILLOUT
/// LOUNGE - Ambient…" with no "jazz" in sight. So a match counts as the
/// station's name when it begins in the head of the name (``headLength``).
///
/// Whether the match starts a word is deliberately not part of it. A second
/// version put names that hold the query inside a word below every name
/// where it starts one, and run against the live directory that sent
/// "Skyrock", the second most popular answer to "rock", to the bottom of
/// forty, and "SmoothJazz.com" from 23rd to 38th for "jazz". Those are the
/// stations' names. The complaint was keyword lists, and this demotes only
/// those.
///
/// **Names are compared, never changed.** Both sides are folded (case,
/// accents, full-width forms) and split into runs of letters and digits, so
/// "café" finds "Cafe del Mar" and "smooth jazz" finds "Smooth-Jazz FM". The
/// folded text is thrown away; every station comes back as it went in.
///
/// **A query of several words is one piece of text**, as it is to the
/// directory, which looks for it as a substring. Its words have to appear
/// in the name in that order, next to each other: "radio par" names "Radio
/// Paradise"; "smooth jazz" does not name "Smoothie Jazz" or "Jazz Smooth".
///
/// **Rank what arrived, never what is on screen.** A search is one response
/// today and it is ranked once, before it is published. If results are ever
/// loaded in pages, rank each page by itself and append it: ranking the
/// accumulated list would lift a late name match above rows already shown,
/// and a list that reshuffles under a thumb is worse than a mediocre order.
///
/// Only for a typed query. A genre chip asks what is *tagged* with a genre;
/// there every result matches by tag, the name is beside the point, and the
/// directory's order stands.
///
/// `nonisolated` because this package defaults to the main actor and this is
/// a pure function the host tests call from a nonisolated suite.
public nonisolated enum SearchResultRanking {
    /// How a station's name answers a query, best first.
    enum Tier: Int, CaseIterable, Sendable {
        /// The query begins in the head of the name.
        case named
        /// The name holds the query, but only past the head.
        case mentioned
        /// The name does not hold the query at all. The directory matched on
        /// something this cannot see, such as a tag or a bracketed suffix
        /// that was removed when the name was read in.
        case unmatched
    }

    /// How far into a name a match may begin and still count as the name,
    /// in Unicode scalars of the folded name with its punctuation collapsed.
    ///
    /// About what one line of a station row prints at the default text size
    /// before it truncates. It is a model of that, not a measurement: it
    /// cannot follow Dynamic Type or the width of the window, and it does
    /// not need to. A borderline name stays in the top tier, in the place
    /// the directory gave it, which is where it is today.
    static let headLength = 30

    /// `stations` with the name matches for `query` first.
    ///
    /// The order is the input's own when the query has no letters or digits
    /// in it, and when every station lands in the same tier, which covers a
    /// query that no name holds.
    public static func rank(_ stations: [Station], for query: String) -> [Station] {
        let queryWords = words(in: query)
        guard queryWords.isEmpty == false else { return stations }

        // `Dictionary(grouping:)` keeps each group in the order of the
        // original sequence, which is what makes this a stable partition.
        let byTier = Dictionary(grouping: stations) { tier(ofName: $0.name, matching: queryWords) }
        return Tier.allCases.flatMap { byTier[$0] ?? [] }
    }

    /// The folded words of `text`: runs of letters and digits, compared
    /// without case, accents or width. Punctuation only separates.
    ///
    /// No locale, so the same query ranks the same list the same way on
    /// every device. Composed afterwards, so two spellings of one letter
    /// are the same scalars when ``tier(ofName:matching:)`` compares them.
    static func words(in text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .precomposedStringWithCanonicalMapping
            .split(whereSeparator: { ($0.isLetter || $0.isNumber) == false })
    }

    /// Compared a Unicode scalar at a time, not a character at a time.
    /// Thai, Devanagari and many other scripts write a vowel or tone as a
    /// mark on the consonant before it, and Swift reads the pair as one
    /// character, so "แจ" (two letters into "แจ๊ส", jazz) is not a
    /// character-wise part of the word it is plainly the start of. Compared
    /// that way, the stations a listener was halfway through typing fell
    /// into `unmatched` and sank below every other result until the
    /// syllable was finished. The directory matches the text as typed, and
    /// so does this.
    static func tier(ofName name: String, matching queryWords: [Substring]) -> Tier {
        let nameText = Array(words(in: name).joined(separator: " ").unicodeScalars)
        let queryText = Array(queryWords.joined(separator: " ").unicodeScalars)
        guard let offset = firstOffset(of: queryText, in: nameText) else { return .unmatched }
        return offset < headLength ? .named : .mentioned
    }

    /// Where `needle` first begins in `haystack`, if it is there. The first
    /// occurrence is the one that matters: a name that says it early is not
    /// made a keyword list by saying it again later.
    private static func firstOffset(of needle: [Unicode.Scalar], in haystack: [Unicode.Scalar]) -> Int? {
        guard needle.isEmpty == false, needle.count <= haystack.count else { return nil }
        return (0 ... haystack.count - needle.count).first { start in
            haystack[start ..< start + needle.count].elementsEqual(needle)
        }
    }
}
