import SwiftUI

/// Every saved trip, newest first, with search, duplicate and delete.
struct TripsView: View {
    @Environment(TripStore.self) private var store
    @Environment(RenderEngine.self) private var engine
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var pendingDelete: Trip?

    private var shown: [Trip] {
        let q = query.trimmed
        guard !q.isEmpty else { return store.trips }
        return store.trips.filter { trip in
            trip.doc.displayTitle.localizedCaseInsensitiveContains(q)
                || trip.doc.stops.contains { $0.name.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        Group {
            if store.trips.isEmpty {
                ContentUnavailableView {
                    Label("No trips yet", systemImage: "suitcase")
                } description: {
                    Text("Create a trip from places, from your photos, or by recording a journey.")
                } actions: {
                    Button("Create a Trip", action: createTrip).primaryActionStyle()
                }
            } else {
                List {
                    ForEach(shown) { trip in
                        Button { open(trip) } label: { row(trip) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Open", systemImage: "square.and.pencil") { open(trip) }
                                Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(trip.id) }
                                Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = trip }
                                    .tint(.red)
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = trip }
                            }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $query, prompt: "Search trips and places")
                .overlay {
                    if shown.isEmpty { ContentUnavailableView.search(text: query) }
                }
            }
        }
        .navigationTitle("Trips")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Create a Trip", systemImage: "mappin.and.ellipse", action: createTrip)
                    Button("Create from Photos", systemImage: "photo.on.rectangle.angled") {
                        let trip = store.create(.blank(unit: settings.unit, shape: settings.shape))
                        router.open(.buildFromPhotos(trip.id))
                    }
                    Button("Record a Journey", systemImage: "record.circle") { router.open(.recording) }
                } label: {
                    Label("New Trip", systemImage: "plus")
                }
            }
        }
        // An alert, not a confirmation dialog: on iOS 26 the dialog became a popover pointing at the wrong row.
        .alert("Delete \u{201C}\(pendingDelete?.doc.displayTitle ?? "")\u{201D}?",
               isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { trip in
            Button("Delete Trip", role: .destructive) { delete(trip) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The trip and the copies of its photos kept by Travel Vlog are removed. Photos in your library are not affected.")
        }
    }

    private func row(_ trip: Trip) -> some View {
        HStack(spacing: Spacing.s) {
            RoutePreview(stops: trip.doc.placedStops, size: CGSize(width: 64, height: 64))
            TripSummaryText(doc: trip.doc)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.xxs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the trip")
    }

    private func open(_ trip: Trip) {
        router.open(.editor(trip.id, trip.doc.placedStops.count >= 2 ? .review : .journey))
    }

    private func createTrip() {
        let trip = store.create(.blank(unit: settings.unit, shape: settings.shape))
        router.open(.editor(trip.id, .journey))
    }

    private func delete(_ trip: Trip) {
        store.delete(trip.id)
        pendingDelete = nil
        if store.allFilesRead {
            Task { await engine.purgePhotos(keeping: store.allPhotoIDs) }
        }
    }
}
