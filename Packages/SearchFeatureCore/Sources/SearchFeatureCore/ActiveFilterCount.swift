import RadioDirectory

/// How many search filters are narrowing the results, for the badge on the
/// filter control.
///
/// Counted on the normalized filters, the same value the directory is sent, so
/// a tag field holding only spaces does not light the badge for a filter that
/// filters nothing. A minimum and a maximum bitrate are two filters: they are
/// two rows in the sheet and two phrases in the empty state's summary.
///
/// `nonisolated` because this package defaults to the main actor and this is a
/// pure count the host tests call from a nonisolated suite.
public nonisolated enum ActiveFilterCount {
    public static func of(_ filters: StationSearchFilters) -> Int {
        let filters = filters.normalized
        let isSet = [
            filters.bitrateMin != nil,
            filters.bitrateMax != nil,
            filters.tag != nil,
            filters.countryCode != nil,
        ]
        return isSet.count(where: \.self)
    }
}
