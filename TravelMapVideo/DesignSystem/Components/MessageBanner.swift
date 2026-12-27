import SwiftUI

/// A short message from the renderer (a hint, a result or a problem), with an optional action such as Undo.
struct MessageBanner: View {
    let text: String
    var systemImage = "info.circle.fill"
    var actionTitle: String?
    var action: (() -> Void)?
    var onClose: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: systemImage).foregroundStyle(AppColors.accent).accessibilityHidden(true)
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action).font(.subheadline.weight(.semibold)).frame(minHeight: Spacing.touch)
            }
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).frame(width: Spacing.touch, height: Spacing.touch)
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.vertical, Spacing.xxs)
        .frame(minHeight: Spacing.touch + Spacing.xs)
        .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppColors.separator.opacity(0.6), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }
}
