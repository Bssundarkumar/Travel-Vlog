import MapKit
import Photos
import UIKit
import WebKit

/// The things the page cannot do by itself: save a video to Photos, keep the screen on, look up street addresses,
/// fetch a photo of a famous place, fetch close-up map tiles and street routes, open the share sheet, and record the trip from the phone's location.
/// Each reply is (value, error); exactly one of them is set.
final class NativeBridge: NSObject, WKScriptMessageHandlerWithReply {
    private var file: URL?
    private var handle: FileHandle?
    /// Receives the page's events for the SwiftUI screens (see RenderEngine).
    var onEvent: (@MainActor (String, Any?) -> Void)?

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        // Only the app's own bundled pages may use the bridge.
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == "travelmap",
              message.frameInfo.securityOrigin.host == "localhost" else {
            return (nil, "not allowed")
        }
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else {
            return (nil, "bad request")
        }
        do {
            switch op {
            case "event":
                guard let type = body["type"] as? String, !type.isEmpty, type.count <= 32 else { return (nil, "bad request") }
                onEvent?(type, body["data"])
            case "places":
                return (try await Self.places(body["q"] as? String ?? ""), nil)
            case "spot":
                guard let lat = body["lat"] as? Double, let lng = body["lng"] as? Double else { return (nil, "bad request") }
                return (await Self.spot(lat: lat, lng: lng), nil)
            case "landmark":
                guard let name = body["name"] as? String, let lat = body["lat"] as? Double, let lng = body["lng"] as? Double else {
                    return (nil, "bad request")
                }
                return (await Landmark.photo(name: name, lat: lat, lng: lng), nil)
            case "tiles-warm":
                MapDetail.warm((body["keys"] as? [String]) ?? [], ahead: body["ahead"] as? Bool ?? false)
            case "route":
                guard let a = body["a"] as? [Double], let b = body["b"] as? [Double] else { return (nil, "bad request") }
                return (await MapDetail.route(from: a, to: b, how: body["how"] as? String ?? "drive"), nil)
            case "lookaround":
                guard let lat = body["lat"] as? Double, let lng = body["lng"] as? Double else { return (nil, "bad request") }
                return (await MapDetail.lookAround(lat: lat, lng: lng), nil)
            case "share":
                try handle?.close()
                handle = nil
                guard let file else { return (nil, "no file") }
                let problem = await Self.share(file)
                cleanUp()
                if let problem { return (nil, problem) }
            case "rec-start":
                return (await Recorder.shared.start() ? Recorder.shared.status() : nil, nil)
            case "pick":
                let tell = onEvent
                return (await Picker.shared.pick(limit: body["limit"] as? Int ?? 0) { done, total in
                    tell?("busy", ["text": "Opening \(done) of \(total) photos"])
                }, nil)
            case "pick-image":
                guard let id = body["id"] as? String else { return (nil, "bad request") }
                return (await Picker.shared.image(id: id, size: body["size"] as? Int ?? 1600), nil)
            case "pick-clear":
                Picker.shared.clear()
            case "rec-stop":
                Recorder.shared.stop()
            case "rec-clear":
                Recorder.shared.clear()
            case "rec-status":
                return (Recorder.shared.status(), nil)
            case "rec-points":
                return (Recorder.shared.points(), nil)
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

    /// Street addresses and named places for what the person typed, from Apple Maps. Needs a connection; no location permission.
    /// The geocoder is best at full addresses, the local search at named places, so both run and the geocoder's answers come first.
    private static func places(_ query: String) async throws -> [[String: Any]] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 3 else { return [] }
        async let coded: [CLPlacemark] = (try? CLGeocoder().geocodeAddressString(q)) ?? []
        async let found: [MKMapItem] = {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = q
            request.resultTypes = [.address, .pointOfInterest]
            return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        }()
        let marks = await coded.map { ($0.name, $0, !($0.areasOfInterest ?? []).isEmpty) }
            + found.map { ($0.name, $0.placemark as CLPlacemark, $0.pointOfInterestCategory != nil) }
        var out: [[String: Any]] = [], seen: [CLLocation] = []
        for (title, mark, poi) in marks {
            guard let spot = mark.location, CLLocationCoordinate2DIsValid(spot.coordinate) else { continue }
            if let k = seen.firstIndex(where: { $0.distance(from: spot) < 60 }) { // same spot twice: keep the first, but a named place stays one
                if poi { out[k]["poi"] = true }
                continue
            }
            seen.append(spot)
            let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let name = title ?? (street.isEmpty ? mark.locality ?? q : street)
            var area = [street == name ? nil : street, mark.locality].compactMap { $0 }.filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
            if area.isEmpty { area = mark.administrativeArea ?? "" }
            out.append(["name": name, "area": area, "country": mark.country ?? "", "cc": mark.isoCountryCode ?? "",
                        "lat": spot.coordinate.latitude, "lng": spot.coordinate.longitude, "poi": poi])
            if out.count == 5 { break }
        }
        return out
    }

    /// What is at this spot, for naming a place inside a city: the sight (Louvre Museum), else the street or the
    /// neighbourhood, with the town as its area. Needs a connection; nil when Apple Maps doesn't answer.
    private static func spot(lat: Double, lng: Double) async -> [String: Any]? {
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lng)).first else { return nil }
        let name = mark.areasOfInterest?.first ?? mark.subLocality ?? mark.thoroughfare ?? mark.locality ?? mark.name
        guard let name, !name.isEmpty else { return nil }
        let area = [mark.locality, mark.administrativeArea].compactMap { $0 }.first { $0 != name } ?? ""
        return ["name": name, "area": area, "country": mark.country ?? "", "cc": mark.isoCountryCode ?? ""]
    }

    /// The share sheet with the video: Instagram, TikTok, WhatsApp, AirDrop, Messages… whatever is on the phone.
    /// Returns nil once it was sent somewhere, "cancelled" when closed, otherwise what went wrong.
    @MainActor private static func share(_ url: URL) async -> String? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { return "no window" }
        while let next = top.presentedViewController { top = next }
        return await withCheckedContinuation { done in
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.completionWithItemsHandler = { _, completed, _, error in
                done.resume(returning: error?.localizedDescription ?? (completed ? nil : "cancelled"))
            }
            sheet.popoverPresentationController?.sourceView = top.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
            top.present(sheet, animated: true)
        }
    }

    private func cleanUp() {
        try? handle?.close()
        handle = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
}
