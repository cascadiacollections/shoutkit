@testable import DesignSystem
import RadioDirectory
import SnapshotTesting
import SwiftUI
import Testing
import UIKit

/// Image snapshots of the station chrome that has regressed before: a poster
/// caption at AX3, a row in light and dark, and a wide wordmark.
///
/// `assertSnapshot` fails when the reference PNG is missing. In `.missing`
/// mode it writes the file and still records a failure, so the next run can
/// compare. `DesignSystemTests` runs in the iOS Simulator CI job, and a Linux
/// checkout cannot render those PNGs. On CI a missing reference is skipped,
/// which keeps the job green until the goldens are committed. Locally the
/// first run records with `.missing` and fails; the second run compares.
/// CI uses `record: .never` so a retry cannot pass by rewriting a PNG the
/// job then throws away. See DECISIONS.md, 2026-12-21.
@MainActor
@Suite(.serialized, .snapshots(record: .never))
struct StationChromeSnapshotTests {
    @Test func `station card wraps its caption at AX3`() throws {
        try assertChromeSnapshot(
            named: "ax3",
            scheme: .light,
            dynamicType: .accessibility3,
            // A cell as a grid proposes one: the width fixed, and more height
            // than the tile needs, with the tile at the top. Two other shapes
            // were tried. 280 pt was too short for the artwork and four lines
            // of AX3 text, so the picture was of a squeezed tile no screen
            // draws. `.sizeThatFits` asks the tile for its smallest size, and
            // artwork that takes its height from its width answers zero: the
            // golden was a caption with no tile over it.
            layout: .fixed(width: 180, height: 380),
        ) {
            StationCard(station: longNameStation, phase: .idle, onTap: {})
                .frame(width: 180)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    @Test func `station row in light mode`() throws {
        try assertChromeSnapshot(
            named: "light",
            scheme: .light,
            dynamicType: .large,
            layout: .sizeThatFits,
        ) {
            StationRow(station: longNameStation, phase: .idle, onTap: {})
                .frame(width: 375)
        }
    }

    @Test func `station row in dark mode`() throws {
        try assertChromeSnapshot(
            named: "dark",
            scheme: .dark,
            dynamicType: .large,
            layout: .sizeThatFits,
        ) {
            StationRow(station: longNameStation, phase: .idle, onTap: {})
                .frame(width: 375)
        }
    }

    @Test func `station artwork insets a wide wordmark`() throws {
        try assertChromeSnapshot(
            named: "wordmark",
            scheme: .light,
            dynamicType: .large,
            layout: .fixed(width: 160, height: 160),
        ) {
            StationArtworkView.showingForSnapshot(wideWordmark(), size: 160)
        }
    }
}

/// A long name and genre, the shape that ran out of room on an iPhone SE at AX3.
private let longNameStation = Station(
    id: "wxyz",
    name: "WXYZ 90.3 The Night — Brookdale Public Radio",
    genre: "Eclectic / Indie",
    listenerCount: 0,
)

private let isCI = ProcessInfo.processInfo.environment["CI"] == "true"

/// Draws the view and compares it with the PNG next to this file.
///
/// The reference path matches swift-snapshot-testing 1.19.7: a named snapshot
/// is `__Snapshots__/<file>/<sanitized test>.<sanitized name>.png`, and the
/// counter is not part of the name.
@MainActor
private func assertChromeSnapshot(
    named name: String,
    scheme: ColorScheme,
    dynamicType: DynamicTypeSize,
    layout: SwiftUISnapshotLayout,
    @ViewBuilder view: () -> some View,
    testName: String = #function,
    filePath: StaticString = #filePath,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    column: UInt = #column,
) throws {
    let reference = referenceURL(named: name, testName: testName, filePath: filePath)
    if isCI, FileManager.default.fileExists(atPath: reference.path) == false {
        // Swift Testing has no `Skip` type. `Test.cancel` is the runtime skip.
        try Test.cancel(
            """
            No golden PNG at \(reference.lastPathComponent). Record it on a Mac \
            with the iOS Simulator (DECISIONS.md, 2026-12-21).
            """,
        )
    }
    UIView.setAnimationsEnabled(false)
    assertSnapshot(
        of: view()
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, dynamicType)
            // `accessibilityReduceTransparency` and `accessibilityReduceMotion`
            // are read-only, so `.environment` cannot set them. Increase
            // Contrast is the public trait that sends `glassControlBackground`
            // down the material path. Nothing drawn here is glass today (the
            // row lost its glass play button); the trait stays so a control
            // that comes back cannot sample whatever is behind the snapshot.
            .transaction { $0.disablesAnimations = true }
            .tint(.shoutKitAccent),
        as: .image(
            precision: 1,
            // 98% is about what the eye treats as the same pixel. A strict
            // pixel match flakes on font rasterization between simulator builds.
            perceptualPrecision: 0.98,
            layout: layout,
            traits: traits(scheme: scheme, dynamicType: dynamicType),
        ),
        named: name,
        record: isCI ? .never : .missing,
        fileID: fileID,
        file: filePath,
        testName: testName,
        line: line,
        column: column,
    )
}

/// `displayScale` 2, not the simulator's. CI picks whichever iPhone is
/// installed, and a 3x device would record a different pixel size than a 2x one.
@MainActor
private func traits(scheme: ColorScheme, dynamicType: DynamicTypeSize) -> UITraitCollection {
    let category: UIContentSizeCategory = dynamicType == .accessibility3 ? .accessibilityExtraLarge : .large
    return UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light),
        UITraitCollection(preferredContentSizeCategory: category),
        UITraitCollection(displayScale: 2),
        UITraitCollection(accessibilityContrast: .high),
    ])
}

private func referenceURL(named name: String, testName: String, filePath: StaticString) -> URL {
    let fileURL = URL(fileURLWithPath: "\(filePath)")
    let directory = fileURL.deletingLastPathComponent()
        .appendingPathComponent("__Snapshots__")
        .appendingPathComponent(fileURL.deletingPathExtension().lastPathComponent)
    return directory.appendingPathComponent("\(sanitize(testName)).\(sanitize(name)).png")
}

/// Same rule as `sanitizePathComponent` in swift-snapshot-testing 1.19.7.
private func sanitize(_ string: String) -> String {
    string
        .replacingOccurrences(of: "\\W+", with: "-", options: .regularExpression)
        .replacingOccurrences(of: "^-|-$", with: "", options: .regularExpression)
}

/// A 5:1 wordmark. `StationArtworkView` insets anything past 1.35:1 so the
/// name is not cropped to the middle of the tile.
@MainActor
private func wideWordmark() -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let size = CGSize(width: 400, height: 80)
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        UIColor.black.setFill()
        context.fill(CGRect(x: 20, y: 28, width: 360, height: 24))
    }
}
