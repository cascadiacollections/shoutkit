import Foundation

/// Decides whether a directory tag is a genre or something else that got typed
/// into the tags field.
///
/// The test is on a tag's *significant words*: lowercased, accents folded,
/// punctuation treated as a space, and the words that only say "this is a radio
/// station" removed. What is left is compared with four lists.
///
/// - **Places.** Every country and world region the system knows, by its name
///   in the six languages most of the directory is tagged in, plus two-letter
///   country codes. Asked of Foundation rather than typed out, so "Ecuador" is
///   covered without anyone having thought of it.
/// - **Languages.** The ones stations broadcast in. A typed list, because the
///   full ISO table also holds "Latin", "Irish" and "Hawaiian", which on a
///   radio dial are kinds of music.
/// - **Vague words.** "Local", "Entertainment", "Live", stream formats and
///   bitrates.
/// - **Known directory spam.** One uploader's name is on thousands of stations.
///
/// When a word could be read either way it is kept if it names a kind of
/// programme and dropped if it names a place. That is why "Hits", "Variety",
/// "Public Radio", "Latin" and the adjectives ("African", "Celtic") stay, and
/// "Jamaica", "Africa" and "Caribbean" go.
///
/// It lives in this package because two things ask it: Search, which reduces
/// the directory's tag list to chips (`GenreCuration` in `SearchFeatureCore`),
/// and ``StationGenre``, which picks the tag a station is captioned with.
public enum GenreNoise {
    /// A tag's words with the filler removed: "Talk Radio" is `["talk"]`,
    /// "South-America" is `["south", "america"]`, "Fm" is `[]`.
    public static func significantWords(in name: String) -> [String] {
        words(in: name).filter { fillerWords.contains($0) == false }
    }

    public static func isNoise(_ significantWords: [String]) -> Bool {
        let phrase = significantWords.joined(separator: " ")
        // Nothing left, or nothing but digits ("24/7", "128").
        guard phrase.contains(where: \.isLetter) else { return true }

        return vagueTags.contains(phrase)
            || isBitrate(phrase)
            || directorySpam.contains(phrase)
            || languages.contains(phrase)
            || isPlace(significantWords, phrase: phrase)
    }

    private static func words(in name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: { ($0.isLetter || $0.isNumber) == false })
            .map(String.init)
    }

    /// A number with a unit of bitrate after it: "320k", "192kbps",
    /// "128 kbit/s". A number with anything else after it is not one, which is
    /// what keeps "90s" and "80s Rock".
    private static func isBitrate(_ phrase: String) -> Bool {
        let unit = phrase.drop { $0.isNumber || $0 == " " }
        return unit.count < phrase.count && bitrateUnits.contains(String(unit))
    }

    private static func isPlace(_ significantWords: [String], phrase: String) -> Bool {
        if placeNames.contains(phrase) {
            return true
        }
        // The directory's own region tags are a continent with a qualifier in
        // front, and not every qualifier is one ICU has a name for:
        // "Rest-Europe", "Central-Europe", "Rest-Asia".
        if significantWords.count > 1, let last = significantWords.last, continents.contains(last) {
            return true
        }
        guard significantWords.count == 1, phrase.count == 2 else { return false }
        return countryCodes.contains(phrase) && genreAbbreviations.contains(phrase) == false
    }

    // MARK: - Lists

    /// Words that say a station is a station. Removed before anything is
    /// compared, so they neither make a tag a genre nor make two tags differ.
    private static let fillerWords: Set<String> = [
        "radio", "radios", "fm", "am", "webradio",
        "music", "musica", "musik", "musique",
        "station", "stations", "estacion", "emisora", "sender",
        "online", "internet", "web", "stream", "streaming",
    ]

    /// Tags that describe no kind of programme.
    private static let vagueTags: Set<String> = [
        "local", "national", "digital", "live", "free", "general", "other", "misc",
        "various", "varios", "variado", "variada",
        "entertainment", "entretenimiento", "entretenimento", "unterhaltung", "divertissement",
        "mp3", "aac", "aacp", "ogg", "flac", "hls", "m3u", "m3u8", "dab", "hd", "hq",
    ]

    /// What follows the number in a bitrate tag, as its words: "kbit/s" is
    /// "kbit s" by the time it is compared.
    private static let bitrateUnits: Set<String> = [
        "k", "kb", "kbps", "kbit", "kbits", "kb s", "kbit s", "kbits s",
    ]

    /// Uploader names the directory carries as tags.
    private static let directorySpam: Set<String> = ["moi merino"]

    /// Broadcast languages, in English and as they name themselves.
    private static let languages: Set<String> = [
        "english", "ingles", "spanish", "espanol", "castellano",
        "german", "deutsch", "aleman", "french", "francais",
        "portuguese", "portugues", "italian", "italiano",
        "russian", "ukrainian", "polish", "polski", "czech", "slovak",
        "dutch", "nederlands", "swedish", "norwegian", "danish", "finnish",
        "greek", "turkish", "turkce", "romanian", "hungarian", "bulgarian",
        "serbian", "croatian", "catalan",
        "arabic", "hebrew", "persian", "farsi", "urdu",
        "hindi", "tamil", "telugu", "bengali",
        "chinese", "mandarin", "cantonese", "japanese", "korean",
        "thai", "vietnamese", "indonesian",
    ]

    /// Two-letter tags that are a country code by spelling and a radio format
    /// by use. "Dj" is Djibouti's code and nobody means Djibouti.
    private static let genreAbbreviations: Set<String> = ["dj"]

    /// The last word of a region tag. Only consulted for tags of two words or
    /// more; a continent on its own is already in ``placeNames``.
    private static let continents: Set<String> = [
        "america", "americas", "amerika", "europe", "europa", "asia", "africa", "afrika", "oceania",
    ]

    /// ISO 3166 two-letter codes, lowercased.
    private static let countryCodes: Set<String> = Set(
        Locale.Region.isoRegions
            .map { $0.identifier.lowercased() }
            .filter { $0.count == 2 },
    )

    /// Place names Foundation does not give: spellings the directory uses that
    /// are not a region's current official name, and a few that are not
    /// countries at all.
    private static let extraPlaceNames: Set<String> = [
        "usa", "united states of america", "america", "uk", "great britain", "britain",
        "england", "scotland", "wales", "holland", "turkey", "czech republic",
        "uae", "eu", "middle east", "far east", "scandinavia", "balkans",
    ]

    /// Every country and world region, in the languages most of the directory
    /// is tagged in. "World" is left out: region 001 is a place to ICU and a
    /// genre to a record shop.
    ///
    /// Built once, on first use. About 1,500 lookups, 6 ms on an M-series Mac.
    private static let placeNames: Set<String> = {
        var names = extraPlaceNames
        let regions = Locale.Region.isoRegions.map(\.identifier).filter { $0 != "001" }
        for language in ["en", "es", "pt", "de", "fr", "it"] {
            let locale = Locale(identifier: language)
            for region in regions {
                guard let name = locale.localizedString(forRegionCode: region) else { continue }
                // Through the same reduction a tag gets, so the two sides of
                // the comparison cannot disagree about an accent or a hyphen.
                names.insert(significantWords(in: name).joined(separator: " "))
            }
        }
        names.remove("")
        return names
    }()
}
