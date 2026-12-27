import SwiftUI

/// Step 1: the trip's name and its places, in order. A place is chosen in a search sheet; dates are optional.
struct JourneyStepView: View {
    @Binding var doc: TripDoc
    let tripID: UUID
    @Environment(RenderEngine.self) private var engine
    @State private var searching: StopRef?
    @State private var pendingDelete: StopRef?
    @State private var renaming: StopRef?
    @State private var renameText = ""

    struct StopRef: Identifiable, Equatable {
        let index: Int
        var id: Int { index }
    }

    var body: some View {
        List {
            Section {
                TextField("Trip name", text: $doc.title, prompt: Text("For example, Summer in Italy"))
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .frame(minHeight: Spacing.touch)
            } header: {
                Text("Trip name")
            } footer: {
                Text("Shown as the title of your video.")
            }

            Section {
                ForEach(doc.stops.indices, id: \.self) { i in
                    StopRow(stop: doc.stops[i], info: engine.state.stops[safe: i], role: role(i),
                            isPassThrough: doc.isPassThrough(i), isFirst: i == 0, isLast: i == doc.stops.count - 1,
                            canRemove: doc.stops.count > 2,
                            day: dayBinding(i),
                            onSearch: { searching = StopRef(index: i) },
                            onAction: { act($0, at: i) })
                        .deleteDisabled(doc.stops.count <= 2)
                }
                .onMove { doc.moveStops(from: $0, to: $1) }
                .onDelete { if let i = $0.first { pendingDelete = StopRef(index: i) } }

                Button {
                    let i = max(1, doc.stops.count - 1)
                    doc.insertStop(at: i)
                    searching = StopRef(index: i)
                } label: {
                    Label("Add a Stop", systemImage: "plus.circle.fill").frame(minHeight: Spacing.touch)
                }
            } header: {
                HStack {
                    Text("Places")
                    Spacer()
                    EditButton().font(.subheadline).textCase(nil)
                }
            } footer: {
                Text("Type a town or an address, or paste a Google Maps link or coordinates. Tap Edit to reorder places.")
            }
        }
        .listStyle(.insetGrouped)
        .sheet(item: $searching) { ref in
            PlaceSearchView(title: role(ref.index)) { place in choose(place, at: ref.index) }
        }
        // An alert, not a confirmation dialog: on iOS 26 the dialog became a popover pointing at the wrong row.
        .alert("Remove \(name(pendingDelete?.index))?", isPresented: present($pendingDelete),
               presenting: pendingDelete) { ref in
            Button("Remove Place", role: .destructive) { doc.removeStop(at: ref.index) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its photos stay in Travel Vlog until you leave this trip, but they won't be in the video.")
        }
        .alert("Name on the video", isPresented: present($renaming)) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let i = renaming?.index, doc.stops.indices.contains(i), !renameText.trimmed.isEmpty {
                    doc.stops[i].name = String(renameText.trimmed.prefix(80))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Change how this place is labelled in the video. Its position stays the same.")
        }
    }

    private func role(_ i: Int) -> String {
        if i == 0 { return "Start" }
        if i == doc.stops.count - 1 { return "Destination" }
        return doc.isPassThrough(i) ? "Passing through" : "Stop \(i)"
    }

    private func name(_ i: Int?) -> String {
        guard let i, let s = doc.stops[safe: i], !s.name.isEmpty else { return "this place" }
        return s.name
    }

    private func present<T>(_ item: Binding<T?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func dayBinding(_ i: Int) -> Binding<Date?> {
        Binding(get: {
            guard let at = doc.stops[safe: i]?.at, doc.stops[i].atSet == true else { return nil }
            return TripFormat.localDay(fromMilliseconds: at)
        }, set: { doc.setDay($0, at: i) })
    }

    private func choose(_ place: Place, at i: Int) {
        let hadPhotos = !(doc.stops[safe: i]?.photos.isEmpty ?? true)
        doc.setPlace(place, at: i)
        if place.poi == true && !hadPhotos {
            let snapshot = doc
            Task {
                await engine.pushNow(snapshot, for: tripID)
                await engine.addLandmarkPhoto(stop: i)
            }
        }
    }

    private func act(_ action: StopRow.Action, at i: Int) {
        switch action {
        case .rename:
            renameText = doc.stops[i].name
            renaming = StopRef(index: i)
        case .togglePassThrough:
            doc.stops[i].via.toggle()
        case .moveUp:
            doc.moveStops(from: IndexSet(integer: i), to: i - 1)
        case .moveDown:
            doc.moveStops(from: IndexSet(integer: i), to: i + 2)
        case .insertAfter:
            doc.insertStop(at: i + 1)
            searching = StopRef(index: i + 1)
        case .remove:
            pendingDelete = StopRef(index: i)
        }
    }
}

/// One place in the list: its role, its name (tap to search), where it is, its optional date, and a menu.
struct StopRow: View {
    enum Action { case rename, togglePassThrough, moveUp, moveDown, insertAfter, remove }

    let stop: Stop
    let info: EngineState.StopInfo?
    let role: String
    let isPassThrough: Bool
    let isFirst: Bool
    let isLast: Bool
    let canRemove: Bool
    @Binding var day: Date?
    let onSearch: () -> Void
    let onAction: (Action) -> Void

    private var marker: String {
        if isFirst { return "location.circle.fill" }
        if isLast { return "mappin.circle.fill" }
        return isPassThrough ? "arrow.triangle.turn.up.right.circle" : "circle.circle.fill"
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: marker)
                .font(.title2)
                .foregroundStyle(isFirst || isLast ? AppColors.accent : .secondary)
                .frame(width: 32, height: Spacing.touch)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(role).font(.caption).foregroundStyle(.secondary)
                Button(action: onSearch) {
                    Text(stop.name.isEmpty ? placeholder : stop.name)
                        .font(.body.weight(stop.name.isEmpty ? .regular : .semibold))
                        .foregroundStyle(stop.name.isEmpty ? AppColors.accent : Color.primary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(role): \(stop.name.isEmpty ? "not chosen" : stop.name)")
                .accessibilityHint("Search for a place")

                if let sub = info?.sub, !sub.isEmpty {
                    Text(isPassThrough ? "Passing through. \(sub)" : sub).font(.footnote).foregroundStyle(.secondary)
                }
                if let err = info?.err, !err.isEmpty {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppColors.coral)
                }
                if stop.isPlaced && !isPassThrough { dateRow }
            }

            Menu {
                Button("Choose Another Place", systemImage: "magnifyingglass", action: onSearch)
                if stop.isPlaced { Button("Rename on Video", systemImage: "character.cursor.ibeam") { onAction(.rename) } }
                if !isFirst && !isLast {
                    Button(isPassThrough ? "Stop Here" : "Only Pass Through",
                           systemImage: isPassThrough ? "mappin" : "arrow.triangle.turn.up.right.diamond") { onAction(.togglePassThrough) }
                }
                Button("Move Up", systemImage: "arrow.up") { onAction(.moveUp) }.disabled(isFirst)
                Button("Move Down", systemImage: "arrow.down") { onAction(.moveDown) }.disabled(isLast)
                Button("Add a Place After", systemImage: "plus") { onAction(.insertAfter) }
                Divider()
                Button("Remove", systemImage: "trash", role: .destructive) { onAction(.remove) }.disabled(!canRemove)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(width: Spacing.touch, height: Spacing.touch)
            }
            .accessibilityLabel("Options for \(stop.name.isEmpty ? role : stop.name)")
        }
    }

    private var placeholder: String {
        isFirst ? "Choose where it starts" : isLast ? "Choose the destination" : "Choose a place"
    }

    @ViewBuilder
    private var dateRow: some View {
        if let current = day {
            HStack {
                DatePicker("Date", selection: Binding(get: { current }, set: { day = $0 }), displayedComponents: .date)
                    .font(.subheadline)
                Button {
                    day = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: Spacing.touch, height: Spacing.touch)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove date")
            }
        } else {
            Button {
                day = info.flatMap { TripFormat.localDay(fromISO: $0.date) } ?? Date()
            } label: {
                if let info, info.auto, let d = TripFormat.localDay(fromISO: info.date) {
                    // Worked out from photo times or from a recorded journey, so not "from photos" alone.
                    Label("\(d.formatted(date: .abbreviated, time: .omitted)) (automatic)", systemImage: "calendar")
                } else {
                    Label("Add date (optional)", systemImage: "calendar.badge.plus")
                }
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
            .frame(minHeight: Spacing.touch)
        }
    }
}
