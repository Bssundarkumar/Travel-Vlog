import SwiftUI

/// Shown while the MP4 is drawn and encoded. The percentage is the renderer's real frame count; nothing is estimated
/// here. The stage text is the renderer's own ("About 2 min left. Keep this screen open.").
struct ExportProgressPanel: View {
    let progress: Double
    let stage: String
    let cancel: () -> Void

    private var percent: Int { Int((progress * 100).rounded(.down)) }

    var body: some View {
        VStack(spacing: Spacing.s) {
            Text("Making your video").font(.headline).accessibilityAddTraits(.isHeader)
            Text("\(percent)%")
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .accessibilityLabel("\(percent) percent done")
            ProgressView(value: progress)
                .tint(AppColors.accent)
                .accessibilityHidden(true)
            Text(stage.isEmpty ? "Keep Travel Vlog open until it's finished." : stage)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(role: .cancel, action: cancel) {
                Text("Cancel").frame(minWidth: 120, minHeight: Spacing.touch)
            }
            .secondaryActionStyle()
            .accessibilityHint("Stops making the video")
        }
        .padding(Spacing.l)
        .frame(maxWidth: 420)
        .glassSurface(RoundedRectangle(cornerRadius: 28, style: .continuous))
        // Children stay separate, so VoiceOver can reach Cancel (a label on the group hid it).
        .accessibilityElement(children: .contain)
    }
}
