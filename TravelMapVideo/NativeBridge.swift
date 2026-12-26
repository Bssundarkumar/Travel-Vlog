import Photos
import UIKit
import WebKit

/// The things the page cannot do by itself: save a video to Photos and keep the screen on.
/// Each reply is (value, error); exactly one of them is set.
final class NativeBridge: NSObject, WKScriptMessageHandlerWithReply {
    private var file: URL?
    private var handle: FileHandle?

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else {
            return (nil, "bad request")
        }
        do {
            switch op {
            case "awake":
                UIApplication.shared.isIdleTimerDisabled = body["on"] as? Bool ?? false
            case "begin":
                try begin(name: body["name"] as? String ?? "Trip.mp4")
            case "chunk":
                guard let handle, let text = body["data"] as? String, let data = Data(base64Encoded: text) else {
                    return (nil, "bad chunk")
                }
                try handle.write(contentsOf: data)
            case "finish":
                try handle?.close()
                handle = nil
                guard let file else { return (nil, "no file") }
                let problem = await Self.saveToPhotos(file)
                cleanUp()
                if let problem { return (nil, problem) }
            default:
                return (nil, "unknown request")
            }
            return (true, nil)
        } catch {
            cleanUp()
            return (nil, error.localizedDescription)
        }
    }

    private func begin(name: String) throws {
        cleanUp()
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        try Data().write(to: url)
        file = url
        handle = try FileHandle(forWritingTo: url)
    }

    /// Returns nil when saved, otherwise what went wrong. Asks only for permission to add, never to read.
    private nonisolated static func saveToPhotos(_ url: URL) async -> String? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return "denied" }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func cleanUp() {
        try? handle?.close()
        handle = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
}
