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
                MapDetail.warm((body["keys"] as? [String]) ?? [], kind: body["map"] as? String ?? "satellite")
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
    /// The geocoder is best at full addresses, the local search at named places, so both run; which comes first depends on the text.
    private static func places(_ query: String) async throws -> [[String: Any]] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 3 else { return [] }
        async let coded = MapPlace.geocode(q)
        async let found: [MapPlace] = {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = q
            request.resultTypes = [.address, .pointOfInterest]
            return ((try? await MKLocalSearch(request: request).start().mapItems) ?? []).map { MapPlace($0) }
        }()
        var out: [[String: Any]] = [], seen: [CLLocation] = []
        // a name (Buckingham Palace) finds the famous place first; an address (10 Downing Street) the geocoder's match
        let byAddress = q.rangeOfCharacter(from: .decimalDigits) != nil
        for place in byAddress ? await coded + found : await found + coded {
            let spot = place.location
            guard CLLocationCoordinate2DIsValid(spot.coordinate) else { continue }
            if let k = seen.firstIndex(where: { $0.distance(from: spot) < 60 }) { // same spot twice: keep the first, but a named place stays one
                if place.poi { out[k]["poi"] = true }
                continue
            }
            seen.append(spot)
            let name = place.name ?? place.street ?? place.town ?? q
            // street and town, else the wider area, each part once and without the place's own name or its country
            var parts = [place.street, place.town].compactMap { $0 }
            if parts.allSatisfy({ $0 == name }) { parts.append(place.region ?? "") }
            var seenPart = Set([name, place.country ?? ""])
            let area = parts.flatMap { $0.components(separatedBy: ", ") }.filter { !$0.isEmpty && seenPart.insert($0).inserted }.joined(separator: ", ")
            out.append(["name": name, "area": area, "country": place.country ?? "", "cc": place.cc ?? "",
                        "lat": spot.coordinate.latitude, "lng": spot.coordinate.longitude, "poi": place.poi])
            if out.count == 5 { break }
        }
        return out
    }

    /// What is at this spot, for naming a place inside a city: Apple Maps' name for it or the nearest sight within
    /// 150 m (the Louvre), else the street, with the town as its area. Needs a connection; nil when Apple Maps doesn't answer.
    private static func spot(lat: Double, lng: Double) async -> [String: Any]? {
        let here = CLLocation(latitude: lat, longitude: lng)
        let request = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: 150)
        var kinds: [MKPointOfInterestCategory] = [.museum, .park, .nationalPark, .beach, .theater, .stadium, .zoo, .aquarium,
                                                  .amusementPark, .university, .library, .marina]
        if #available(iOS 18, *) { kinds += [.landmark, .castle, .fortress, .nationalMonument] }
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: kinds) // sights, not the café on the corner
        let sights = ((try? await MKLocalSearch(request: request).start().mapItems) ?? []).map { MapPlace($0) }
        let sight = sights.filter { $0.name != nil }.min { $0.location.distance(from: here) < $1.location.distance(from: here) }
        // Apple Maps' own name for the spot when it is a place (Le Louvre), not an address (Calle de Alcalá, 67)
        let found = await MapPlace.reverse(here), named = found?.name.flatMap { $0.rangeOfCharacter(from: .decimalDigits) == nil ? $0 : nil }
        guard let place = found ?? sight, let name = named ?? sight?.name ?? place.street ?? place.town, !name.isEmpty else { return nil }
        let area = [place.town, place.region].compactMap { $0 }.first { $0 != name } ?? ""
        return ["name": name, "area": area, "country": place.country ?? "", "cc": place.cc ?? ""]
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
