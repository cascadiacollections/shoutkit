import Foundation

/// Encodes `StationSearchFilters` as Radio-Browser query parameters. Internal
/// rather than `private` now that it lives beside the client rather than inside
/// its file; nothing outside this module names it.
extension StationSearchFilters {
    func radioBrowserQueryItems(excludingTag: Bool = false) -> [URLQueryItem] {
        var queryItems: [URLQueryItem] = []

        if let bitrateMin {
            queryItems.append(URLQueryItem(name: "bitrateMin", value: String(bitrateMin)))
        }
        if let bitrateMax {
            queryItems.append(URLQueryItem(name: "bitrateMax", value: String(bitrateMax)))
        }
        if excludingTag == false, let tag {
            queryItems.append(URLQueryItem(name: "tagList", value: tag.lowercased()))
        }
        if let countryCode {
            queryItems.append(URLQueryItem(name: "countrycode", value: countryCode))
        }

        return queryItems
    }

    /// These filters for checking a response that `countrycode` already
    /// narrowed. Radio-Browser names a country by its long ISO name ("The
    /// United States Of America", "The Netherlands"), which the local check's
    /// comparison with the region's display name ("United States") misses, so
    /// checking the country again dropped nearly every station the server had
    /// matched.
    var serverFiltered: StationSearchFilters {
        var filters = self
        filters.countryCode = nil
        return filters
    }
}
