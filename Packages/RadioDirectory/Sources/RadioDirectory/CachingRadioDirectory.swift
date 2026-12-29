import Foundation

/// Decorator that caches the two discovery calls every landing surface makes
/// (`genres()` and `topStations(limit:)`) with a short TTL, and coalesces
/// concurrent requests into a single base fetch — Listen Now and Browse both
/// refresh at launch, and without this the directory is hit twice for identical
/// data (which also matters for Radio-Browser etiquette).
///
/// Successful fetches are also written to a ``DirectorySnapshotStoring`` so the
/// content survives process death. That persisted copy is deliberately *not*
/// served from `genres()`/`topStations(limit:)` — those stay "what the directory
/// says now", and callers that want the saved copy ask for it explicitly through
/// ``DirectoryDiscoveryCaching``. Keeping the two apart is what lets a surface
/// know whether it's showing live or saved content.
///
/// Search, genre, and stream-endpoint calls are user-driven and distinct, so they
/// pass straight through. Failures are never cached; the next call retries.
public actor CachingRadioDirectory<C: Clock>: RadioDirectoryProviding, DirectoryDiscoveryCaching
    where C.Duration == Duration {
    /// Six hours: long enough that opening the app repeatedly in a day shows the
    /// same, instantly-painted list instead of a reshuffled one (top-click
    /// rankings drift constantly), short enough that a day's browsing isn't
    /// spent on yesterday's directory. Pull-to-refresh and the 4-hourly
    /// background refresh both bypass it.
    public static var defaultSnapshotTimeToLive: TimeInterval {
        6 * 60 * 60
    }

    private let base: any RadioDirectoryProviding
    private let timeToLive: TimeInterval
    /// In-memory TTL. `TestClock` in tests; production is ``ContinuousClock``.
    private let clock: C
    /// Wall clock for the persisted snapshot, which stores `Date`s that have to
    /// stay meaningful after this process is gone.
    private let now: @Sendable () -> Date

    private let snapshotStore: any DirectorySnapshotStoring?
    private let snapshotTimeToLive: TimeInterval
    /// Evaluated per memory-cache read and per snapshot read/write rather than
    /// captured once: the geo filter it describes changes at runtime.
    private let snapshotIdentity: @Sendable () async -> String?

    private struct GenresCache {
        let value: [Genre]
        let fetchedAt: C.Instant
        /// ``snapshotIdentity`` when this value was fetched. A later read under
        /// another region must not be served from it.
        let identity: String?
    }

    private var genresCache: GenresCache?

    /// An in-flight genres fetch. The generation keeps a fetch for one region
    /// from clearing a newer registration when the region changes mid-flight.
    private struct GenresInFlight {
        let task: Task<Result<[Genre], RadioDirectoryError>, Never>
        let identity: String?
        let generation: Int
    }

    private var genresInFlight: GenresInFlight?
    private var genresGeneration = 0

    /// A cached top-stations fetch, retained with the limit it was fetched at so
    /// a larger fetch can serve any smaller request.
    private struct TopStationsCache {
        let value: [Station]
        let fetchedLimit: Int
        let fetchedAt: C.Instant
        /// ``snapshotIdentity`` when this value was fetched.
        let identity: String?
    }

    private var topStationsCache: TopStationsCache?
    /// An in-flight top-stations base fetch and the limit it was issued with.
    /// The generation distinguishes concurrent mixed-limit fetches: a
    /// larger-limit request replaces a smaller in-flight registration, and the
    /// smaller fetch must not deregister (or cache over) the newer one when it
    /// completes.
    private struct TopStationsInFlight {
        let task: Task<Result<[Station], RadioDirectoryError>, Never>
        let limit: Int
        let generation: Int
        let identity: String?
    }

    private var topStationsInFlight: TopStationsInFlight?
    private var topStationsGeneration = 0

    /// Mirrors what's on disk. Read once per process (the disk read is coalesced
    /// through `snapshotLoad`), then kept in step by every persisted write.
    private var persistedSnapshot: DirectoryDiscoverySnapshot?
    private var didLoadPersistedSnapshot = false
    private var snapshotLoad: Task<DirectoryDiscoverySnapshot?, Never>?

    public init(
        base: any RadioDirectoryProviding,
        timeToLive: TimeInterval = 60,
        snapshotStore: any DirectorySnapshotStoring? = nil,
        snapshotTimeToLive: TimeInterval = CachingRadioDirectory<C>.defaultSnapshotTimeToLive,
        snapshotIdentity: @escaping @Sendable () async -> String? = { nil },
        now: @escaping @Sendable () -> Date = { Date() },
        clock: C,
    ) {
        self.base = base
        self.timeToLive = timeToLive
        self.clock = clock
        self.snapshotStore = snapshotStore
        self.snapshotTimeToLive = snapshotTimeToLive
        self.snapshotIdentity = snapshotIdentity
        self.now = now
    }

    // MARK: - Cached discovery calls

    public func genres() async throws(RadioDirectoryError) -> [Genre] {
        let identity = await snapshotIdentity()
        if let cache = genresCache, cache.identity == identity, isFresh(cache.fetchedAt) {
            return cache.value
        }

        if let inFlight = genresInFlight, inFlight.identity == identity {
            // Coalescing intentionally awaits the shared unstructured task to
            // completion; cancelling one caller does not cancel the base fetch.
            return try await inFlight.task.value.get()
        }

        return try await fetchGenres(identity: identity)
    }

    public func topStations(limit: Int) async throws(RadioDirectoryError) -> [Station] {
        guard limit > 0 else { return [] }
        let identity = await snapshotIdentity()
        // A larger cached fetch can serve any smaller request, but only for
        // the region it was fetched under.
        if let cache = topStationsCache,
           cache.identity == identity,
           cache.fetchedLimit >= limit,
           isFresh(cache.fetchedAt) {
            return Array(cache.value.prefix(limit))
        }

        if let inFlight = topStationsInFlight, inFlight.identity == identity, inFlight.limit >= limit {
            // Coalescing intentionally awaits the shared unstructured task to
            // completion; cancelling one caller does not cancel the base fetch.
            let stations = try await inFlight.task.value.get()
            return Array(stations.prefix(limit))
        }

        let result = await fetchTopStations(limit: limit, identity: identity)
        await storeTopStations(result, limit: limit, identity: identity)
        return try Array(result.get().prefix(limit))
    }

    /// Issues the base genres fetch and stores it only while the region it was
    /// fetched for is still the current one.
    private func fetchGenres(identity: String?) async throws(RadioDirectoryError) -> [Genre] {
        let base = self.base
        let task = Task<Result<[Genre], RadioDirectoryError>, Never> {
            do {
                return try await .success(base.genres())
            } catch let error as RadioDirectoryError {
                return .failure(error)
            } catch {
                return .failure(.transport(error.localizedDescription))
            }
        }

        genresGeneration += 1
        let generation = genresGeneration
        genresInFlight = GenresInFlight(task: task, identity: identity, generation: generation)
        let result = await task.value
        if genresInFlight?.generation == generation {
            genresInFlight = nil
        }

        if case let .success(genres) = result, await snapshotIdentity() == identity {
            genresCache = GenresCache(value: genres, fetchedAt: clock.now, identity: identity)
            await persist(genres: genres, identity: identity)
        }
        return try result.get()
    }

    /// Issues the base top-stations fetch, registering it so concurrent callers
    /// for the same region can coalesce onto it. Extracted from
    /// `topStations(limit:)` so the cache bookkeeping there stays readable.
    private func fetchTopStations(
        limit: Int,
        identity: String?,
    ) async -> Result<[Station], RadioDirectoryError> {
        let base = self.base
        let task = Task<Result<[Station], RadioDirectoryError>, Never> {
            do {
                return try await .success(base.topStations(limit: limit))
            } catch let error as RadioDirectoryError {
                return .failure(error)
            } catch {
                return .failure(.transport(error.localizedDescription))
            }
        }

        topStationsGeneration += 1
        let generation = topStationsGeneration
        topStationsInFlight = TopStationsInFlight(
            task: task,
            limit: limit,
            generation: generation,
            identity: identity,
        )
        let result = await task.value
        // Only deregister our own registration — a concurrent larger-limit
        // fetch, or one for a new region, may have replaced it while we awaited.
        if topStationsInFlight?.generation == generation {
            topStationsInFlight = nil
        }
        return result
    }

    /// Keeps a successful fetch when it still belongs to the current region,
    /// and when it would not replace a fresher larger fetch for that region.
    private func storeTopStations(
        _ result: Result<[Station], RadioDirectoryError>,
        limit: Int,
        identity: String?,
    ) async {
        guard case let .success(stations) = result else { return }
        // The region moved on while this fetch was in flight. Writing it now
        // would label the previous region's stations with the new one, in
        // memory and on disk.
        guard await snapshotIdentity() == identity else { return }
        let keepExisting = topStationsCache.map {
            $0.identity == identity && isFresh($0.fetchedAt) && $0.fetchedLimit > limit
        } ?? false
        guard keepExisting == false else { return }
        topStationsCache = TopStationsCache(
            value: stations,
            fetchedLimit: limit,
            fetchedAt: clock.now,
            identity: identity,
        )
        await persist(topStations: stations, limit: limit, identity: identity)
    }

    // MARK: - Persisted snapshot

    public func discoverySnapshotState() async -> DirectoryDiscoverySnapshotState? {
        let sourceIdentity = await snapshotIdentity()
        guard let snapshot = await snapshotIfIdentityMatches(sourceIdentity) else { return nil }
        // The conservative, oldest-half date: a surface may only skip its fetch
        // while *everything* it would render is inside the window.
        guard let capturedAt = snapshot.capturedAt else { return nil }
        // A capture "in the future" means the clock was set back since: its age
        // is unknown, so it is stale rather than fresh until the clock catches up.
        let age = now().timeIntervalSince(capturedAt)
        return DirectoryDiscoverySnapshotState(
            snapshot: snapshot,
            isFresh: age >= 0 && age < snapshotTimeToLive,
        )
    }

    public func invalidateMemoryCache() async {
        genresCache = nil
        topStationsCache = nil
    }

    /// The stored snapshot, but only while it still matches the identity in force
    /// *now* — the geo filter changes at runtime (a Settings toggle, or a location
    /// update), and content captured for another region has to stop being served
    /// the moment that happens, not on the next launch. A mismatch reads as "no
    /// snapshot": not served to a surface, and not merged into by ``persist``.
    private func snapshotIfIdentityMatches(_ sourceIdentity: String?) async -> DirectoryDiscoverySnapshot? {
        guard let snapshot = await storedSnapshot(),
              snapshot.sourceIdentity == sourceIdentity else { return nil }
        return snapshot
    }

    /// Reads the store once per process, coalescing concurrent first callers onto
    /// one file read. Identity is deliberately *not* checked here — that's the
    /// caller's job, per read, for the reason above.
    private func storedSnapshot() async -> DirectoryDiscoverySnapshot? {
        if didLoadPersistedSnapshot {
            return persistedSnapshot
        }

        if let snapshotLoad {
            return await snapshotLoad.value
        }

        guard let snapshotStore else {
            didLoadPersistedSnapshot = true
            return nil
        }

        let task = Task<DirectoryDiscoverySnapshot?, Never> {
            await snapshotStore.load()
        }

        snapshotLoad = task
        let snapshot = await task.value
        snapshotLoad = nil
        didLoadPersistedSnapshot = true
        persistedSnapshot = snapshot
        return snapshot
    }

    /// Rewrites the stored snapshot with one freshly fetched half, carrying the
    /// other half forward when it was captured under the same identity — the two are
    /// fetched independently, and a genres-only refresh must not drop the saved
    /// stations (or backdate them).
    private func persist(
        topStations: [Station]? = nil,
        limit: Int? = nil,
        genres: [Genre]? = nil,
        identity: String?,
    ) async {
        guard let snapshotStore else { return }

        // Load any persisted snapshot first, then verify the region identity
        // still matches what was fetched before reading `persistedSnapshot`
        // and writing the merged snapshot synchronously (no suspension in
        // between). Otherwise a region change mid-persist would stamp the
        // previous region's data with the new identity.
        _ = await storedSnapshot()
        guard await snapshotIdentity() == identity else { return }
        let existing = persistedSnapshot?.sourceIdentity == identity ? persistedSnapshot : nil

        let capturedAt = now()
        let snapshot = DirectoryDiscoverySnapshot(
            topStations: topStations.map {
                DirectoryDiscoverySnapshot.TopStations(
                    stations: $0,
                    limit: limit ?? $0.count,
                    capturedAt: capturedAt,
                )
            } ?? existing?.topStations,
            genres: genres.map {
                DirectoryDiscoverySnapshot.Genres(genres: $0, capturedAt: capturedAt)
            } ?? existing?.genres,
            sourceIdentity: identity,
        )

        // In-memory truth is updated synchronously with the merge; the file write
        // follows. If two concurrent writes race to the file the loser only costs
        // the on-disk copy one half until the next successful fetch rewrites it.
        persistedSnapshot = snapshot
        await snapshotStore.save(snapshot)
    }

    // MARK: - Pass-through calls

    public func searchStations(matching query: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await searchStations(matching: query, limit: limit, filters: .none)
    }

    public func searchStations(
        matching query: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        try await base.searchStations(matching: query, limit: limit, filters: filters)
    }

    public func stations(inGenre genre: String, limit: Int) async throws(RadioDirectoryError) -> [Station] {
        try await stations(inGenre: genre, limit: limit, filters: .none)
    }

    public func stations(
        inGenre genre: String,
        limit: Int,
        filters: StationSearchFilters,
    ) async throws(RadioDirectoryError) -> [Station] {
        try await base.stations(inGenre: genre, limit: limit, filters: filters)
    }

    public func station(id: Station.ID) async throws(RadioDirectoryError) -> Station? {
        try await base.station(id: id)
    }

    public func streamEndpoint(for station: Station) async throws(RadioDirectoryError) -> StreamEndpoint {
        try await base.streamEndpoint(for: station)
    }
}

// MARK: - Helpers

private extension CachingRadioDirectory {
    func isFresh(_ fetchedAt: C.Instant) -> Bool {
        fetchedAt.duration(to: clock.now) < .seconds(timeToLive)
    }
}
