import Foundation
import WebKit

/// Answers travelmap://localhost/... with files from the bundled "web" folder, and travelmap://localhost/tile/z/x/y.jpg
/// with an Apple Maps satellite tile (MapDetail), so tiles reach the page as plain files rather than base64 text.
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

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        stopped.insert(ObjectIdentifier(task))
    }
}
