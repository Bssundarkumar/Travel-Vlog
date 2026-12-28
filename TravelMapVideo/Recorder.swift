import CoreLocation
import Foundation

/// Records where the phone goes during a trip, also while the app is in the background, so the video can follow the
/// real route. Points go straight to a file ("seconds,lat,lng,altitude" per line; the altitude, in metres above sea level,
/// is left out when the GPS can't tell it within 30 m), so nothing is lost if iOS ends the app;
/// recording picks up again the next time the app opens. Times are local wall-clock seconds, like photo times.
/// The Apple Watch app uses this same file, so a journey recorded on the watch reaches the iPhone in the same format
/// (see PhoneLink and WatchLink).
@MainActor
final class Recorder: NSObject, CLLocationManagerDelegate {
    static let shared = Recorder()

    private let manager = CLLocationManager()
    let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("trip-track.csv")
    private var last: CLLocation?
    private var count = 0
    private var km = 0.0
    private var started: Double?
    /// On foot or on a bicycle the GPS is finer, so the line follows a trail's bends; in a car or a train it goes back to
    /// the coarser setting, which uses less battery.
    private var fine = false
    /// Metres climbed so far, from the GPS heights: smoothed, and a rise counts once it is 3 m or more.
    private var up = 0.0
    private var lastAt: Double?
    private var height: Double?
    private var floor: Double?

    /// What is being recorded, chosen when it starts: "road" (a trip by any means), "hike" or "bike". A hike or a ride
    /// keeps the finer GPS throughout and makes every journey on foot or by bicycle (see fromTrack in web/app.js).
    var kind: String { borrowed?.kind ?? UserDefaults.standard.string(forKey: "recordingKind") ?? "road" }
    /// A journey from the Apple Watch that `points()` and `kind` read while a trip is made from it, instead of this
    /// device's own recording, which stays as it is.
    private var borrowed: (url: URL, kind: String)?
    private var outdoors: Bool { kind == "hike" || kind == "bike" }
    private var waiting: CheckedContinuation<Void, Never>?

    var isOn: Bool { UserDefaults.standard.bool(forKey: "recording") }

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .otherNavigation
        setFine(false)
        #if os(iOS)
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        #endif
        reload()
        if isOn { begin() }                   // the app was ended while recording: carry on
    }

    /// Starts recording; false when the person said no to location.
    func start(kind: String? = nil) async -> Bool {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { c in waiting = c; manager.requestWhenInUseAuthorization() }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else { return false }
        if !isOn {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data().write(to: file)
            last = nil; count = 0; km = 0; started = Self.now(); up = 0; height = nil; floor = nil; lastAt = nil
            UserDefaults.standard.set(["hike", "bike"].contains(kind ?? "") ? kind : "road", forKey: "recordingKind")
            setFine(outdoors)
            UserDefaults.standard.set(started, forKey: "recordingStarted")
        }
        UserDefaults.standard.set(true, forKey: "recording")
        begin()
        return true
    }

    func stop() {
        UserDefaults.standard.set(false, forKey: "recording")
        manager.allowsBackgroundLocationUpdates = false
        manager.stopUpdatingLocation()
    }

    func clear() { stop(); try? FileManager.default.removeItem(at: file); last = nil; count = 0; km = 0; started = nil; up = 0; height = nil; floor = nil; lastAt = nil }

    func status() -> [String: Any] {
        ["on": isOn, "points": count, "km": (km * 10).rounded() / 10, "since": started ?? 0, "kind": kind, "up": up.rounded(), "last": lastAt ?? 0,
         "allowed": manager.authorizationStatus != .denied && manager.authorizationStatus != .restricted]
    }

    /// Marks a point without a known altitude in `points()`.
    static let noAltitude = -100_000.0

    /// Every point so far, flat: [seconds, lat, lng, altitude, seconds, lat, lng, altitude, ...], with `noAltitude` where
    /// it isn't known (also for recordings made before altitudes were kept).
    func points() -> [Double] {
        guard let text = try? String(contentsOf: borrowed?.url ?? file, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").flatMap { line -> [Double] in
            let v = line.split(separator: ",", omittingEmptySubsequences: false).map { Double($0) }
            guard v.count >= 3, let t = v[0], let lat = v[1], let lng = v[2] else { return [] }
            return [t, lat, lng, (v.count > 3 ? v[3] : nil) ?? Self.noAltitude]
        }
    }

    /// Makes `points()` and `kind` read another recording (a journey from the Apple Watch) until `release()`.
    func borrow(_ url: URL, kind: String) { borrowed = (url, ["hike", "bike"].contains(kind) ? kind : "road") }
    func release() { borrowed = nil }

    /// Fine: about 10 m accuracy and a point every 15 m. Coarse: about 100 m and a point every 60 m. None while standing still.
    private func setFine(_ on: Bool) {
        fine = on
        manager.desiredAccuracy = on ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyHundredMeters
        manager.distanceFilter = on ? 15 : 60
    }

    private func begin() {
        manager.activityType = outdoors ? .fitness : .otherNavigation
        if outdoors { setFine(true) }
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    private func reload() {
        let p = points(); count = p.count / 4; km = 0; up = 0; height = nil; floor = nil; lastAt = nil
        started = UserDefaults.standard.object(forKey: "recordingStarted") as? Double
        var prev: CLLocation?
        for i in stride(from: 0, to: p.count, by: 4) {
            let here = CLLocation(latitude: p[i + 1], longitude: p[i + 2])
            if let prev { km += here.distance(from: prev) / 1000 }
            if p[i + 3] > Self.noAltitude { climb(p[i + 3]) }
            lastAt = p[i]
            prev = here
        }
        last = prev
    }

    /// Adds a height to the running climb: averaged with the ones before (GPS heights wobble by a few metres), and a rise
    /// counted once it is 3 m above the lowest point since the last one counted.
    private func climb(_ altitude: Double) {
        let h = height.map { $0 * 0.75 + altitude * 0.25 } ?? altitude
        height = h
        guard let low = floor else { floor = h; return }
        if h - low >= 3 { up += h - low; floor = h } else if h < low { floor = h }
    }

    private static func now(_ date: Date = Date()) -> Double {
        date.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: date))
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for loc in locations where loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy < 200 {
                // a remembered fix from before the recording began (where the device last was) is not part of the route
                if let started, Self.now(loc.timestamp) < started - 5 { continue }
                // walking or cycling (up to about 30 km/h) turns the finer GPS on; driving (over about 45 km/h) turns it off
                if loc.speed >= 0 && !outdoors {
                    if !fine && loc.speed > 0.5 && loc.speed < 8.5 { setFine(true) } else if fine && loc.speed > 12.5 { setFine(false) }
                }
                // on foot a point must be further from the last one than the GPS can be wrong, so standing still adds no zigzags
                if let last, loc.distance(from: last) < (fine ? max(15, loc.horizontalAccuracy) : 40) { continue }
                if let last { km += loc.distance(from: last) / 1000 }
                last = loc; count += 1; lastAt = Self.now(loc.timestamp)
                let known = loc.verticalAccuracy > 0 && loc.verticalAccuracy < 30
                if known { climb(loc.altitude) }
                let alt = known ? String(format: "%.1f", loc.altitude) : ""
                let line = String(format: "%.0f,%.6f,%.6f,", Self.now(loc.timestamp), loc.coordinate.latitude, loc.coordinate.longitude) + alt + "\n"
                if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in waiting?.resume(); waiting = nil }
    }
}
