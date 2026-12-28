import Foundation
import UIKit
import WebKit

/// Answers travelmap://localhost/... with files from the bundled "web" folder, and travelmap://localhost/tile/z/x/y.jpg
/// with an Apple Maps satellite tile (MapDetail), so tiles reach the page as plain files rather than base64 text.
/// travelmap://localhost/flag/FR.png is a country's flag drawn by UIKit: the page's canvas can draw flag emoji as "?" boxes.
/// The "localhost" host matters: WebKit treats it as a secure origin, which the video encoder requires.
final class BundledFiles: NSObject, WKURLSchemeHandler {
    private let root = Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true).standardizedFileURL
    private let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8",
                         "css": "text/css; charset=utf-8", "json": "application/json; charset=utf-8",
                         "woff2": "font/woff2", "txt": "text/plain; charset=utf-8"]

    /// Tile requests the page gave up on (it moved on, or reloaded); answering one of them would crash.
    private var stopped = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let parts = url.path.split(separator: "/")
        if parts.count == 4, parts[0] == "tile", let z = Int(parts[1]), let x = Int(parts[2]), let y = Int(parts[3].replacingOccurrences(of: ".jpg", with: "")) {
            let id = ObjectIdentifier(task)
            Task { @MainActor in
                let kind = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "map" }?.value ?? "satellite"
                let data = await MapDetail.tile(z: z, x: x, y: y, kind: kind)
                guard self.stopped.remove(id) == nil else { return }
                self.respond(task, url: url, data: data, type: "image/jpeg")
            }
            return
        }
        if parts.count == 2, parts[0] == "flag" {
            return respond(task, url: url, data: Self.flag(parts[1].replacingOccurrences(of: ".png", with: "")), type: "image/png")
        }
        let file = root.appendingPathComponent(url.path).standardizedFileURL
        let allowed = file.path.hasPrefix(root.path + "/")
        let data = allowed ? try? Data(contentsOf: file, options: .mappedIfSafe) : nil
        respond(task, url: url, data: data, type: types[file.pathExtension] ?? "application/octet-stream")
    }

    private func respond(_ task: WKURLSchemeTask, url: URL, data: Data?, type: String) {
        let headers = ["Content-Type": type, "Content-Length": String(data?.count ?? 0), "Cache-Control": "no-store"]
        let response = HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data ?? Data())
        task.didFinish()
    }

    /// A two-letter country code's flag emoji as a PNG, about 96 points tall.
    private static func flag(_ code: String) -> Data? {
        let cc = code.uppercased().unicodeScalars
        guard cc.count == 2, cc.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else { return nil }
        var text = String.UnicodeScalarView()
        for c in cc { if let s = Unicode.Scalar(0x1F1E6 + c.value - 65) { text.append(s) } }
        let s = NSAttributedString(string: String(text), attributes: [.font: UIFont.systemFont(ofSize: 96)])
        let size = s.size()
        guard size.width > 0, size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: ceil(size.width), height: ceil(size.height)), format: format)
            .pngData { _ in s.draw(at: .zero) }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        stopped.insert(ObjectIdentifier(task))
    }
}
