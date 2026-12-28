import Foundation
import Observation
import OSLog

/// The single source of truth for trips: one JSON file per trip in Application Support/Trips.
/// Native screens edit trips here; the renderer is shown the current trip and reports its own edits back
/// (dragging a pin, adding photos, building from photos), which land here too.
@Observable
@MainActor
final class TripStore {
    private(set) var trips: [Trip] = []
    /// False when a trip file could not be read. Unused photos are then never purged, so nothing is lost.
    private(set) var allFilesRead = true

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var pendingSaves: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let log = Logger(subsystem: "TravelVlog", category: "TripStore")
    /// Files are written here, one at a time and in order, so encoding a trip with long recorded routes never
    /// holds up the screen.
    @ObservationIgnored private let disk = DispatchQueue(label: "TravelVlog.TripStore", qos: .utility)

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Trips", isDirectory: true)
        load()
    }

    func trip(_ id: UUID) -> Trip? { trips.first { $0.id == id } }

    var allPhotoIDs: Set<String> { trips.reduce(into: Set<String>()) { $0.formUnion($1.doc.allPhotoIDs) } }

    @discardableResult
    func create(_ doc: TripDoc) -> Trip {
        let trip = Trip(doc: doc)
        trips.insert(trip, at: 0)
        save(trip, now: true)
        return trip
    }

    /// Replaces a trip's contents. Saving is batched so typing doesn't write a file per key press.
    func update(_ id: UUID, _ doc: TripDoc) {
        guard let i = trips.firstIndex(where: { $0.id == id }), trips[i].doc != doc else { return }
        trips[i].doc = doc
        trips[i].updated = Date()
        let trip = trips[i]
        if i != 0 { trips.remove(at: i); trips.insert(trip, at: 0) }
        save(trip, now: false)
    }

    func rename(_ id: UUID, to title: String) {
        guard var doc = trip(id)?.doc else { return }
        doc.title = String(title.prefix(60))
        update(id, doc)
    }

    func duplicate(_ id: UUID) {
        guard var doc = trip(id)?.doc else { return }
        doc.title = String((doc.displayTitle + " copy").prefix(60))
        create(doc)
    }

    func delete(_ id: UUID) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = nil
        trips.removeAll { $0.id == id }
        let url = file(id)
        disk.async { try? FileManager.default.removeItem(at: url) } // after any write still queued for it
    }

    /// Deletes every trip that could be read. Files that could not be read are left alone.
    func deleteAll() {
        for id in trips.map(\.id) { delete(id) }
    }

    /// A trip started from Home and left before anything was added is not kept.
    func discardIfEmpty(_ id: UUID) {
        if let t = trip(id), t.doc.isEmpty { delete(id) }
    }

    /// Writes every batched change now, for when the app goes to the background.
    func flush() {
        for (id, task) in pendingSaves {
            task.cancel()
            if let t = trip(id) { write(t) }
        }
        pendingSaves.removeAll()
        disk.sync {} // the app may be suspended next, so finish writing first
    }

    // MARK: - Files

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }

    private func load() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var out: [Trip] = []
        for url in urls where url.pathExtension == "json" {
            do {
                out.append(try decoder.decode(Trip.self, from: Data(contentsOf: url)))
            } catch {
                allFilesRead = false   // keep the file as it is; never delete what can't be read
                log.error("Could not read \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        trips = out.sorted { $0.updated > $1.updated }
    }

    private func save(_ trip: Trip, now: Bool) {
        pendingSaves[trip.id]?.cancel()
        if now { write(trip); return }
        pendingSaves[trip.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, let latest = self.trip(trip.id) else { return }
            self.write(latest)
            self.pendingSaves[trip.id] = nil
        }
    }

    private func write(_ trip: Trip) {
        let url = file(trip.id), log = log
        disk.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            do {
                try encoder.encode(trip).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                log.error("Could not save trip: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
