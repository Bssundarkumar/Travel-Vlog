import SwiftUI

/// Choose Road Trip, Hike or Bike Ride, start, and watch the distance, time and climb. Stopping sends the journey to
/// the iPhone.
struct WatchRecordView: View {
    @State private var on = false
    @State private var points = 0
    @State private var km = 0.0
    @State private var up = 0.0
    @State private var since: Double = 0
    @State private var lastAt: Double = 0
    @State private var kind = "road"
    @State private var allowed = true
    @State private var clock = Date()
    @State private var confirmStop = false
    @AppStorage("recordingKindChoice") private var choice = "road"
    private let link = PhoneLink.shared

    private struct Kind { let id, name, icon: String }
    private static let kinds = [Kind(id: "road", name: "Road Trip", icon: "car.fill"),
                                Kind(id: "hike", name: "Hike", icon: "figure.hiking"),
                                Kind(id: "bike", name: "Bike Ride", icon: "bicycle")]
    private static let coral = Color(red: 1, green: 0.255, blue: 0.424) // AppColors.coral (dark) on the iPhone

    private var miles: Bool { Locale.current.measurementSystem == .us }

    var body: some View {
        NavigationStack {
            Group { if on { recording } else { start } }
                .navigationTitle("Travel Vlog")
        }
        .task {
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var start: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Self.kinds, id: \.id) { k in
                    Button { Task { await begin(k.id) } } label: {
                        Label(k.name, systemImage: k.icon).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tint(k.id == choice ? Self.coral : nil)
                }
                if !allowed {
                    Text("Location is off for Travel Vlog. Turn it on in Settings on your watch.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                sending
            }
        }
    }

    @ViewBuilder private var sending: some View {
        if let problem = link.problem {
            Text(problem).font(.footnote).foregroundStyle(.secondary)
            Button("Send Again") { link.retry() }
        } else if link.waiting > 0 {
            Label(link.waiting == 1 ? "Sending your journey to iPhone" : "Sending \(link.waiting) journeys to iPhone",
                  systemImage: "iphone.and.arrow.forward")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Send Again") { link.retry() }
        } else if points > 1 {
            Label("Sent. Open Travel Vlog on your iPhone to make the trip.", systemImage: "checkmark.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var recording: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Label(Self.kinds.first { $0.id == kind }?.name ?? "Journey", systemImage: "record.circle.fill")
                    .foregroundStyle(Self.coral)
                    .font(.headline)
                Text(distance).font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                Text(elapsed).font(.system(.title3, design: .rounded)).monospacedDigit()
                    .accessibilityLabel("Time \(elapsed)")
                if kind != "road" || up >= 10 {
                    Label(climb, systemImage: "mountain.2").monospacedDigit()
                        .accessibilityLabel("Climbed \(climb)")
                }
                Button(role: .destructive) { confirmStop = true } label: {
                    Label("Stop", systemImage: "stop.circle.fill").frame(maxWidth: .infinity)
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog("Stop recording?", isPresented: $confirmStop) {
            Button("Stop and Send to iPhone") { finish() }
            Button("Keep Recording", role: .cancel) {}
        }
    }

    private var distance: String {
        miles ? String(format: "%.2f mi", km * 0.621371) : String(format: "%.2f km", km)
    }

    private var climb: String {
        miles ? "\(Int((up * 3.28084).rounded())) ft" : "\(Int(up.rounded())) m"
    }

    /// How long the recording has run (Recorder keeps local wall-clock seconds).
    private var elapsed: String {
        guard since > 0 else { return "0:00" }
        let local = clock.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: clock))
        let s = max(0, Int((on ? local : lastAt) - since))
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    private func refresh() {
        let s = Recorder.shared.status()
        on = s["on"] as? Bool ?? false
        points = s["points"] as? Int ?? 0
        km = s["km"] as? Double ?? 0
        up = s["up"] as? Double ?? 0
        since = s["since"] as? Double ?? 0
        lastAt = s["last"] as? Double ?? 0
        kind = s["kind"] as? String ?? "road"
        allowed = s["allowed"] as? Bool ?? true
        clock = Date()
    }

    private func begin(_ id: String) async {
        choice = id
        if !on && points > 0 { Recorder.shared.clear() }
        allowed = await Recorder.shared.start(kind: id)
        refresh()
    }

    private func finish() {
        Recorder.shared.stop()
        refresh()
        if points > 1 { link.send(Recorder.shared.file, kind: kind, started: since) }
    }
}
