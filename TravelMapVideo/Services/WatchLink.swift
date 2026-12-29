import CoreLocation
import Foundation
import Observation
import WatchConnectivity

/// Receives journeys recorded on the Apple Watch (sent by PhoneLink in the watch app) and keeps them until a trip is
/// made from one. Each is a recording in Recorder's format, saved as watch-journeys/journey-<start>-<kind>.csv.
@MainActor @Observable
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    struct Journey: Identifiable, Hashable {
        let file: URL
        let kind: String
        /// Local wall-clock seconds, like Recorder's times.
        let started: Double
        let ended: Double
        let km: Double
        let climb: Double
        var id: String { file.lastPathComponent }
    }

    /// Journeys from the watch, newest first.
    private(set) var journeys: [Journey] = []
    /// Whether this iPhone has an Apple Watch with Travel Vlog on it.
    private(set) var watchApp = false

    nonisolated private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("watch-journeys", isDirectory: true)

    override init() {
        super.init()
        reload()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func delete(_ journey: Journey) {
        try? FileManager.default.removeItem(at: journey.file)
        reload()
    }

    private func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        journeys = files.filter { $0.pathExtension == "csv" }.compactMap(Self.read).sorted { $0.started > $1.started }
    }

    /// Reads a journey's distance, times and climb from its points (the same sums as Recorder's).
    private static func read(_ file: URL) -> Journey? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-")
        var km = 0.0, up = 0.0, first: Double?, lastAt = 0.0, count = 0
        var prev: CLLocation?, height: Double?, floor: Double?
        for line in text.split(separator: "\n") {
            let v = line.split(separator: ",", omittingEmptySubsequences: false).map { Double($0) }
            guard v.count >= 3, let t = v[0], let lat = v[1], let lng = v[2] else { continue }
            let here = CLLocation(latitude: lat, longitude: lng)
            if let prev { km += here.distance(from: prev) / 1000 }
            prev = here; first = first ?? t; lastAt = t; count += 1
            if v.count > 3, let a = v[3] {
                let h = height.map { $0 * 0.75 + a * 0.25 } ?? a
                height = h
                if let low = floor { if h - low >= 3 { up += h - low; floor = h } else if h < low { floor = h } } else { floor = h }
            }
        }
        guard count > 1, let first else { return nil }
        let kind = parts.count > 2 ? String(parts[2]) : "road"
        return Journey(file: file, kind: ["hike", "bike"].contains(kind) ? kind : "road", started: first, ended: lastAt, km: km, climb: up)
    }

    private func update() {
        watchApp = WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    /// Saves a journey under the name the watch gave it and tells the watch, which then lets go of its copy.
    /// A journey sent twice is saved once.
    /// Returns the name to confirm, or nil when it couldn't be saved; `confirm` false leaves the reply to the caller.
    @discardableResult
    nonisolated private static func save(_ info: [String: Any], move file: URL? = nil, confirm: Bool = true) -> String? {
        let started = (info["started"] as? Double).map { Int($0) } ?? Int(Date().timeIntervalSince1970)
        let kind = info["kind"] as? String ?? "road"
        let safe = ["hike", "bike"].contains(kind) ? kind : "road"
        let name = "journey-\(started)-\(safe).csv"
        let target = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        if let file {
            guard (try? FileManager.default.moveItem(at: file, to: target)) != nil else { return nil }
        } else {
            guard let data = info["csv"] as? Data, (try? data.write(to: target)) != nil else { return nil }
        }
        let sent = info["name"] as? String ?? name
        if confirm { WCSession.default.transferUserInfo(["received": sent]) }
        return sent
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is deleted when this returns, so it is moved here, before going to the main actor.
        Self.save(file.metadata ?? [:], move: file.fileURL)
        Task { @MainActor in reload() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard userInfo["csv"] is Data else { return }
        Self.save(userInfo)
        Task { @MainActor in reload() }
    }

    /// A journey handed over while both apps are running; the reply confirms it.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["csv"] is Data, let name = Self.save(message, confirm: false) else { replyHandler([:]); return }
        replyHandler(["received": name])
        Task { @MainActor in reload() }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in update() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in update() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate() // the person switched to another watch
    }
}
