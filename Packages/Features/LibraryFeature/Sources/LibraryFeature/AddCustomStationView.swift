import Persistence
import RadioDirectory
import SwiftUI

/// A sheet that adds a station by its stream URL and saves it to Favorites.
///
/// A `.pls`, `.m3u`, `.xspf` or `.asx` link is read before saving, and refused
/// if it names no stream. An https playlist is saved as given (playback reads
/// it, and its entries may carry expiring tokens); an http one is saved as its
/// first stream, which Apple TV and Apple Watch can play. The station is a
/// normal favorite: it plays, reorders, syncs and deletes like any other.
struct AddCustomStationView: View {
    @Environment(\.libraryStore) private var library
    @Environment(\.dismiss) private var dismiss

    /// Stream URLs already saved as favorites, to refuse a duplicate.
    let existingStreamURLs: Set<String>
    /// Called after the station is saved, before the sheet dismisses.
    /// The name is the one stored on the favorite, including the host
    /// fallback when the listener left the name blank.
    let onAdded: (String) -> Void

    @State private var urlText = ""
    @State private var name = ""
    @State private var errorMessage: String?
    @State private var isResolving = false

    private var canAdd: Bool {
        isResolving == false && urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Stream URL", bundle: .module), text: $urlText)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                    TextField(String(localized: "Name (optional)", bundle: .module), text: $name)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(add)
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text(String(
                            localized: "Paste the address of a stream, or of a .pls, .m3u, .xspf or .asx playlist.",
                            bundle: .module,
                        ))
                    }
                }
            }
            .navigationTitle(String(localized: "Add Station", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module), role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isResolving {
                        ProgressView()
                    } else {
                        Button(String(localized: "Add", bundle: .module), action: add)
                            .disabled(canAdd == false)
                    }
                }
            }
            .onChange(of: urlText) { errorMessage = nil }
        }
    }

    private func add() {
        guard canAdd else { return }

        let enteredURL: URL
        do throws(CustomStation.InputError) {
            enteredURL = try CustomStation.streamURL(from: urlText)
        } catch {
            errorMessage = Self.message(for: error)
            return
        }

        isResolving = true
        Task {
            defer { isResolving = false }
            do throws(RadioDirectoryError) {
                let streamURL = try await CustomStation.resolveStreamURL(
                    for: enteredURL,
                    transport: URLSessionHTTPTransport.shared,
                )
                guard existingStreamURLs.contains(streamURL.absoluteString) == false else {
                    errorMessage = String(localized: "That station is already in your favorites.", bundle: .module)
                    return
                }
                let station = CustomStation.station(name: name, streamURL: streamURL)
                library?.addFavorite(station)
                onAdded(station.name)
                dismiss()
            } catch {
                errorMessage = Self.message(for: error)
            }
        }
    }

    private static func message(for error: CustomStation.InputError) -> String {
        switch error {
        case .empty, .invalidURL:
            String(localized: "That doesn't look like a web address.", bundle: .module)
        case .unsupportedScheme:
            String(localized: "Only http and https addresses can be played.", bundle: .module)
        }
    }

    private static func message(for error: RadioDirectoryError) -> String {
        if error == .emptyPlaylist {
            return String(localized: "That playlist doesn't name a stream.", bundle: .module)
        }
        return String(localized: "The playlist couldn't be loaded. Check the address and try again.", bundle: .module)
    }
}
