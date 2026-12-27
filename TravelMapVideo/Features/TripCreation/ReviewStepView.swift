import SwiftUI

/// Step 4: the animated map preview above a summary and the journey's timeline. The map itself can be edited:
/// drag a pin to move a place, tap a route to change the vehicle.
struct ReviewStepView: View {
    let doc: TripDoc
    let go: (EditorStep) -> Void
    @Environment(RenderEngine.self) private var engine

    var body: some View {
        VStack(spacing: 0) {
            PreviewStage(height: 0.42)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if !engine.state.ready {
                        MessageBanner(text: engine.state.sum.isEmpty ? "Working out your route…" : engine.state.sum,
                                      systemImage: "map")
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.s), GridItem(.flexible())], spacing: Spacing.s) {
                        StatTile(value: engine.state.km.isEmpty ? "–" : engine.state.km, label: "Distance",
                                 systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        StatTile(value: engine.state.ready ? TripFormat.duration(engine.state.dur) : "–", label: "Video length",
                                 systemImage: "play.rectangle", tint: AppColors.coral)
                        StatTile(value: "\(doc.destinationCount)", label: "Places", systemImage: "mappin.and.ellipse", tint: AppColors.teal)
                        StatTile(value: "\(doc.photoCount)", label: "Photos", systemImage: "photo", tint: AppColors.sunset)
                    }
                    timeline
                    VStack(spacing: Spacing.s) {
                        editButton("Edit Places", systemImage: "mappin.and.ellipse", step: .journey)
                        editButton("Change Transport", systemImage: "car.fill", step: .transport)
                        editButton("Manage Photos", systemImage: "photo.on.rectangle", step: .photos)
                    }
                    Text("Tip: drag a pin on the map to move a place, or tap a route to change the vehicle.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(Spacing.m)
            }
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Journey")
                .padding(.bottom, Spacing.s)
            ForEach(Array(doc.stops.indices), id: \.self) { i in
                let stop = doc.stops[i], info = engine.state.stops[safe: i]
                HStack(alignment: .top, spacing: Spacing.s) {
                    VStack(spacing: 0) {
                        Circle()
                            .strokeBorder(AppColors.accent, lineWidth: doc.isPassThrough(i) ? 2 : 4)
                            .frame(width: 16, height: 16)
                            .padding(.top, 3)
                        if i < doc.stops.count - 1 {
                            Rectangle().fill(AppColors.separator).frame(width: 2).frame(maxHeight: .infinity)
                        }
                    }
                    .frame(width: 20)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(stop.name.isEmpty ? "Place not chosen" : stop.name).font(.body.weight(.semibold))
                        if let info, !info.sub.isEmpty { Text(info.sub).font(.footnote).foregroundStyle(.secondary) }
                        if let info, let day = TripFormat.localDay(fromISO: info.date), !doc.isPassThrough(i) {
                            Text(day.formatted(date: .complete, time: .omitted)).font(.footnote).foregroundStyle(.secondary)
                        }
                        if !stop.photos.isEmpty {
                            Label(TripFormat.photos(stop.photos.count), systemImage: "photo").font(.footnote).foregroundStyle(.secondary)
                        }
                        if i < doc.stops.count - 1, !doc.isPassThrough(i) {
                            let mode = TravelMode(name: doc.modes[safe: i] ?? "car")
                            let km = engine.state.legs[safe: i]?.km ?? ""
                            Label(km.isEmpty ? mode.title : "\(mode.title), \(km)", systemImage: mode.systemImage)
                                .font(.subheadline)
                                .foregroundStyle(AppColors.accent)
                                .padding(.vertical, Spacing.xs)
                        }
                    }
                    .padding(.bottom, Spacing.s)
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func editButton(_ title: String, systemImage: String, step: EditorStep) -> some View {
        Button { go(step) } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: Spacing.touch)
            .padding(.horizontal, Spacing.m)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
    }
}

/// The renderer's surface with a glass play bar just below it. `height` is the share of the screen it takes.
/// The bar sits under the map, not over it: glass cannot sample the web view's WebGL layer (it showed a grey box)
/// and it hid the video's bottom captions.
struct PreviewStage: View {
    var height: CGFloat
    var showsControls = true
    @Environment(RenderEngine.self) private var engine

    var body: some View {
        VStack(spacing: Spacing.xs) {
            EngineSurface()
                .accessibilityLabel("Animated map of your trip")
                .accessibilityAddTraits(.isImage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if showsControls && engine.state.ready && engine.export == .idle {
                PlaybackBar().padding(.horizontal, Spacing.m)
            }
        }
        .padding(.bottom, Spacing.xs)
        .containerRelativeFrame(.vertical) { length, _ in length * height }
        .frame(maxWidth: .infinity)
    }
}

/// Play or pause, the position in the preview, and its time, on glass that floats over the map.
struct PlaybackBar: View {
    @Environment(RenderEngine.self) private var engine
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scrub: Double?

    var body: some View {
        let p = engine.playback
        // The page's state has the current trip's length; the playback event can still carry the previous trip's
        // until the next tick, and max() kept that stale, longer time (0:23 shown for a 0:15 video).
        let duration = engine.state.dur > 0 ? engine.state.dur : p.duration
        // At accessibility text sizes the time moves under the slider, so the slider keeps a usable width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
        GlassGroup {
            layout {
                HStack(spacing: Spacing.s) {
                    Button {
                        Task {
                            if p.playing { await engine.pause() } else { await engine.play() }
                        }
                    } label: {
                        Image(systemName: p.playing ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: Spacing.touch, height: Spacing.touch)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.playing ? "Pause preview" : "Play preview")

                    Slider(value: Binding(get: { scrub ?? p.now }, set: { v in
                        scrub = v
                        Task { await engine.seek(to: v) }
                    }), in: 0...max(0.1, duration), onEditingChanged: { editing in
                        if !editing { scrub = nil }
                    })
                    .disabled(duration <= 0)
                    .accessibilityLabel("Position in the preview")
                    .accessibilityValue("\(TripFormat.spokenDuration(scrub ?? p.now)) of \(TripFormat.spokenDuration(duration))")
                }

                Text("\(TripFormat.duration(scrub ?? p.now)) / \(TripFormat.duration(duration))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .lineLimit(1)
                    .padding(.trailing, typeSize.isAccessibilitySize ? Spacing.s : 0)
            }
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .glassSurface(typeSize.isAccessibilitySize ? AnyShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                                                       : AnyShape(Capsule()))
        }
    }
}
