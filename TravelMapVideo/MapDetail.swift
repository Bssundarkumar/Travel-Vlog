import MapKit
import Network
import UIKit

/// Close-up map for journeys inside a town: Apple Maps satellite tiles past the bundled map's level 5, and routes that
/// follow the streets. Both need a connection; when there is none the page keeps the bundled map and roads.
/// Tiles are kept only for this run of the app, in memory and in a temporary folder that is emptied the first time it is used in each run.
enum MapDetail {
    static let size = 512 // pixels per tile
    private static let gate = Gate(6) // snapshots at once
    private static let memory: NSCache<NSString, NSData> = {
        let c = NSCache<NSString, NSData>()
        c.totalCostLimit = 48 << 20
        return c
    }()
    private static let folder: URL = {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-tiles", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private static let inFlight = InFlight()
    @MainActor private static var warming: Task<Void, Never>?
    /// Whether the connection is Wi-Fi or similar, or mobile data (or a phone's hotspot).
    private static let network: NWPathMonitor = {
        let m = NWPathMonitor()
        m.start(queue: .global(qos: .utility))
        return m
    }()

    /// Starts watching the connection, so the first `warm(_:ahead:)` already knows what it is.
    static func start() { _ = network }

    /// The Web Mercator tile z/x/y (the same scheme as the bundled tiles) as JPEG data, or nil. The page reads it as a
    /// plain file, travelmap://localhost/tile/z/x/y.jpg (see BundledFiles). A tile being fetched is fetched once.
    static func tile(z: Int, x: Int, y: Int) async -> Data? {
        guard (6...18).contains(z), x >= 0, y >= 0, x < 1 << z, y < 1 << z else { return nil }
        let key = "\(z)_\(x)_\(y)"
        if let hit = memory.object(forKey: key as NSString) { return hit as Data }
        return await inFlight.run(key) {
            let file = folder.appendingPathComponent(key + ".jpg")
            if let data = try? Data(contentsOf: file) { return keep(data, key) }
            await gate.enter()
            defer { Task { await gate.leave() } }
            guard let data = await snapshot(z: z, x: x, y: y) else { return nil }
            try? data.write(to: file)
            return keep(data, key)
        }
    }

    /// Fetches these tiles ("z_x_y", in the order they will be drawn) ahead of a video export, a few at a time, so
    /// the drawing rarely has to wait for one. A new list replaces the one being fetched; an empty list stops.
    /// `ahead`: fetched before the export was asked for (the Video step is open). On mobile data only the first
    /// tiles are then fetched, so just looking at the step doesn't use a lot of data.
    @MainActor static func warm(_ keys: [String], ahead: Bool = false) {
        warming?.cancel()
        let path = network.currentPath, frugal = ahead && (path.status != .satisfied || path.isExpensive || path.isConstrained)
        let tiles = keys.prefix(frugal ? 60 : 900).compactMap { k -> (Int, Int, Int)? in
            let n = k.split(separator: "_").compactMap { Int($0) }
            return n.count == 3 ? (n[0], n[1], n[2]) : nil
        }
        guard !tiles.isEmpty else { warming = nil; return }
        warming = Task.detached(priority: .utility) {
            // four at a time, so the tiles the drawing asks for itself still find a free snapshot slot
            await withTaskGroup(of: Void.self) { group in
                var next = tiles.makeIterator(), running = 0
                while !Task.isCancelled {
                    while running < 4, let (z, x, y) = next.next() {
                        group.addTask { _ = await tile(z: z, x: x, y: y) }
                        running += 1
                    }
                    guard running > 0, await group.next() != nil else { break }
                    running -= 1
                }
                group.cancelAll()
            }
        }
    }

    private static func keep(_ data: Data, _ key: String) -> Data {
        memory.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        return data
    }

    /// Snapshots carry an Apple Maps logo in a corner, so a wider area is taken and only the middle is kept:
    /// the logo falls in the margin, and the credit is drawn once on the video instead. The snapshot comes at the
    /// screen's scale whatever is asked, so the middle is redrawn at exactly `size` pixels. Only the snapshot itself
    /// runs on the main thread; cropping and JPEG encoding happen in the background.
    private static func snapshot(z: Int, x: Int, y: Int) async -> Data? {
        guard let cg = await snapshotImage(z: z, x: x, y: y) else { return nil }
        let pad = 0.125, k = Double(cg.width) / (1 + 2 * pad), m = k * pad
        guard let middle = cg.cropping(to: CGRect(x: m, y: m, width: k, height: k).integral) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let out = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            UIImage(cgImage: middle).draw(in: CGRect(x: 0, y: 0, width: size, height: size))
        }
        return out.jpegData(compressionQuality: 0.85)
    }

    @MainActor private static func snapshotImage(z: Int, x: Int, y: Int) async -> CGImage? {
        let world = MKMapRect.world, side = world.size.width / Double(1 << z), pad = 0.125
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: world.origin.x + (Double(x) - pad) * side, y: world.origin.y + (Double(y) - pad) * side,
                                    width: side * (1 + 2 * pad), height: side * (1 + 2 * pad))
        options.size = CGSize(width: Double(size) * (1 + 2 * pad), height: Double(size) * (1 + 2 * pad))
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        options.traitCollection = UITraitCollection { $0.displayScale = 1; $0.userInterfaceStyle = .light }
        var shot = try? await MKMapSnapshotter(options: options).start()
        if shot == nil, !Task.isCancelled { shot = try? await MKMapSnapshotter(options: options).start() }
        return shot?.image.cgImage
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

/// Runs one fetch per key at a time: a second caller for the same tile waits for the first one's answer.
private actor InFlight {
    private var running: [String: Task<Data?, Never>] = [:]
    func run(_ key: String, _ work: @escaping @Sendable () async -> Data?) async -> Data? {
        if let t = running[key] { return await t.value }
        let t = Task { await work() }
        running[key] = t
        let value = await t.value
        running[key] = nil
        return value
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
