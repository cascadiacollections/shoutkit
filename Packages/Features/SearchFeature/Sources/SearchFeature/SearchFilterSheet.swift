import RadioDirectory
import SwiftUI

/// Bitrate, tag and country filters for the current search. Edits apply as
/// they are made: the bindings write straight into the view model, which
/// reruns the query.
struct SearchFilterSheet: View {
    @Binding var filters: StationSearchFilters
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    private let bitrateOptions: [Int] = [64, 96, 128, 160, 192, 256, 320]

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Bitrate", bundle: .module)) {
                    Picker(
                        String(localized: "Minimum Bitrate", bundle: .module),
                        selection: minimumBitrateBinding,
                    ) {
                        Text(String(localized: "Any", bundle: .module)).tag(Int?.none)
                        ForEach(bitrateOptions, id: \.self) { bitrate in
                            Text("\(bitrate) kbps").tag(Optional(bitrate))
                        }
                    }

                    Picker(
                        String(localized: "Maximum Bitrate", bundle: .module),
                        selection: maximumBitrateBinding,
                    ) {
                        Text(String(localized: "Any", bundle: .module)).tag(Int?.none)
                        ForEach(bitrateOptions, id: \.self) { bitrate in
                            Text("\(bitrate) kbps").tag(Optional(bitrate))
                        }
                    }
                }

                Section {
                    TextField(String(localized: "Tag", bundle: .module), text: tagBinding)
                    TextField(
                        String(localized: "Country Code", bundle: .module),
                        text: countryCodeBinding,
                    )
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                }
            }
            .navigationTitle(String(localized: "Search Filters", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if filters.normalized.isActive {
                        Button(String(localized: "Clear Filters", bundle: .module)) {
                            onClear()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Done", bundle: .module)) {
                        dismiss()
                    }
                }
            }
        }
    }

    private var minimumBitrateBinding: Binding<Int?> {
        Binding(
            get: { filters.bitrateMin },
            set: { filters.bitrateMin = $0 },
        )
    }

    private var maximumBitrateBinding: Binding<Int?> {
        Binding(
            get: { filters.bitrateMax },
            set: { filters.bitrateMax = $0 },
        )
    }

    private var tagBinding: Binding<String> {
        Binding(
            get: { filters.tag ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                filters.tag = trimmed.isEmpty ? nil : newValue
            },
        )
    }

    private var countryCodeBinding: Binding<String> {
        Binding(
            get: { filters.countryCode ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                filters.countryCode = trimmed.isEmpty ? nil : newValue
            },
        )
    }
}
