import SwiftUI

/// In-app license display — good FOSS citizenship: the licenses ship with the
/// binary, not just the repo.
struct LicensesView: View {
    var body: some View {
        List {
            Section {
                NavigationLink("ShoutKit App — GPL-3.0") {
                    LicenseTextView(title: "GPL-3.0", resource: "gpl-3.0")
                }
                NavigationLink("Reusable Packages — MIT") {
                    LicenseTextView(title: "MIT", resource: "mit")
                }
            } footer: {
                Text("""
                The app and its feature packages are GPL-3.0; the reusable \
                RadioDirectory, Playback, Persistence, and DesignSystem packages are MIT. \
                The ShoutKit name and icon are trademarks and not covered by these licenses.
                """)
            }

            Section {
                NavigationLink("Nuke — MIT") {
                    LicenseTextView(title: "MIT", resource: "nuke-mit")
                }
                NavigationLink("Pow — MIT") {
                    LicenseTextView(title: "MIT", resource: "pow-mit")
                }
                NavigationLink("SwiftUIShaders — MIT") {
                    LicenseTextView(title: "MIT", resource: "swiftuishaders-mit")
                }
                NavigationLink("Vortex — MIT") {
                    LicenseTextView(title: "MIT", resource: "vortex-mit")
                }
                NavigationLink("PopupView — MIT") {
                    LicenseTextView(title: "MIT", resource: "popupview-mit")
                }
                NavigationLink("Factory — MIT") {
                    LicenseTextView(title: "MIT", resource: "factory-mit")
                }
                NavigationLink("AudioStreaming — MIT") {
                    LicenseTextView(title: "MIT", resource: "audiostreaming-mit")
                }
                NavigationLink("libogg — BSD") {
                    LicenseTextView(title: "BSD", resource: "ogg-bsd")
                }
                NavigationLink("libvorbis — BSD") {
                    LicenseTextView(title: "BSD", resource: "vorbis-bsd")
                }
                // Debug builds link Pulse (never Release — CI symbol-checks
                // that), so builds handed to testers still carry its notice.
                #if DEBUG
                    NavigationLink("Pulse (Debug builds only) — MIT") {
                        LicenseTextView(title: "MIT", resource: "pulse-mit")
                    }
                #endif
            } header: {
                Text("Third-Party")
            } footer: {
                Text("""
                Nuke (kean/Nuke), MIT — station logos and Now Playing artwork. \
                Pow (EmergeTools/Pow), MIT — brief glows when you add a favorite, \
                start a sleep timer, add a station by URL, or import favorites. \
                SwiftUIShaders (krispuckett/SwiftUIShaders), MIT — a gated aurora \
                on the Now Playing backdrop while a station is playing. \
                Vortex (twostraws/Vortex), MIT — a short sparkle when you add a \
                favorite, start a sleep timer, or save a station by URL. \
                PopupView (exyte/PopupView), MIT — brief toasts when you start a \
                sleep timer, save a station by URL, or import favorites. \
                Factory (hmlongco/Factory) and AudioStreaming (dimitris-c/AudioStreaming, \
                pinned from KevinTCoughlin/AudioStreaming until the open fixes are tagged), MIT. \
                AudioStreaming's bundled libogg/libvorbis (dimitris-c/AudioXCFrameworks), BSD. \
                Pulse (kean/Pulse), MIT — a debug-only network inspector, not included in \
                Release builds. \
                The full inventory lives in THIRD_PARTY_LICENSES.md in the repository.
                """)
            }
        }
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LicenseTextView: View {
    let title: String
    let resource: String

    var body: some View {
        ScrollView {
            Text(licenseText)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var licenseText: String {
        guard let url = Bundle.module.url(forResource: resource, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return String(localized: "License text unavailable — see the project repository.", bundle: .module)
        }
        return text
    }
}

#Preview {
    NavigationStack {
        LicensesView()
    }
}
