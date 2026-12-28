import MapKit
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

    /// The Web Mercator tile z/x/y (the same scheme as the bundled tiles) as JPEG data, or nil. The page reads it as a
    /// plain file, travelmap://localhost/tile/z/x/y.jpg (see BundledFiles). A tile being fetched is fetched once.
    /// `kind`: "satellite" (from level 6, below which the app has its own map), "hybrid" (satellite with roads and
    /// names) or "standard" (the street map), both from level 0.
    static func tile(z: Int, x: Int, y: Int, kind: String = "satellite") async -> Data? {
        let kind = ["hybrid", "standard"].contains(kind) ? kind : "satellite"
        guard ((kind == "satellite" ? 6 : 0)...18).contains(z), x >= 0, y >= 0, x < 1 << z, y < 1 << z else { return nil }
        let key = "\(kind)_\(z)_\(x)_\(y)"
        if let hit = memory.object(forKey: key as NSString) { return hit as Data }
        return await inFlight.run(key) {
            let file = folder.appendingPathComponent(key + ".jpg")
            if let data = try? Data(contentsOf: file) { return keep(data, key) }
            await gate.enter()
            defer { Task { await gate.leave() } }
            guard let data = await snapshot(z: z, x: x, y: y, kind: kind) else { return nil }
            try? data.write(to: file)
            return keep(data, key)
        }
    }

    /// Fetches these tiles ("z_x_y", in the order they will be drawn) ahead of a video export, a few at a time, so
    /// the drawing rarely has to wait for one. A new list replaces the one being fetched; an empty list stops.
    /// Only while a video is being made: Apple's terms allow map data to be fetched and kept only temporarily, as
    /// the use needs it, so nothing is fetched before Make video is tapped and nothing is kept after the app quits.
    @MainActor static func warm(_ keys: [String], kind: String = "satellite") {
        warming?.cancel()
        let tiles = keys.prefix(900).compactMap { k -> (Int, Int, Int)? in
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
                        group.addTask { _ = await tile(z: z, x: x, y: y, kind: kind) }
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
    private static func snapshot(z: Int, x: Int, y: Int, kind: String) async -> Data? {
        guard let cg = await snapshotImage(z: z, x: x, y: y, kind: kind) else { return nil }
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

    @MainActor private static func snapshotImage(z: Int, x: Int, y: Int, kind: String) async -> CGImage? {
        let world = MKMapRect.world, side = world.size.width / Double(1 << z), pad = 0.125
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: world.origin.x + (Double(x) - pad) * side, y: world.origin.y + (Double(y) - pad) * side,
                                    width: side * (1 + 2 * pad), height: side * (1 + 2 * pad))
        options.size = CGSize(width: Double(size) * (1 + 2 * pad), height: Double(size) * (1 + 2 * pad))
        switch kind {
        case "hybrid":
            let c = MKHybridMapConfiguration(elevationStyle: .flat)
            c.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = c
        case "standard":
            let c = MKStandardMapConfiguration(elevationStyle: .flat)
            c.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = c
        default:
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        }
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
        request.source = MapPlace.item(at: CLLocation(latitude: a[0], longitude: a[1]))
        request.destination = MapPlace.item(at: CLLocation(latitude: b[0], longitude: b[1]))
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

/// A place from Apple Maps in the few parts the app uses. iOS 26 replaced placemarks and CLGeocoder with
/// MKMapItem's address and MKGeocodingRequest; earlier iOS versions still need the old ones, which are only used there.
struct MapPlace {
    var name: String?
    var location: CLLocation
    var street: String?
    var town: String?
    var region: String?
    var country: String?
    var cc: String?
    var poi = false

    init(_ item: MKMapItem) {
        if #available(iOS 26, *) { self.init(modern: item); return }
        let (mark, c) = Legacy.placemark(of: item)
        self.init(mark, name: item.name, poi: item.pointOfInterestCategory != nil,
                  location: mark.location ?? CLLocation(latitude: c.latitude, longitude: c.longitude))
    }

    @available(iOS 26, *)
    private init(modern item: MKMapItem) {
        name = item.name
        poi = item.pointOfInterestCategory != nil
        location = item.location
        let rep = item.addressRepresentations
        town = rep?.cityName
        region = rep?.cityWithContext(.full).flatMap { $0 == rep?.cityName ? nil : $0 }
        country = rep?.regionName
        cc = rep?.region?.identifier
        street = item.address?.shortAddress.flatMap { $0.components(separatedBy: ",").first }
    }

    private init(_ mark: CLPlacemark, name: String?, poi: Bool, location: CLLocation) {
        self.name = name
        self.poi = poi
        self.location = location
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        self.street = street.isEmpty ? nil : street
        town = mark.locality ?? mark.subLocality
        region = mark.administrativeArea
        country = mark.country
        cc = mark.isoCountryCode
    }

    /// Places for an address or a place name.
    static func geocode(_ text: String) async -> [MapPlace] {
        if #available(iOS 26, *) {
            return ((try? await MKGeocodingRequest(addressString: text)?.mapItems) ?? []).map { MapPlace($0) }
        }
        return await Legacy.geocode(text).compactMap { mark in
            mark.location.map { MapPlace(mark, name: mark.name, poi: !(mark.areasOfInterest ?? []).isEmpty, location: $0) }
        }
    }

    /// What is at a spot: its street, town and country.
    static func reverse(_ spot: CLLocation) async -> MapPlace? {
        if #available(iOS 26, *) {
            return (try? await MKReverseGeocodingRequest(location: spot)?.mapItems)?.first.map { MapPlace($0) }
        }
        guard let mark = await Legacy.reverse(spot) else { return nil }
        return MapPlace(mark, name: mark.areasOfInterest?.first, poi: false, location: spot)
    }

    /// A map item at a spot, for directions.
    static func item(at spot: CLLocation) -> MKMapItem {
        if #available(iOS 26, *) { return MKMapItem(location: spot, address: nil) }
        return Legacy.item(at: spot.coordinate)
    }
}

/// The calls iOS 26 deprecated, for iOS 17 to 18 only. Reached through a protocol, so a build for iOS 26 and later,
/// where they never run, shows no deprecation warnings.
private protocol LegacyMaps {
    static func placemark(of item: MKMapItem) -> (CLPlacemark, CLLocationCoordinate2D)
    static func geocode(_ text: String) async -> [CLPlacemark]
    static func reverse(_ spot: CLLocation) async -> CLPlacemark?
    static func item(at c: CLLocationCoordinate2D) -> MKMapItem
}

private enum LegacyImpl: LegacyMaps {
    @available(iOS, deprecated: 26.0)
    static func placemark(of item: MKMapItem) -> (CLPlacemark, CLLocationCoordinate2D) { (item.placemark, item.placemark.coordinate) }
    @available(iOS, deprecated: 26.0)
    static func geocode(_ text: String) async -> [CLPlacemark] { (try? await CLGeocoder().geocodeAddressString(text)) ?? [] }
    @available(iOS, deprecated: 26.0)
    static func reverse(_ spot: CLLocation) async -> CLPlacemark? { try? await CLGeocoder().reverseGeocodeLocation(spot).first }
    @available(iOS, deprecated: 26.0)
    static func item(at c: CLLocationCoordinate2D) -> MKMapItem { MKMapItem(placemark: MKPlacemark(coordinate: c)) }
}

private let Legacy: LegacyMaps.Type = LegacyImpl.self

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
