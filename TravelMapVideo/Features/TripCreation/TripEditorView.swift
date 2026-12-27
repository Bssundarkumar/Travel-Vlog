import SwiftUI

/// Making or editing a trip, in five steps: Places, Transport, Photos, Review and Video. Each step can be opened
/// directly from the step bar. The trip is read from and written to TripStore; every change is also sent to the
/// renderer so the map preview follows along.
struct TripEditorView: View {
    let tripID: UUID
    @State private var step: EditorStep
    @Environment(TripStore.self) private var store
    @Environment(RenderEngine.self) private var engine
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(tripID: UUID, step: EditorStep) {
        self.tripID = tripID
        _step = State(initialValue: step)
    }

    private var doc: Binding<TripDoc> {
        Binding(get: { store.trip(tripID)?.doc ?? TripDoc() },
                set: { new in
                    store.update(tripID, new)
                    engine.push(new, for: tripID)
                })
    }

    var body: some View {
        Group {
            if store.trip(tripID) == nil {
                ContentUnavailableView("This trip was deleted", systemImage: "trash")
            } else {
                VStack(spacing: 0) {
                    StepBar(step: $step)
                        .disabled(engine.export.isRendering)
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(AppColors.background)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: Spacing.xs) {
                        notices
                        if step != .video { bottomBar }
                    }
                }
            }
        }
        .navigationTitle(doc.wrappedValue.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if engine.loadedTripID != tripID, let trip = store.trip(tripID) {
                Task { await engine.show(tripID, doc: trip.doc) }
            }
        }
        .onDisappear {
            if !router.isOpen(tripID) { store.discardIfEmpty(tripID) }
        }
        .onChange(of: step) { old, _ in
            if old == .video, engine.export == .finished { Task { await engine.discardVideo() } }
            if old == .review || old == .video { Task { await engine.pause() } }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .journey: JourneyStepView(doc: doc, tripID: tripID)
        case .transport: TransportStepView(doc: doc)
        case .photos: PhotosStepView(doc: doc)
        case .review: ReviewStepView(doc: doc.wrappedValue) { go($0) }
        case .video: VideoStepView(doc: doc, tripID: tripID)
        }
    }

    /// Hints, results and problems from the renderer, and the progress of a running job.
    @ViewBuilder
    private var notices: some View {
        VStack(spacing: Spacing.xs) {
            if let busy = engine.busyText {
                HStack(spacing: Spacing.xs) {
                    ProgressView()
                    Text(busy).font(.subheadline)
                }
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: Spacing.touch)
                .glassSurface(Capsule())
                .accessibilityElement(children: .combine)
            }
            if let toast = engine.toast {
                MessageBanner(text: toast.text, systemImage: "checkmark.circle.fill",
                              actionTitle: toast.canUndo ? "Undo" : nil,
                              action: {
                                  Task { await engine.undo() }
                                  engine.toast = nil
                              },
                              onClose: { engine.toast = nil })
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(6))
                        if engine.toast?.id == toast.id { engine.toast = nil }
                    }
            } else if let message = engine.message, step != .video || !engine.export.isRendering {
                MessageBanner(text: message, onClose: { engine.message = nil })
            }
        }
        .padding(.horizontal, Spacing.m)
        .animation(reduceMotion ? nil : .default, value: engine.toast)
    }

    private var bottomBar: some View {
        // Side by side normally; at accessibility text sizes Next sits above a full-width Back, so neither
        // label breaks in the middle of a word.
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        return layout {
            if large, let next = step.next { nextButton(next) }
            if let previous = step.previous {
                Button { go(previous) } label: {
                    Label("Back", systemImage: "chevron.left")
                        .frame(maxWidth: large ? .infinity : nil, minHeight: Spacing.touch)
                }
                .secondaryActionStyle()
                .accessibilityLabel("Back to \(previous.title)")
            }
            if !large, let next = step.next { nextButton(next) }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.xs)
        .legacyBarBackground()
    }

    private func nextButton(_ next: EditorStep) -> some View {
        Button { go(next) } label: {
            Text("Next: \(next.title)").frame(maxWidth: .infinity, minHeight: Spacing.touch)
        }
        .primaryActionStyle()
        .disabled(!canLeave(to: next))
    }

    private func canLeave(to next: EditorStep) -> Bool {
        switch next {
        case .journey, .transport, .photos: return true
        case .review: return doc.wrappedValue.placedStops.count >= 2
        case .video: return engine.state.ready
        }
    }

    private func go(_ next: EditorStep) {
        withAnimation(reduceMotion ? nil : .snappy) { step = next }
    }
}

/// The five steps, always visible and tappable. The current one is filled with the accent colour.
struct StepBar: View {
    @Binding var step: EditorStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.xs) {
                    ForEach(EditorStep.allCases) { s in
                        Button { step = s } label: {
                            Label(s.title, systemImage: s.systemImage)
                                .font(.subheadline.weight(s == step ? .semibold : .regular))
                                .padding(.horizontal, Spacing.s)
                                .frame(minHeight: Spacing.touch)
                                .foregroundStyle(s == step ? Color.white : Color.primary)
                                .background(s == step ? AppColors.accentFill : AppColors.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(s)
                        .accessibilityLabel("Step \(s.rawValue + 1) of \(EditorStep.allCases.count): \(s.title)")
                        .accessibilityAddTraits(s == step ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.xs)
            }
            .onChange(of: step) { _, new in
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(new, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(step, anchor: .center) }
        }
    }
}
