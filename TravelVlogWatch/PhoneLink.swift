import Foundation
import Observation
import WatchConnectivity

/// Sends finished journeys from the watch to the iPhone. Each one waits in an outbox until the iPhone says it has saved
/// it, so nothing is lost if a transfer is dropped; WatchConnectivity queues what is sent, so it goes over when the iPhone
/// is near, even hours later and with the iPhone app closed. Travel Vlog on the iPhone keeps it (WatchLink) until a trip
/// is made from it.
@MainActor @Observable
final class PhoneLink: NSObject, WCSessionDelegate {
    static let shared = PhoneLink()

    /// Journeys the iPhone hasn't confirmed yet.
    private(set) var waiting = 0
    /// The last problem sending, if any.
    private(set) var problem: String?

    /// Files are named journey-<start>-<kind>.csv, so what to send with them survives the app being ended.
    private let outbox = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("outbox", isDirectory: true)
    /// Sent since the app opened; each launch sends again whatever the iPhone hasn't confirmed.
    private var sent: Set<String> = []
    /// Smaller journeys (most hikes and rides) go as user info, which is delivered more dependably than files;
    /// longer ones as a file.
    private static let inline = 48_000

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
        sent.remove(copy.lastPathComponent)
        flush()
    }

    /// Sends again whatever the iPhone hasn't confirmed (also after an error).
    func retry() { sent = []; flush() }

    /// Sends every journey in the outbox that hasn't been sent since the app opened.
    private func flush() {
        problem = nil
        defer { count() }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        // Without the iPhone app it would be dropped on arrival, so it waits here.
        guard WCSession.default.isCompanionAppInstalled else {
            if !files().isEmpty { problem = "Travel Vlog isn't on your iPhone. Your journey waits here until it is." }
            return
        }
        for file in files() where !sent.contains(file.lastPathComponent) {
            let name = file.lastPathComponent
            let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-")
            var info: [String: Any] = ["name": name, "started": Double(parts.count > 1 ? String(parts[1]) : "") ?? 0,
                                       "kind": parts.count > 2 ? String(parts[2]) : "road"]
            if let data = try? Data(contentsOf: file), data.count <= Self.inline {
                info["csv"] = data
                if WCSession.default.isReachable {
                    // The iPhone app is running: hand it over now and hear back at once; queue it if that fails.
                    let payload = info
                    WCSession.default.sendMessage(info, replyHandler: { reply in
                        guard let done = reply["received"] as? String else { return }
                        Task { @MainActor in PhoneLink.shared.confirmed(done) }
                    }, errorHandler: { _ in
                        WCSession.default.transferUserInfo(payload)
                    })
                } else {
                    WCSession.default.transferUserInfo(info)
                }
            } else {
                WCSession.default.transferFile(file, metadata: info)
            }
            sent.insert(name)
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

    /// The iPhone confirms each journey it has saved; only then does it leave the outbox.
    private func confirmed(_ name: String) {
        guard !name.contains("/") else { return }
        try? FileManager.default.removeItem(at: outbox.appendingPathComponent(name))
        count()
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let name = userInfo["received"] as? String else { return }
        Task { @MainActor in confirmed(name) }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let name = fileTransfer.file.fileURL.lastPathComponent
        let message = error?.localizedDescription
        Task { @MainActor in
            if let message { sent.remove(name); problem = "Not sent yet: \(message)" }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let name = userInfoTransfer.userInfo["name"] as? String
        let message = error?.localizedDescription
        Task { @MainActor in
            if let message { if let name { sent.remove(name) }; problem = "Not sent yet: \(message)" }
        }
    }
}
