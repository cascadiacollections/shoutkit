import Foundation
import RadioDirectory

/// A genre as a chip shows it: the directory's tag, and the text to print.
///
/// Two fields because they are two jobs. ``genre`` is the value a browse sends
/// to the directory and the identity a chip is matched on, so it is passed
/// through untouched. ``label`` is only ever read by a person, so it is free to
/// repair what `RadioBrowserDirectoryClient`'s `.capitalized` does to a tag
/// ("1980S", "Edm").
public nonisolated struct DisplayGenre: Equatable, Hashable, Identifiable, Sendable {
    public let genre: Genre
    public let label: String

    public var id: Genre.ID {
        genre.id
    }

    public init(genre: Genre, label: String) {
        self.genre = genre
        self.label = label
    }
}

/// The directory's tag list, reduced to genres and cut into what Search shows
/// at once and what waits behind "More Genres".
public nonisolated struct CuratedGenres: Equatable, Sendable {
    public let primary: [DisplayGenre]
    public let remainder: [DisplayGenre]

    public static let empty = CuratedGenres(primary: [], remainder: [])

    public init(primary: [DisplayGenre], remainder: [DisplayGenre]) {
        self.primary = primary
        self.remainder = remainder
    }

    public var isEmpty: Bool {
        primary.isEmpty && remainder.isEmpty
    }

    /// The chips to draw: the primary list, plus the rest once it is disclosed.
    public func visible(showingAll: Bool) -> [DisplayGenre] {
        showingAll ? primary + remainder : primary
    }
}

/// Turns the directory's most-used tags into the genres Search offers.
///
/// Radio-Browser's tags are free text typed by whoever added the station, and
/// the top of the list by station count is not a list of genres: about half of
/// it is where the station is ("Usa", "De", "South-America"), what language it
/// speaks ("Español"), or the fact that it is a radio station ("Fm", "Radio",
/// "Music"). Idle Search drew all of it, 48 chips over five screens.
///
/// The rules, in the order they run:
///
/// 1. A tag is reduced to its significant words (see ``GenreNoise``). A tag
///    with none left, or whose words name a place, a language or nothing in
///    particular, is dropped.
/// 2. A tag whose significant words match an earlier tag's is a duplicate, and
///    the earlier one is kept: it has more stations. This is what folds case,
///    accents and punctuation ("Hip Hop", "Hip-Hop", "Hiphop") and the
///    spellings that only add "Radio" or "Music" ("Talk" and "Talk Radio").
/// 3. Order is the directory's, which is popularity. Nothing is re-sorted.
/// 4. The first ``primaryLimit`` are shown; the rest wait behind a disclosure.
///
/// `nonisolated` because this package defaults to the main actor and these are
/// pure functions the host tests call from a nonisolated suite.
public nonisolated enum GenreCuration {
    /// How many genres idle Search shows before the disclosure. Sixteen chips
    /// sized to their text are five or six rows, which with the section title
    /// fits above the keyboard on an iPhone; the keyboard is up whenever this
    /// screen is, because the tab focuses its field.
    public static let primaryLimit = 16

    /// A disclosure that reveals two chips is a control that costs more than it
    /// hides, so a remainder shorter than this is shown with the rest. It also
    /// keeps the paint-time seed, which is eighteen genres, in one piece.
    public static let minimumRemainder = 4

    public static func curate(
        _ genres: [Genre],
        primaryLimit: Int = primaryLimit,
        minimumRemainder: Int = minimumRemainder,
    ) -> CuratedGenres {
        var seenKeys = Set<String>()
        var seenLabels = Set<String>()
        var kept: [DisplayGenre] = []

        for genre in genres {
            let words = GenreNoise.significantWords(in: genre.name)
            guard GenreNoise.isNoise(words) == false else { continue }

            let label = label(for: genre.name)
            // Both checks: two tags can differ in their words and still print
            // the same ("Rnb" and "R&B"), and two chips that read alike are a
            // duplicate to the person looking at them.
            guard seenKeys.insert(words.joined()).inserted,
                  seenLabels.insert(label.lowercased()).inserted
            else { continue }

            kept.append(DisplayGenre(genre: genre, label: label))
        }

        let limit = max(primaryLimit, 1)
        guard kept.count - limit >= max(minimumRemainder, 1) else {
            return CuratedGenres(primary: kept, remainder: [])
        }
        return CuratedGenres(
            primary: Array(kept.prefix(limit)),
            remainder: Array(kept.dropFirst(limit)),
        )
    }

    /// The text a chip prints for a tag.
    ///
    /// The directory client capitalizes every word, which is right for "Classic
    /// Rock" and wrong in two ways this repairs: a plural or possessive "s"
    /// after a digit or an apostrophe ("1980S", "80'S"), and initialisms
    /// ("Edm"). Everything else is left exactly as it arrived, including its
    /// punctuation.
    public static func label(for name: String) -> String {
        name.split(separator: " ")
            .map { displayWord(String($0)) }
            .joined(separator: " ")
    }

    private static func displayWord(_ word: String) -> String {
        if let initialism = initialisms[word.lowercased()] {
            return initialism
        }
        guard word.last == "S", let previous = word.dropLast().last,
              previous.isNumber || previous == "'" || previous == "\u{2019}"
        else { return word }
        return String(word.dropLast()) + "s"
    }

    /// Whole words that are spelled in capitals. Short on purpose: these are
    /// the ones that turn up as radio formats, not a dictionary.
    private static let initialisms: [String: String] = [
        "aaa": "AAA", "ac": "AC", "aor": "AOR", "bbc": "BBC", "chr": "CHR",
        "dj": "DJ", "djs": "DJs", "ebm": "EBM", "edm": "EDM", "idm": "IDM",
        "mpb": "MPB", "npr": "NPR", "rnb": "R&B", "uk": "UK",
    ]
}
