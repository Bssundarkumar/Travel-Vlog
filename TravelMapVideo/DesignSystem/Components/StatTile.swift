import SwiftUI

/// One number with its label, for the journey summary (distance, video length, places, photos).
struct StatTile: View {
    let value: String
    let label: String
    let systemImage: String
    var tint: Color = AppColors.accent

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Image(systemName: systemImage).font(.body.weight(.semibold)).foregroundStyle(tint).accessibilityHidden(true)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.detail).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.s)
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}
