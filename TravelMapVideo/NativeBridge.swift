import MapKit
import Photos
import UIKit
import WebKit

/// The things the page cannot do by itself: save a video to Photos, keep the screen on, and look up street addresses.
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
            case "places":
                return (try await Self.places(body["q"] as? String ?? ""), nil)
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
        let marks = await coded.map { ($0.name, $0) } + found.map { ($0.name, $0.placemark as CLPlacemark) }
        var out: [[String: Any]] = [], seen: [CLLocation] = []
        for (title, mark) in marks {
            guard let spot = mark.location, CLLocationCoordinate2DIsValid(spot.coordinate),
                  !seen.contains(where: { $0.distance(from: spot) < 60 }) else { continue }
            seen.append(spot)
            let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
            let name = title ?? (street.isEmpty ? mark.locality ?? q : street)
            var area = [street == name ? nil : street, mark.locality].compactMap { $0 }.filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
            if area.isEmpty { area = mark.administrativeArea ?? "" }
            out.append(["name": name, "area": area, "country": mark.country ?? "", "cc": mark.isoCountryCode ?? "",
                        "lat": spot.coordinate.latitude, "lng": spot.coordinate.longitude])
            if out.count == 5 { break }
        }
        return out
    }

    private func cleanUp() {
        try? handle?.close()
        handle = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
    }
}
