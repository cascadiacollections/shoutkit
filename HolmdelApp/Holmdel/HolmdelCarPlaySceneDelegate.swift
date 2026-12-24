#if canImport(CarPlay)
    import CarPlay
    import Observation
    import Persistence
    import Playback
    import RadioDirectory
    import UIKit

    @MainActor
    final class HolmdelCarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
        private enum Limits {
            static let libraryStations = 25
            static let topStations = 12
        }

        private var interfaceController: CPInterfaceController?
        private var listTemplate: CPListTemplate?
        private var topStationsTask: Task<Void, Never>?
        private var libraryObservationTask: Task<Void, Never>?
        private var topStationsState: TopStationsState = .loading
        private let nowPlayingTemplate = CPNowPlayingTemplate.shared

        func templateApplicationScene(
            _: CPTemplateApplicationScene,
            didConnect interfaceController: CPInterfaceController,
            to _: CPWindow,
        ) {
            self.interfaceController = interfaceController

            let services = AppDependencies.bootstrap()
            let template = CPListTemplate(
                title: "ShoutKit",
                sections: sections(topStations: .loading, services: services),
            )
            topStationsState = .loading
            listTemplate = template
            interfaceController.setRootTemplate(template, animated: false, completion: nil)
            observeLibraryChanges(using: services)
            loadTopStations(using: services)
        }

        func templateApplicationScene(
            _: CPTemplateApplicationScene,
            didDisconnect _: CPInterfaceController,
            from _: CPWindow,
        ) {
            topStationsTask?.cancel()
            libraryObservationTask?.cancel()
            topStationsTask = nil
            libraryObservationTask = nil
            topStationsState = .loading
            listTemplate = nil
            self.interfaceController = nil
        }

        /// Top-station discovery as CarPlay renders it: distinct placeholder rows
        /// for in-flight and failed loads so a directory outage never masquerades
        /// as the user having no stations at all.
        private enum TopStationsState {
            case loading
            case loaded([Station])
            case unavailable
        }

        private func loadTopStations(using services: AppServices) {
            topStationsTask?.cancel()
            topStationsTask = Task { [weak self] in
                guard let self else { return }

                let topStations: TopStationsState
                do {
                    topStations = try await .loaded(services.directory.topStations(limit: Limits.topStations))
                } catch {
                    guard !Task.isCancelled else { return }
                    topStations = .unavailable
                }

                guard !Task.isCancelled else { return }
                self.topStationsState = topStations
                self.refreshSections(using: services)
            }
        }

        private func observeLibraryChanges(using services: AppServices) {
            libraryObservationTask?.cancel()
            libraryObservationTask = Task { [weak self] in
                let changes = Observations {
                    (
                        services.libraryStore.favoriteIDs,
                        services.playbackController.currentStation?.id,
                    )
                }

                for await _ in changes {
                    guard let self, Task.isCancelled == false else { return }
                    self.refreshSections(using: services)
                }
            }
        }

        private func refreshSections(using services: AppServices) {
            listTemplate?.updateSections(sections(topStations: topStationsState, services: services))
        }

        private func sections(topStations: TopStationsState, services: AppServices) -> [CPListSection] {
            let libraryStations = services.libraryStore.rankedStations(limit: Limits.libraryStations)
            let libraryStationIDs = Set(libraryStations.map(\.id))

            var sections: [CPListSection] = []
            if libraryStations.isEmpty == false {
                sections.append(
                    CPListSection(
                        items: libraryStations.map { stationItem(for: $0, services: services) },
                        header: "Your Stations",
                        sectionIndexTitle: nil,
                    ),
                )
            }

            let topSectionItems = topStationItems(
                for: topStations,
                excluding: libraryStationIDs,
                services: services,
            )

            if topSectionItems.isEmpty == false {
                sections.append(
                    CPListSection(
                        items: topSectionItems,
                        header: "Top Stations",
                        sectionIndexTitle: nil,
                    ),
                )
            }

            if sections.isEmpty {
                sections.append(
                    CPListSection(
                        items: [
                            CPListItem(
                                text: "No Stations Yet",
                                detailText: "Open ShoutKit on iPhone to start listening or add favorites.",
                            ),
                        ],
                        header: nil,
                        sectionIndexTitle: nil,
                    ),
                )
            }

            return sections
        }

        private func topStationItems(
            for topStations: TopStationsState,
            excluding libraryStationIDs: Set<Station.ID>,
            services: AppServices,
        ) -> [CPListItem] {
            switch topStations {
            case let .loaded(stations):
                stations
                    .filter { libraryStationIDs.contains($0.id) == false }
                    .map { stationItem(for: $0, services: services) }
            case .loading:
                [CPListItem(text: "Loading Top Stations…", detailText: nil)]
            case .unavailable:
                [
                    CPListItem(
                        text: "Top Stations Unavailable",
                        detailText: "Couldn't reach the station directory. Check the connection and try again.",
                    ),
                ]
            }
        }

        private func stationItem(for station: Station, services: AppServices) -> CPListItem {
            let item = CPListItem(text: station.name, detailText: station.displayGenre)
            item.handler = { [weak self] _, completion in
                guard let self else {
                    completion()
                    return
                }

                let playback = services.playbackController
                if playback.currentStation?.id == station.id {
                    switch playback.phase(for: station) {
                    case .paused, .failed:
                        playback.resume()
                    case .idle, .loading, .playing:
                        break
                    }
                } else {
                    playback.play(station, trigger: .carPlay)
                }

                self.interfaceController?.presentTemplate(self.nowPlayingTemplate, animated: true, completion: nil)
                completion()
            }
            return item
        }
    }
#endif
