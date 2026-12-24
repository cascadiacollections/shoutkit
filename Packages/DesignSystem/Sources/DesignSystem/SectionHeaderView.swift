import SwiftUI

/// A discovery section header: a bold title with an optional trailing action.
public struct SectionHeaderView: View {
    private let title: String
    private let subtitle: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        _ title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
    ) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.shoutKitSectionTitle)
                    .foregroundStyle(.primary)
                    // Stops growing at the first accessibility size. The
                    // navigation bar's title stops about there too, and a
                    // section title that kept going was larger than the
                    // title of the screen it sits on (43 pt under 37 at AX3).
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)

                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    SectionHeaderView("Popular Stations", subtitle: "Trending now", actionTitle: "See All", action: {})
        .padding()
        .tint(.shoutKitAccent)
}
