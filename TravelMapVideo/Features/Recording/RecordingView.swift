import SwiftUI
import UIKit

/// Record a Journey: the existing background GPS recording (Recorder), with native controls. Stopping turns the
/// route into a trip: a place where you started, finished and stayed a while, and journeys that follow the recorded line.
/// Hikes, bike loops and days in town work too (see fromTrack in web/app.js).
struct RecordingView: View {
    @Environment(TripStore.self) private var store
    @Environment(RenderEngine.self) private var engine
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @State private var on = false
    @State private var points = 0
    @State private var km = 0.0
    @State private var since: Double = 0
    @State private var allowed = true
    @State private var working = false
    @State private var problem: String?
    @State private var confirmDiscard = false
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                Image(systemName: on ? "record.circle.fill" : "record.circle")
                    .font(.system(size: 64))
                    .foregroundStyle(AppColors.coral)
                    .scaleEffect(on && pulse && !reduceMotion ? 1.08 : 1)
                    .animation(on && !reduceMotion ? .easeInOut(duration: 1.2).repeatForever(autoreverses: true) : nil, value: pulse)
                    .padding(.top, Spacing.xl)
                    .accessibilityHidden(true)

                VStack(spacing: Spacing.xs) {
                    Text(on ? "Recording your journey" : "Record a Journey")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(on ? "You can lock your iPhone or use other apps. Travel Vlog keeps following your route."
                            : "Start when you set off on a road trip, a hike, a bike ride or a day in town. Travel Vlog follows your route, also in the background, and finds the places where you stayed.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if on || points > 1 {
                    HStack(spacing: Spacing.s) {
                        StatTile(value: String(format: "%.1f km", km), label: "So far", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        StatTile(value: startTime, label: "Started", systemImage: "clock", tint: AppColors.sunset)
                    }
                }

                if !allowed {
                    MessageBanner(text: "Location is off for Travel Vlog. Turn it on in Settings to record a journey.",
                                  systemImage: "location.slash.fill", actionTitle: "Open Settings",
                                  action: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } })
                }
                if let problem { MessageBanner(text: problem, systemImage: "exclamationmark.triangle.fill") }
                if working {
                    VStack(spacing: Spacing.xs) {
                        ProgressView()
                        Text("Finding the places where you stayed…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                VStack(spacing: Spacing.s) {
                    if on {
                        Button { Task { await stopAndBuild() } } label: {
                            Label("Stop and Make My Trip", systemImage: "stop.circle.fill").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                        }
                        .primaryActionStyle()
                    } else {
                        Button { Task { await start() } } label: {
                            Label(points > 1 ? "Record a New Journey" : "Start Recording", systemImage: "record.circle")
                                .frame(maxWidth: .infinity, minHeight: Spacing.touch)
                        }
                        .primaryActionStyle()
                        if points > 1 {
                            Button { Task { await build() } } label: {
                                Label("Make a Trip from This Recording", systemImage: "map").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                            }
                            .secondaryActionStyle()
                        }
                    }
                    if on || points > 0 {
                        Button("Discard Recording", role: .destructive) { confirmDiscard = true }
                            .frame(minHeight: Spacing.touch)
                    }
                }
                .disabled(working)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.xl)
        }
        .background(AppColors.background)
        .navigationTitle("Record")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Discard this recording?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Recording", role: .destructive) {
                Recorder.shared.clear()
                refresh()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The recorded route is deleted. Trips you already made stay.")
        }
        .task {
            pulse = true
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var startTime: String {
        guard since > 0 else { return "–" }
        // Recorder keeps local wall-clock seconds, so show them as UTC to get the same clock time back.
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: Date(timeIntervalSince1970: since))
    }

    private func refresh() {
        let s = Recorder.shared.status()
        on = s["on"] as? Bool ?? false
        points = s["points"] as? Int ?? 0
        km = s["km"] as? Double ?? 0
        since = s["since"] as? Double ?? 0
        allowed = s["allowed"] as? Bool ?? true
    }

    private func start() async {
        problem = nil
        if !on && points > 0 { Recorder.shared.clear() }
        let ok = await Recorder.shared.start()
        if !ok { allowed = false }
        refresh()
    }

    private func stopAndBuild() async {
        Recorder.shared.stop()
        refresh()
        await build()
    }

    private func build() async {
        working = true
        problem = nil
        let trip = store.create(.blank(unit: settings.unit, shape: settings.shape))
        await engine.show(trip.id, doc: trip.doc)
        let result = await engine.buildFromRecording()
        working = false
        if result.built {
            router.replaceTop(with: .editor(trip.id, .review))
        } else {
            store.delete(trip.id)
            problem = result.message.isEmpty ? "The trip couldn't be made from this recording." : result.message
        }
    }
}
