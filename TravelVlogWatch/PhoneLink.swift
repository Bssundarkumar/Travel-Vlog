import Foundation
import Observation
import WatchConnectivity

/// Sends finished journeys from the watch to the iPhone. Each one waits in an outbox until the iPhone has it;
/// WatchConnectivity queues the file, so it goes over when the iPhone is near, even hours later and with the iPhone app
/// closed. Travel Vlog on the iPhone keeps it (WatchLink) until a trip is made from it.
@MainActor @Observable
final class PhoneLink: NSObject, WCSessionDelegate {
    static let shared = PhoneLink()

    /// Journeys that haven't reached the iPhone yet.
    private(set) var waiting = 0
    /// The last problem sending, if any.
    private(set) var problem: String?

    /// Files are named journey-<start>-<kind>.csv, so what to send with them survives the app being ended.
    private let outbox = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("outbox", isDirectory: true)

    override init() {
        super.init()
        try? FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        count()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Puts a copy of the recording in the outbox and sends it, so the next recording can begin at once.
    func send(_ file: URL, kind: String, started: Double) {
        problem = nil
        let copy = outbox.appendingPathComponent("journey-\(Int(started))-\(kind).csv")
        try? FileManager.default.removeItem(at: copy)
        do { try FileManager.default.copyItem(at: file, to: copy) } catch { problem = "The journey couldn't be saved for sending."; return }
        flush()
    }

    /// Sends every journey in the outbox that isn't already on its way.
    func flush() {
        problem = nil
        defer { count() }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        // Without the iPhone app the file would be dropped on arrival, so it waits here.
        guard WCSession.default.isCompanionAppInstalled else {
            if !files().isEmpty { problem = "Travel Vlog isn't on your iPhone. Your journey waits here until it is." }
            return
        }
        let going = Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        for file in files() where !going.contains(file.lastPathComponent) {
            let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-")
            let info: [String: Any] = ["started": Double(parts.count > 1 ? String(parts[1]) : "") ?? 0,
                                       "kind": parts.count > 2 ? String(parts[2]) : "road"]
            WCSession.default.transferFile(file, metadata: info)
        }
    }

    private func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: outbox, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "csv" }
    }

    private func count() { waiting = files().count }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in flush() }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor in flush() }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let file = fileTransfer.file.fileURL
        let message = error?.localizedDescription
        Task { @MainActor in
            if let message {
                problem = "Not sent yet: \(message)"
            } else {
                try? FileManager.default.removeItem(at: file)
            }
            count()
        }
    }
}
