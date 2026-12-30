import Foundation

/// The genre a station is captioned with.
///
/// Radio-Browser has no genre field. It has tags, typed by whoever added the
/// station and returned in alphabetical order, so the first one is whatever
/// sorts first: a year ("1930" on a big-band station tagged 1930 to 1960), a
/// stream format ("aac"), where the station is. The caption is the first tag
/// that ``GenreNoise`` does not rule out, printed as Search prints its chips
/// (``first(in:apartFrom:)`` has the two exceptions).
///
/// The rule is applied twice, on purpose:
///
/// - **When a directory record is mapped**, so `Station.genre` is right for
///   everything that reads or stores it: favorites, recents, links, the widget,
///   CarPlay, the lock screen.
/// - **When a caption is drawn** (``Station/displayGenre``), because stations
///   saved or cached by an earlier build still carry the old value.
public enum StationGenre {
    /// What a station is called when it has no genre and no country.
    public static let fallback = "Radio"

    /// Whether a tag names a kind of programme, as opposed to a place, a
    /// language, a year, a stream format or nothing in particular.
    public static func isGenre(_ tag: String) -> Bool {
        GenreNoise.isNoise(GenreNoise.significantWords(in: tag)) == false
    }

    /// The first of a station's tags that is a genre, as it is printed, or
    /// `nil` when none is.
    ///
    /// Two things are passed over that ``isGenre(_:)`` alone would keep:
    ///
    /// - A tag that repeats one of `ownPlaces`, the country and state the
    ///   directory records for this station. No list of the world's states
    ///   and provinces is needed to know that "california" on a station in
    ///   California is not its genre.
    /// - A decade or a slash-separated list of decades, while there is a style
    ///   to print instead. "1980s, 1990s, hard rock" is a hard rock station.
    ///   A station tagged with nothing but decades keeps its first decade tag.
    ///
    /// Capitalized before it is labelled, as the genre strip's names are,
    /// because the directory's tags are lowercase.
    public static func first(in tags: [String]?, apartFrom ownPlaces: [String] = []) -> String? {
        let places = Set(ownPlaces.map(GenreNoise.significantWords(in:)))
        var decade: String?
        for tag in tags ?? [] {
            let words = GenreNoise.significantWords(in: tag)
            guard GenreNoise.isNoise(words) == false, places.contains(words) == false else { continue }
            guard isDecadeTag(tag, words: words) else { return label(for: tag.capitalized) }
            decade = decade ?? tag
        }
        return decade.map { label(for: $0.capitalized) }
    }

    private static func isDecadeTag(_ tag: String, words: [String]) -> Bool {
        if isDecade(words) {
            return true
        }
        let parts = tag.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count > 1 && parts.allSatisfy { isDecade(GenreNoise.significantWords(in: String($0))) }
    }

    /// "80s", "1980s", "80's", and either with "music" after it, which is
    /// filler by the time the words arrive here.
    private static func isDecade(_ significantWords: [String]) -> Bool {
        let phrase = significantWords.joined()
        guard phrase.last == "s" else { return false }
        let digits = phrase.dropLast()
        return (digits.count == 2 || digits.count == 4) && digits.allSatisfy(\.isNumber)
    }

    /// Builds the tables ``GenreNoise`` compares against, which the first
    /// question asked of it otherwise does: about 1,500 place-name lookups,
    /// 6 ms on an M-series Mac. The app calls this off the main thread at
    /// launch so the first caption drawn does not wait for it.
    public static func warmUp() {
        _ = isGenre("pop")
    }

    /// The text printed for a genre.
    ///
    /// Capitalizing every word is right for "Classic Rock" and wrong in two
    /// ways this repairs: a plural or possessive "s" after a digit or an
    /// apostrophe ("1980S", "80'S"), and initialisms ("Edm"). Everything else
    /// is left as it arrived, including its punctuation, except that whitespace
    /// is collapsed to single spaces. Applying it to its own output changes nothing.
    public static func label(for name: String) -> String {
        name.split(whereSeparator: \.isWhitespace)
            .map { token in
                token.split(separator: "/", omittingEmptySubsequences: false)
                    .map { displayWord(String($0)) }
                    .joined(separator: "/")
            }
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

public extension Station {
    /// The genre to print under this station's name.
    ///
    /// ``genre`` is what was stored, and a station saved before 2026-12-23
    /// stored the directory's first tag, capitalized. So:
    ///
    /// 1. A stored value that is a genre is printed, with its label repaired
    ///    ("1980S" reads "1980s").
    /// 2. One that is not ("1930", "Aac", "Usa") gives way to the first genre
    ///    among ``tags``, when the station was stored with its tags. Recents
    ///    and cached directory lists were; favorites were not.
    /// 3. Otherwise the stored value is printed as it is. It may be the
    ///    country a station with no usable tag falls back to, which is not a
    ///    genre either and is still the best caption there is.
    var displayGenre: String {
        if StationGenre.isGenre(genre) {
            return StationGenre.label(for: genre)
        }
        return StationGenre.first(in: tags) ?? StationGenre.label(for: genre)
    }
}
