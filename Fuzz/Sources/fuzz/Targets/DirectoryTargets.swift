import Foundation
@testable import RadioDirectory

private struct FixedRegion: RadioBrowserGeoFilterProviding {
    func currentGeoFilter() async -> RadioBrowserGeoFilter? {
        RadioBrowserGeoFilter(countryCode: "US")
    }
}

/// What every station a directory hands the app must satisfy, whatever the
/// server sent.
private func requireUsable(_ station: Station, from source: String) {
    require(station.id.rawValue.isEmpty == false, "\(source): station with an empty id")
    require(
        station.name.isEmpty == false && station.name == station.name.trimmingCharacters(in: .whitespacesAndNewlines),
        "\(source): station named \(quoted(station.name))",
    )
    if let bitrate = station.bitrate, source.hasPrefix("radio-browser") {
        require(bitrate > 0, "\(source): bitrate \(bitrate)")
    }
    if let artwork = station.artworkURL {
        // Cleartext artwork is blocked by App Transport Security.
        require(artwork.scheme?.lowercased() != "http", "\(source): artwork \(quoted(artwork.absoluteString))")
    }
}

private func requireUnique(_ stations: [Station], from source: String) {
    require(Set(stations.map(\.id)).count == stations.count, "\(source): the same station twice")
}

/// A Radio-Browser response body, through every request the client makes.
let radioBrowserTarget = FuzzTarget(
    name: "radio-browser",
    summary: "RadioBrowserDirectoryClient end to end on any response body",
) { input in
    let client = RadioBrowserDirectoryClient(
        hosts: [URL(fileURLWithPath: "/")].compactMap { _ in URL(string: "https://fuzz.invalid") },
        transport: CannedTransport(body: input.restData),
        retryPolicy: singleAttempt,
        geoFilterProvider: FixedRegion(),
    )
    let filters = StationSearchFilters(bitrateMin: 64, bitrateMax: 32, tag: "rock", countryCode: "us")
    // The country is the server's to match, on `countrycode`. The names it sends
    // ("The United States Of America") are not the region's display name.
    var withoutCountry = filters
    withoutCountry.countryCode = nil
    let localFilters = withoutCountry.normalized
    let unresolved = Station(id: "960e57c8-0601-11e8-ae97-52543be04c81", name: "Fuzz", genre: "", listenerCount: 0)

    blocking {
        if let genres = try? await client.genres() {
            // A genre's name is its identity in the genre strip.
            require(Set(genres.map(\.name)).count == genres.count, "radio-browser: the same genre twice")
            for genre in genres {
                require(
                    genre.name.isEmpty == false
                        && genre.name == genre.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    "radio-browser: genre named \(quoted(genre.name))",
                )
            }
        }
        if let stations = try? await client.topStations(limit: 5) {
            require(stations.count <= 5, "radio-browser: \(stations.count) top stations for a limit of 5")
            requireUnique(stations, from: "radio-browser top")
            stations.forEach { requireUsable($0, from: "radio-browser top") }
        }
        if let stations = try? await client.searchStations(matching: "fuzz", limit: 3, filters: filters) {
            require(stations.count <= 3, "radio-browser: \(stations.count) search results for a limit of 3")
            for station in stations {
                requireUsable(station, from: "radio-browser search")
                require(localFilters.matches(station), "radio-browser: result does not match its own filter")
            }
            // The same response, asked for without a country, is the same list.
            let anywhere = try? await client.searchStations(matching: "fuzz", limit: 3, filters: localFilters)
            require(anywhere == stations, "radio-browser: a country filter dropped what the server matched")
        }
        if let stations = try? await client.stations(inGenre: "Jazz", limit: 50) {
            stations.forEach { requireUsable($0, from: "radio-browser genre") }
        }
        // A limit below one is a caller's mistake, and must not be a trap.
        if let stations = try? await client.searchStations(matching: "fuzz", limit: -1) {
            require(stations.count <= 1, "radio-browser: \(stations.count) search results for a limit of -1")
        }
        if let stations = try? await client.stations(inGenre: "Jazz", limit: 0) {
            require(stations.count <= 1, "radio-browser: \(stations.count) genre results for a limit of 0")
        }
        if let station = try? await client.station(id: unresolved.id) {
            requireUsable(station, from: "radio-browser lookup")
        }
        if let endpoint = try? await client.streamEndpoint(for: unresolved) {
            require(endpoint.stationID == unresolved.id, "radio-browser: endpoint for another station")
            require(endpoint.format == StreamFormat(url: endpoint.url), "radio-browser: format does not fit the URL")
        }
        await client.reportPlay(stationID: unresolved.id)
    }
}

/// The discovery snapshot file in Application Support, with any content.
let discoverySnapshotTarget = FuzzTarget(
    name: "discovery-snapshot",
    summary: "FileDirectorySnapshotStore reads any file, and what it reads re-saves the same",
) { input in
    let file = scratchDirectory.appendingPathComponent("DiscoverySnapshot.v1.json")
    let copy = scratchDirectory.appendingPathComponent("copy/DiscoverySnapshot.v1.json")
    guard (try? input.restData.write(to: file)) != nil else { return }

    blocking {
        guard let snapshot = await FileDirectorySnapshotStore(fileURL: file).load() else { return }
        require(snapshot.isEmpty == false, "an empty snapshot was returned instead of nil")
        _ = snapshot.capturedAt
        // What loads is what the caching directory serves and later re-saves.
        // One save may round a date to the whole second the file format
        // keeps; after that the file must be stable.
        //
        // Not for a station whose URL does not read back (see `readsBack`):
        // that file saves and does not load, and the directory is asked again.
        let urls = snapshot.savedStations.flatMap { [$0.artworkURL, $0.preferredStreamURL] }.compactMap(\.self)
        guard urls.allSatisfy(readsBack) else { return }

        let store = FileDirectorySnapshotStore(fileURL: copy)
        await store.save(snapshot)
        guard let saved = await store.load() else {
            require(false, "a loaded snapshot did not load again once saved")
            return
        }
        require(
            saved.savedStations == snapshot.savedStations && saved.savedGenres == snapshot.savedGenres
                && saved.sourceIdentity == snapshot.sourceIdentity,
            "a loaded snapshot's content changed when saved",
        )
        await store.save(saved)
        let again = await store.load()
        require(again == saved, "a saved snapshot changed when saved and loaded again")
    }
}
