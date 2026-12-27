import MapKit
import UIKit

/// Close-up map for journeys inside a town: Apple Maps satellite tiles past the bundled map's level 5, and routes that
/// follow the streets. Both need a connection; when there is none the page keeps the bundled map and roads.
/// Tiles are kept only for this run of the app, in memory and in a temporary folder that is emptied the first time it is used in each run.
enum MapDetail {
    static let size = 512 // pixels per tile
    private static let gate = Gate(6) // snapshots at once
    private static let memory: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.totalCostLimit = 48 << 20
        return c
    }()
    private static let folder: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-tiles", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The Web Mercator tile z/x/y (the same scheme as the bundled tiles) as a base64 JPEG, or nil.
    static func tile(z: Int, x: Int, y: Int) async -> String? {
        guard (6...18).contains(z), x >= 0, y >= 0, x < 1 << z, y < 1 << z else { return nil }
        let key = "\(z)_\(x)_\(y)", file = folder.appendingPathComponent(key + ".jpg")
        if let hit = memory.object(forKey: key as NSString) { return hit as String }
        if let data = try? Data(contentsOf: file) { return keep(data, key) }
        await gate.enter()
        defer { Task { await gate.leave() } }
        guard let data = await snapshot(z: z, x: x, y: y) else { return nil }
        try? data.write(to: file)
        return keep(data, key)
    }

    private static func keep(_ data: Data, _ key: String) -> String {
        let text = data.base64EncodedString()
        memory.setObject(text as NSString, forKey: key as NSString, cost: text.utf8.count)
        return text
    }

    /// Snapshots carry an Apple Maps logo in a corner, so a wider area is taken and only the middle is kept:
    /// the logo falls in the margin, and the credit is drawn once on the video instead. The snapshot comes at the
    /// screen's scale whatever is asked, so the middle is redrawn at exactly `size` pixels.
    @MainActor private static func snapshot(z: Int, x: Int, y: Int) async -> Data? {
        let world = MKMapRect.world, side = world.size.width / Double(1 << z), pad = 0.125
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: world.origin.x + (Double(x) - pad) * side, y: world.origin.y + (Double(y) - pad) * side,
                                    width: side * (1 + 2 * pad), height: side * (1 + 2 * pad))
        options.size = CGSize(width: Double(size) * (1 + 2 * pad), height: Double(size) * (1 + 2 * pad))
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        options.traitCollection = UITraitCollection { $0.displayScale = 1; $0.userInterfaceStyle = .light }
        var shot = try? await MKMapSnapshotter(options: options).start()
        if shot == nil { shot = try? await MKMapSnapshotter(options: options).start() }
        guard let cg = shot?.image.cgImage else { return nil }
        let k = Double(cg.width) / (1 + 2 * pad), m = k * pad
        guard let middle = cg.cropping(to: CGRect(x: m, y: m, width: k, height: k).integral) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let out = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            UIImage(cgImage: middle).draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return out.jpegData(compressionQuality: 0.85)
    }

    /// The street route from a to b ([lat, lng] each), by car ("drive") or on foot ("walk"), as
    /// ["path": [lng, lat, lng, lat, ...], "km": Double], or nil when Apple Maps has none.
    static func route(from a: [Double], to b: [Double], how: String) async -> [String: Any]? {
        guard a.count == 2, b.count == 2 else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: a[0], longitude: a[1])))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: b[0], longitude: b[1])))
        request.transportType = how == "walk" ? .walking : .automobile
        guard let found = try? await MKDirections(request: request).calculate(), let best = found.routes.first else { return nil }
        let line = best.polyline, n = line.pointCount, step = max(1, n / 3000)
        guard n >= 2 else { return nil }
        var path: [Double] = []
        path.reserveCapacity(2 * (n / step + 2))
        let points = line.points()
        for i in stride(from: 0, to: n, by: step) { let c = points[i].coordinate; path += [c.longitude, c.latitude] }
        if (n - 1) % step != 0 { let c = points[n - 1].coordinate; path += [c.longitude, c.latitude] }
        return ["path": path, "km": best.distance / 1000]
    }
}

extension MapDetail {
    /// A street-level picture at this spot from Apple Maps Look Around, as ["data": base64 JPEG, "credit": String],
    /// or nil where Look Around has no imagery (it covers only some cities).
    static func lookAround(lat: Double, lng: Double) async -> [String: Any]? {
        let spot = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        guard CLLocationCoordinate2DIsValid(spot), let image = await lookAroundImage(spot),
              let data = image.jpegData(compressionQuality: 0.88) else { return nil }
        return ["data": data.base64EncodedString(), "credit": "Street view: Apple Maps Look Around"]
    }

    /// Look Around imagery is taken along roads, so a pin in a square or a building often has none of its own.
    /// The pin is tried first, then rings of points 50, 100 and 150 m around it, nearest first.
    private static func nearestScene(_ spot: CLLocationCoordinate2D) async -> MKLookAroundScene? {
        if let scene = await scene(at: spot) { return scene }
        for r in [50.0, 100, 150] {
            let ring = (0..<8).map { i -> CLLocationCoordinate2D in
                let a = Double(i) * .pi / 4
                return CLLocationCoordinate2D(latitude: spot.latitude + r * cos(a) / 111_320,
                                              longitude: spot.longitude + r * sin(a) / (111_320 * max(0.01, cos(spot.latitude * .pi / 180))))
            }
            let found = await withTaskGroup(of: (Int, MKLookAroundScene?).self) { group in
                for (i, c) in ring.enumerated() { group.addTask { (i, await scene(at: c)) } }
                var best: (Int, MKLookAroundScene)?
                for await (i, s) in group { if let s, best == nil || i < best!.0 { best = (i, s) } }
                return best?.1
            }
            if let found { return found }
        }
        return nil
    }

    @MainActor private static func scene(at c: CLLocationCoordinate2D) async -> MKLookAroundScene? {
        try? await MKLookAroundSceneRequest(coordinate: c).scene
    }

    @MainActor private static func lookAroundImage(_ spot: CLLocationCoordinate2D) async -> UIImage? {
        guard let scene = await nearestScene(spot) else { return nil }
        let options = MKLookAroundSnapshotter.Options()
        options.size = CGSize(width: 1600, height: 1200)
        options.traitCollection = UITraitCollection { $0.displayScale = 1 }
        options.pointOfInterestFilter = .excludingAll
        return try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot.image
    }
}

/// Lets only so many tasks through at once.
private actor Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }
    func enter() async {
        if free > 0 { free -= 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func leave() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}
