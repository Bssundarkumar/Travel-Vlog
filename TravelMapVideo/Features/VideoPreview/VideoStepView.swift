import PhotosUI
import SwiftUI
import UIKit

/// Step 5: preview, choose the shape (and, if wanted, the look), make the MP4, then save or share it.
struct VideoStepView: View {
    @Binding var doc: TripDoc
    let tripID: UUID
    @Environment(RenderEngine.self) private var engine
    @Environment(AppSettings.self) private var settings
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var showOptions = false
    @State private var working = false

    var body: some View {
        VStack(spacing: 0) {
            PreviewStage(height: 0.5, showsControls: !engine.export.isRendering && engine.export != .finished)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    switch engine.export {
                    case .finished: finished
                    case .rendering(let progress, let stage):
                        // Below the preview, not over it: glass cannot sample the web view and showed a grey box.
                        ExportProgressPanel(progress: progress, stage: stage) {
                            Task { await engine.cancelVideo() }
                        }
                        renderingNote
                    case .failed(let text): failed(text); setup
                    case .idle: setup
                    }
                }
                .padding(Spacing.m)
            }
        }
        .onDisappear {
            if engine.export.isRendering { Task { await engine.cancelVideo() } }
        }
        // Once the route is worked out (and again when it changes), the video's close-up map starts loading.
        .task(id: engine.state.ready ? engine.state.dur : -1) {
            guard engine.state.ready, engine.export == .idle else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await engine.prefetchVideoMap() }
        }
    }

    // MARK: - Before making

    @ViewBuilder
    private var setup: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Video shape").font(.headline)
            SwiftUI.Picker("Video shape", selection: $doc.shape) {
                Text("Tall").tag("tall")
                Text("Square").tag("square")
                Text("Landscape").tag("wide")
            }
            .pickerStyle(.segmented)
            Text(shapeNote).font(.footnote).foregroundStyle(.secondary)
        }

        yourPhoto

        DisclosureGroup(isExpanded: $showOptions) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                TextField("Title on the video", text: $doc.title, prompt: Text("Title on the video"))
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: Spacing.touch)
                optionPicker("Look", selection: $doc.style,
                             options: [("classic", "Classic"), ("cinematic", "Cinematic"), ("postcard", "Retro postcard"), ("minimal", "Minimal")])
                optionPicker("Pace", selection: $doc.pace, options: [("quick", "Quick"), ("normal", "Normal"), ("slow", "Relaxed")])
                optionPicker("Distances", selection: $doc.unit, options: [("km", "Kilometres"), ("mi", "Miles")])
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Route colour").font(.subheadline.weight(.semibold))
                    HStack(spacing: Spacing.s) {
                        ForEach(Self.colors, id: \.0) { hex, name in
                            Button { doc.color = hex } label: {
                                Circle()
                                    .fill(Color(css: hex) ?? .red)
                                    .frame(width: 32, height: 32)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: doc.color == hex ? 3 : 0).padding(-5))
                                    .frame(width: Spacing.touch, height: Spacing.touch)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(name)
                            .accessibilityAddTraits(doc.color == hex ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.top, Spacing.s)
        } label: {
            Label("More options", systemImage: "slider.horizontal.3").font(.headline)
        }

        VStack(alignment: .leading, spacing: Spacing.xs) {
            Button {
                Task { await engine.makeVideo() }
            } label: {
                Label("Create Video", systemImage: "film").frame(maxWidth: .infinity, minHeight: Spacing.touch)
            }
            .primaryActionStyle()
            .disabled(!engine.state.ready || engine.export.isRendering)
            Text(engine.state.ready
                 ? "About \(TripFormat.spokenDuration(engine.state.dur)) long, \(resolution), 30 frames per second."
                 : (engine.state.sum.isEmpty ? "Working out your route…" : engine.state.sum))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Optional: the traveller's own photo above the vehicle, off until they turn it on for this trip.
    @ViewBuilder
    private var yourPhoto: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if settings.profilePhoto != nil {
                Toggle("Show your photo above the vehicle", isOn: $doc.face)
                    .font(.headline)
                    .frame(minHeight: Spacing.touch)
            } else {
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label("Add your photo above the vehicle", systemImage: "person.crop.circle.badge.plus")
                        .frame(minHeight: Spacing.touch)
                }
                .font(.headline)
            }
            Text("Optional. Change or remove the photo in Settings.").font(.footnote).foregroundStyle(.secondary)
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                defer { pickedPhoto = nil }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = await Task.detached(operation: { AppSettings.profileJPEG(from: data) }).value else { return }
                settings.profilePhoto = jpeg
                doc.face = true
            }
        }
    }

    private var renderingNote: some View {
        Label("Keep Travel Vlog open and your iPhone unlocked until the video is finished. The screen stays on by itself.",
              systemImage: "iphone")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private func failed(_ text: String) -> some View {
        MessageBanner(text: text, systemImage: "exclamationmark.triangle.fill", actionTitle: "Try Again",
                      action: { Task { await engine.makeVideo() } })
    }

    // MARK: - After making

    @ViewBuilder
    private var finished: some View {
        Label("Your video is ready", systemImage: "checkmark.circle.fill")
            .font(.title3.weight(.semibold))
            .foregroundStyle(AppColors.teal)
            .accessibilityAddTraits(.isHeader)
        VStack(spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Button { run { _ = await engine.saveVideo() } } label: {
                    Label("Save to Photos", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .primaryActionStyle()
                Button { run { _ = await engine.shareVideo() } } label: {
                    Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .secondaryActionStyle()
            }
            HStack(spacing: Spacing.s) {
                Button { run {
                    let text = await engine.journeyList()
                    UIPasteboard.general.string = text
                    engine.toast = EngineToast(text: "Journey list copied", canUndo: false)
                } } label: {
                    Label("Copy Journey List", systemImage: "doc.on.doc").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .secondaryActionStyle()
                Button { Task { await engine.discardVideo() } } label: {
                    Label("Back to Editing", systemImage: "pencil").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .secondaryActionStyle()
            }
        }
        .disabled(working)
        Text("The video plays above. Add music in Instagram, TikTok or your video editor.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func run(_ job: @MainActor @escaping () async -> Void) {
        working = true
        Task {
            await job()
            working = false
        }
    }

    // MARK: -

    private static let colors: [(String, String)] = [("#ff4b2e", "Coral"), ("#ffc21a", "Yellow"), ("#19b8e6", "Sky blue"),
                                                     ("#e0338a", "Pink"), ("#7bd12e", "Lime")]

    private var shapeNote: String {
        switch doc.shape {
        case "square": return "Square suits feeds on Instagram and Facebook."
        case "wide": return "Landscape suits YouTube and TVs."
        default: return "Tall suits Reels, TikTok, Shorts and Stories."
        }
    }

    private var resolution: String {
        switch doc.shape {
        case "square": return "1080 × 1080"
        case "wide": return "1920 × 1080"
        default: return "1080 × 1920"
        }
    }

    private func optionPicker(_ title: String, selection: Binding<String>, options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title).font(.subheadline.weight(.semibold))
            SwiftUI.Picker(title, selection: selection) {
                ForEach(options, id: \.0) { value, label in Text(label).tag(value) }
            }
            .pickerStyle(.menu)
            .frame(minHeight: Spacing.touch)
        }
    }
}
