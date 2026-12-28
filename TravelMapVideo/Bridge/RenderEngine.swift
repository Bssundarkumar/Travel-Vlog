import OSLog
import SwiftUI
import WebKit

/// The one rendering engine of the app: a single WKWebView running the bundled web renderer (three.js map, routes,
/// vehicles, photo placement and MP4 encoding). It is created once and moved between screens, never recreated.
///
/// Native → page: `run(...)` calls `window.TV` functions (web/app.js) with `callAsyncJavaScript`, passing JSON
/// arguments and getting JSON back, with a timeout. Page → native: the page sends events through the "native"
/// message handler (`NativeBridge`, op "event"): ready, trip, state, playback, progress, message, toast, busy.
///
/// The trip itself lives in `TripStore`. The engine shows one trip at a time (`loadedTripID`) and reports the
/// renderer's own edits back through `onTripChange`; events carry the trip's id, so a late event from a trip
/// that is no longer shown is ignored.
@Observable
@MainActor
final class RenderEngine {
    static let startURL = URL(string: "travelmap://localhost/index.html")!

    private(set) var isReady = false
    private(set) var state = EngineState()
    private(set) var playback = Playback()
    private(set) var export: ExportPhase = .idle
    private(set) var loadedTripID: UUID?
    /// What a running job shows, such as "Reading 12 of 40".
    private(set) var busyText: String?
    private(set) var thumbnails: [String: UIImage] = [:]
    /// The renderer's latest hint or result, such as "Saved to Photos."
    var message: String?
    var toast: EngineToast?

    /// The traveller's photo, drawn above the vehicle in the preview and the video (see `setProfilePhoto`).
    @ObservationIgnored private var profilePhoto: Data?

    @ObservationIgnored let webView: WKWebView
    /// Called with every edit the renderer makes to the shown trip.
    @ObservationIgnored var onTripChange: (@MainActor (UUID, TripDoc) -> Void)?
    /// Gives the engine a trip's latest contents, to show it again after the web process was ended by iOS.
    @ObservationIgnored var tripProvider: (@MainActor (UUID) -> TripDoc?)?

    @ObservationIgnored private var started = false
    @ObservationIgnored private var reshowAfterReady = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var lastSent: TripDoc?
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var hosts: [HostRef] = []
    @ObservationIgnored private let navigator = Navigator()
    @ObservationIgnored private let log = Logger(subsystem: "TravelVlog", category: "RenderEngine")

    init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundledFiles(), forURLScheme: "travelmap")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let bridge = NativeBridge()
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "native")
        // Tells the page it is inside the app: it then shows only the map, and the SwiftUI screens hold the controls.
        config.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.dataset.host = 'native';",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))

        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 640), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true } // Safari on the Mac > Develop > your iPhone
        #endif
        navigator.engine = self
        webView.navigationDelegate = navigator
        bridge.onEvent = { [weak self] type, data in self?.handle(type, data) }
    }

    /// Loads the renderer. Cheap to call again. Launch stays light because Home doesn't need it.
    func start() {
        guard !started else { return }
        started = true
        MapDetail.start()
        webView.load(URLRequest(url: Self.startURL))
    }

    // MARK: - Trips

    /// Shows a trip in the renderer, replacing whatever was shown.
    func show(_ id: UUID, doc: TripDoc) async {
        pushTask?.cancel()
        loadedTripID = id
        lastSent = doc
        state = EngineState()
        playback = Playback()
        export = .idle
        message = nil
        toast = nil
        do {
            let result = try await run("TV.load(doc, token)", ["doc": BridgeJSON.object(doc), "token": id.uuidString])
            if loadedTripID == id, let s = BridgeJSON.decode(EngineState.self, from: result) { state = s }
        } catch {
            message = error.localizedDescription
        }
    }

    /// Sends a native edit to the renderer. Quick successive edits (typing) are sent once.
    func push(_ doc: TripDoc, for id: UUID) {
        guard id == loadedTripID, doc != lastSent else { return }
        lastSent = doc
        if export == .finished { export = .idle }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await self?.update(doc, for: id)
        }
    }

    /// Sends an edit now, for steps that need the renderer to have it (fetching a landmark photo).
    func pushNow(_ doc: TripDoc, for id: UUID) async {
        guard id == loadedTripID else { return }
        pushTask?.cancel()
        lastSent = doc
        await update(doc, for: id)
    }

    private func update(_ doc: TripDoc, for id: UUID) async {
        guard id == loadedTripID else { return }
        if let result = try? await run("TV.update(doc)", ["doc": BridgeJSON.object(doc)]),
           loadedTripID == id, let s = BridgeJSON.decode(EngineState.self, from: result) { state = s }
    }

    // MARK: - Places and photos

    /// Towns from the bundled list (offline) and addresses or landmarks from Apple Maps. Also reads pasted
    /// coordinates and Google Maps links. Throws with a readable reason for a link it can't use.
    func search(_ query: String) async throws -> [Place] {
        let result = try await run("TV.search(q)", ["q": query], timeout: 15)
        return BridgeJSON.decode([Place].self, from: result) ?? []
    }

    /// Adds a Wikipedia photo for a famous place, when one is freely licensed.
    func addLandmarkPhoto(stop index: Int) async {
        _ = try? await run("TV.landmark(i)", ["i": index], timeout: 30)
    }

    /// Adds an Apple Look Around picture of the place to its photos. Shows why when there is none.
    func addStreetView(toStop index: Int) async {
        do { _ = try await run("TV.streetView(i)", ["i": index], timeout: 30) } catch { message = error.localizedDescription }
    }

    /// Opens the photo picker for one place. The renderer reads each photo's time and keeps a small copy.
    func addPhotos(toStop index: Int) async {
        do { _ = try await run("TV.addStopPhotos(i)", ["i": index], timeout: nil) } catch { message = error.localizedDescription }
    }

    /// Opens the photo picker for photos from the road, placed along the route by their saved location.
    func addTripPhotos() async {
        do { _ = try await run("TV.addTripPhotos()", timeout: nil) } catch { message = error.localizedDescription }
    }

    /// Small square previews (112 px) of the given photos, kept for the session.
    func loadThumbnails(_ ids: [String]) async {
        let missing = Array(Set(ids.filter { thumbnails[$0] == nil }))
        guard !missing.isEmpty, let result = try? await run("TV.thumbs(ids)", ["ids": missing]) as? [String: String] else { return }
        for (id, url) in result {
            guard let comma = url.firstIndex(of: ","), let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
                  let image = UIImage(data: data) else { continue }
            thumbnails[id] = image
        }
    }

    /// Builds the shown trip from photos: opens the picker, reads place and time from each photo and works out
    /// the stops. Returns false with the renderer's reason when it couldn't.
    func buildFromPhotos() async -> (built: Bool, message: String) {
        do {
            let r = try await run("TV.buildFromPhotos()", timeout: nil) as? [String: Any]
            return (r?["built"] as? Bool ?? false, r?["message"] as? String ?? "")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Turns the recorded route into the shown trip.
    func buildFromRecording() async -> (built: Bool, message: String) {
        do {
            let r = try await run("TV.fromRecording()", timeout: 120) as? [String: Any]
            return (r?["built"] as? Bool ?? false, r?["message"] as? String ?? "")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Takes back the renderer's last change (offered with toasts such as "Moved Paris").
    func undo() async { _ = try? await run("TV.undo()") }

    /// Deletes stored photos that no saved trip uses any more.
    func purgePhotos(keeping ids: Set<String>) async {
        if let n = try? await run("TV.purge(keep)", ["keep": Array(ids)], timeout: 30) as? Int, n > 0 {
            log.info("Removed \(n) unused photos")
        }
    }

    /// Deletes stored photos that no trip in the store uses, but only when every trip file was read.
    func purgeUnusedPhotos(of store: TripStore) async {
        if store.allFilesRead { await purgePhotos(keeping: store.allPhotoIDs) }
    }

    /// The trip saved by the earlier, web-only editor, if any (it is not a sample).
    func legacyTrip() async -> TripDoc? {
        BridgeJSON.decode(TripDoc.self, from: try? await run("TV.legacy()"))
    }

    // MARK: - Playback

    func play() async { _ = try? await run("TV.playPreview()") }
    func pause() async { _ = try? await run("TV.pausePreview()") }
    func seek(to seconds: Double) async { _ = try? await run("TV.seek(t)", ["t": seconds]) }

    // MARK: - Video

    /// Draws and encodes the MP4 (1080 × 1920, 1080 × 1080 or 1920 × 1080, 30 fps H.264, as before). Progress comes from
    /// the renderer's real frame count. The screen stays awake meanwhile.
    func makeVideo() async {
        guard !export.isRendering else { return }
        message = nil
        export = .rendering(progress: 0, stage: "Getting ready")
        UIAccessibility.post(notification: .announcement, argument: "Making your video. Keep Travel Vlog open.")
        do {
            let r = try await run("TV.makeVideo()", timeout: nil) as? [String: Any]
            let ok = r?["ok"] as? Bool ?? false, text = r?["message"] as? String ?? ""
            if ok {
                export = .finished
                message = text.isEmpty ? nil : text
                UIAccessibility.post(notification: .announcement, argument: "Your video is ready.")
            } else if text.isEmpty {
                export = .idle   // cancelled
            } else {
                export = .failed(text)
                message = nil
            }
        } catch {
            if export.isRendering { export = .failed(error.localizedDescription) }
        }
    }

    func cancelVideo() async { _ = try? await run("TV.cancel()") }

    /// Starts fetching the close-up map the video will need, so Make video doesn't wait for it frame by frame.
    func prefetchVideoMap() async { _ = try? await run("TV.prefetch()") }

    /// Saves the finished video to Photos (asks only to add photos). Returns the renderer's result text.
    func saveVideo() async -> String {
        do { return try await run("TV.save()", timeout: 180) as? String ?? "" } catch { return error.localizedDescription }
    }

    /// Opens the share sheet with the finished video.
    func shareVideo() async -> String {
        do { return try await run("TV.share()", timeout: nil) as? String ?? "" } catch { return error.localizedDescription }
    }

    /// Back to editing: forgets the finished video.
    func discardVideo() async {
        export = .idle
        _ = try? await run("TV.discardVideo()")
    }

    /// The journeys with distances, ready to paste as a caption.
    /// Shows this photo (a square JPEG) in a circle above the vehicle, or none for nil. Kept across reloads.
    func setProfilePhoto(_ data: Data?) {
        guard data != profilePhoto else { return }
        profilePhoto = data
        guard isReady else { return } // sent when the page is ready
        Task { await sendProfilePhoto() }
    }

    private func sendProfilePhoto() async {
        let url: Any = profilePhoto.map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? NSNull()
        _ = try? await run("TV.avatar(url)", ["url": url])
    }

    func journeyList() async -> String { (try? await run("TV.journeyList()") as? String) ?? "" }

    // MARK: - Calling the page

    enum EngineError: LocalizedError {
        case timeout
        case script(String)
        var errorDescription: String? {
            switch self {
            case .timeout: return "The map took too long to answer. Try again."
            case .script(let text): return text
            }
        }
    }

    /// Runs `await <expression>` in the page with JSON arguments and returns its JSON result.
    @discardableResult
    func run(_ expression: String, _ arguments: [String: Any] = [:], timeout: Double? = 20) async throws -> Any? {
        await waitUntilReady()
        let body = "const r = await \(expression); return r === undefined ? null : r;"
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
            let once = Once(continuation)
            // The Objective-C form, not the Swift overlay's Result form: on the iOS 26 SDK the overlay lives in
            // libswiftWebKit.dylib, which iOS 17 and 18 do not have, so the app would not launch there.
            webView.__callAsyncJavaScript(body, arguments: arguments, inFrame: nil, in: .page) { value, error in
                if let error {
                    once.resume(.failure(EngineError.script(Self.reason(error))))
                } else {
                    once.resume(.success(value is NSNull ? nil : value))
                }
            }
            if let timeout {
                Task {
                    try? await Task.sleep(for: .seconds(timeout))
                    once.resume(.failure(EngineError.timeout))
                }
            }
        }
    }

    nonisolated private static func reason(_ error: Error) -> String {
        let info = (error as NSError).userInfo
        let text = info["WKJavaScriptExceptionMessage"] as? String ?? error.localizedDescription
        return text.replacingOccurrences(of: "Error: ", with: "")
    }

    private func waitUntilReady() async {
        start()
        if isReady { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    // MARK: - Events from the page

    private func handle(_ type: String, _ data: Any?) {
        let d = data as? [String: Any]
        switch type {
        case "ready":
            isReady = true
            let w = waiters
            waiters = []
            w.forEach { $0.resume() }
            if profilePhoto != nil { Task { await sendProfilePhoto() } }
            if reshowAfterReady, let id = loadedTripID, let doc = tripProvider?(id) {
                reshowAfterReady = false
                Task { await show(id, doc: doc) }
            }
        case "trip":
            guard let token = d?["token"] as? String, let id = loadedTripID, token == id.uuidString,
                  let doc = BridgeJSON.decode(TripDoc.self, from: d?["trip"]) else { return }
            lastSent = doc
            onTripChange?(id, doc)
        case "state":
            if let s = BridgeJSON.decode(EngineState.self, from: data) { state = s }
        case "playback":
            playback = Playback(now: d?["now"] as? Double ?? 0, duration: d?["dur"] as? Double ?? 0,
                                playing: d?["playing"] as? Bool ?? false)
        case "progress":
            guard export.isRendering else { return }
            let p = min(1, max(0, (d?["p"] as? Double ?? 0) / 100))
            export = .rendering(progress: p, stage: d?["stage"] as? String ?? "")
        case "message":
            let text = d?["text"] as? String ?? ""
            message = text.isEmpty ? nil : text
        case "toast":
            guard let text = d?["text"] as? String, !text.isEmpty else { return }
            toast = EngineToast(text: text, canUndo: d?["undo"] as? Bool ?? false)
            UIAccessibility.post(notification: .announcement, argument: text)
        case "busy":
            let text = d?["text"] as? String ?? ""
            busyText = text.isEmpty ? nil : text
        default:
            log.debug("Unknown event \(type, privacy: .public)")
        }
    }

    /// iOS ended the web process (usually low memory). Reload it and show the same trip again; nothing is lost
    /// because the trip is saved natively and its photos are in the page's own store.
    fileprivate func recover() {
        log.error("Web content process ended; reloading")
        UIApplication.shared.isIdleTimerDisabled = false
        isReady = false
        busyText = nil
        if export.isRendering {
            export = .failed("The phone ran short of memory and stopped making the video. Close other apps, then try again.")
        } else if export == .finished {
            export = .idle
        }
        reshowAfterReady = true
        webView.load(URLRequest(url: Self.startURL))
    }

    // MARK: - Hosting the one web view

    fileprivate struct HostRef {
        weak var view: EngineHostView?
        let parked: Bool
    }

    func register(_ host: EngineHostView, parked: Bool) {
        hosts.append(HostRef(view: host, parked: parked))
        hostsChanged()
    }

    func unregister(_ host: EngineHostView) {
        hosts.removeAll { $0.view == nil || $0.view === host }
        hostsChanged()
    }

    /// Puts the web view in the newest on-screen surface, or back in the hidden parking spot. It always stays in
    /// the window, so the renderer keeps running while native screens are shown.
    func hostsChanged() {
        hosts.removeAll { $0.view == nil }
        let live = hosts.filter { $0.view?.window != nil }
        guard let target = (live.last(where: { !$0.parked }) ?? live.last)?.view, webView.superview !== target else { return }
        webView.removeFromSuperview()
        webView.frame = target.bounds
        target.addSubview(webView)
    }

    // MARK: -

    private final class Navigator: NSObject, WKNavigationDelegate {
        weak var engine: RenderEngine?

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            MainActor.assumeIsolated { engine?.recover() }
        }

        /// The app never leaves its own pages; web links (photo credits) open in Safari.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if url.scheme == "https" {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

/// Resumes a continuation once: with the page's answer or with the timeout, whichever comes first.
private final class Once: @unchecked Sendable {
    private var continuation: CheckedContinuation<Any?, Error>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<Any?, Error>) { continuation = c }
    func resume(_ result: Result<Any?, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}
