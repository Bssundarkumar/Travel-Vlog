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
    @State private var up = 0.0
    @State private var kind = "road"
    @State private var clock = Date()
    @State private var lastAt: Double = 0
    /// The last choice of Road trip, Hike or Bike ride, offered again next time.
    @AppStorage("recordingKindChoice") private var choice = "road"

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
                    Text(on ? Self.recordingTitle[kind] ?? "Recording your journey" : "Record a Journey")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(on ? "You can lock your iPhone or use other apps. Travel Vlog keeps following your route."
                            : "Start when you set off on a road trip, a hike, a bike ride or a day in town. Travel Vlog follows your route, also in the background, and finds the places where you stayed.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if !on {
                    SwiftUI.Picker("What are you recording?", selection: $choice) {
                        ForEach(Self.kinds, id: \.id) { k in Label(k.name, systemImage: k.icon).tag(k.id) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityHint("Sets the vehicle, how closely the route is followed, and where places are found")
                    Text(Self.kinds.first { $0.id == choice }?.note ?? "")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }

                if on || points > 1 {
                    HStack(spacing: Spacing.s) {
                        StatTile(value: distance, label: "So far", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        StatTile(value: elapsed, label: "Time", systemImage: "clock", tint: AppColors.sunset)
                        if kind != "road" || up >= 10 {
                            StatTile(value: climb, label: "Climbed", systemImage: "mountain.2", tint: AppColors.accent)
                        }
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

    private struct Kind { let id, name, icon, note: String }
    private static let kinds = [
        Kind(id: "road", name: "Road Trip", icon: "car.fill",
             note: "By car, train, plane or on foot: the app works out how you travelled, and finds the places where you stayed."),
        Kind(id: "hike", name: "Hike", icon: "figure.hiking",
             note: "On foot, with detailed GPS for the trail's bends, your climb, and the summit or turnaround as a place."),
        Kind(id: "bike", name: "Bike Ride", icon: "bicycle",
             note: "By bicycle, with detailed GPS, your climb, and the far side of a loop as a place."),
    ]
    private static let recordingTitle = ["road": "Recording your journey", "hike": "Recording your hike", "bike": "Recording your ride"]

    private var distance: String {
        settings.unit == "mi" ? String(format: "%.1f mi", km * 0.621371) : String(format: "%.1f km", km)
    }

    private var climb: String {
        settings.unit == "mi" ? "\(Int((up * 3.28084).rounded())) ft" : "\(Int(up.rounded())) m"
    }

    /// How long the recording has run (Recorder keeps local wall-clock seconds).
    private var elapsed: String {
        guard since > 0 else { return "–" }
        let local = clock.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: clock))
        let s = max(0, Int((on ? local : lastAt) - since))
        return s < 3600 ? "\(s / 60) min" : String(format: "%d h %02d", s / 3600, s / 60 % 60)
    }

    private func refresh() {
        let s = Recorder.shared.status()
        on = s["on"] as? Bool ?? false
        points = s["points"] as? Int ?? 0
        km = s["km"] as? Double ?? 0
        since = s["since"] as? Double ?? 0
        allowed = s["allowed"] as? Bool ?? true
        up = s["up"] as? Double ?? 0
        kind = s["kind"] as? String ?? "road"
        lastAt = s["last"] as? Double ?? 0
        clock = Date()
    }

    private func start() async {
        problem = nil
        if !on && points > 0 { Recorder.shared.clear() }
        let ok = await Recorder.shared.start(kind: choice)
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
