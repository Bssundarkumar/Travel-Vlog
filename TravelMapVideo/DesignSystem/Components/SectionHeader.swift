import SwiftUI

/// A section title with an optional trailing action, such as "Your Trips" and "See All".
struct SectionHeader<Trailing: View>: View {
    let title: String
    var systemImage: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(AppColors.accent).accessibilityHidden(true)
            }
            Text(title).font(.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.xs)
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String? = nil) {
        self.init(title: title, systemImage: systemImage) { EmptyView() }
    }
}
