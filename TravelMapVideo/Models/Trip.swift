import CoreLocation
import Foundation

/// One saved trip. `doc` is exactly the trip the renderer reads (the shape of `clean()` in web/app.js),
/// so the same JSON goes to the page, to disk, and back without translation.
struct Trip: Codable, Identifiable, Equatable {
    var id: UUID
    var created: Date
    var updated: Date
    var doc: TripDoc

    init(id: UUID = UUID(), doc: TripDoc) {
        self.id = id
        created = Date()
        updated = created
        self.doc = doc
    }
}

/// The trip as the renderer knows it. Field names and units match web/app.js: times are milliseconds since 1970,
/// a stop's date is noon UTC of the local day, photos are ids of pictures kept in the page's photo store.
struct TripDoc: Codable, Equatable {
    var title = ""
    var unit = "km"
    var pace = "normal"
    var color = "#ff4b2e"
    var style = "classic"
    var shape = "tall"
    /// How the photos at a place come and go: "stack", "fade", "slide", "flip", "drop", "circle" or "collage" (Engine.REVEALS in web/engine.js).
    var reveal = "stack"
    var sample = false
    /// Shows the traveller's photo (Settings > Your photo) above the vehicle. Off unless chosen for this trip.
    var face = false
    var built = false
    var recorded = false
    var stops: [Stop] = [Stop(), Stop()]
    var modes: [String] = ["car"]
    var shots: [Shot] = []
    var tracks: JSONValue?
    var captions: [String: String] = [:]
    var times: [String: Double] = [:]
    var credits: [String: String] = [:]
    /// The map: "satellite", "hybrid" (satellite with roads and names) or "standard" (the street map).
    var map = "satellite"
    /// The video's length in seconds, when one was chosen; nil lets the pace decide.
    var len: Double?
    /// A recorded "hike" or "bike" ride: hiking signs and the whole route's heights on the end card. Nil otherwise.
    var kind: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "km"
        pace = try c.decodeIfPresent(String.self, forKey: .pace) ?? "normal"
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#ff4b2e"
        style = try c.decodeIfPresent(String.self, forKey: .style) ?? "classic"
        shape = try c.decodeIfPresent(String.self, forKey: .shape) ?? "tall"
        reveal = try c.decodeIfPresent(String.self, forKey: .reveal) ?? "stack"
        sample = try c.decodeIfPresent(Bool.self, forKey: .sample) ?? false
        face = try c.decodeIfPresent(Bool.self, forKey: .face) ?? false
        built = try c.decodeIfPresent(Bool.self, forKey: .built) ?? false
        recorded = try c.decodeIfPresent(Bool.self, forKey: .recorded) ?? false
        stops = try c.decodeIfPresent([Stop].self, forKey: .stops) ?? [Stop(), Stop()]
        modes = try c.decodeIfPresent([String].self, forKey: .modes) ?? []
        shots = try c.decodeIfPresent([Shot].self, forKey: .shots) ?? []
        tracks = try c.decodeIfPresent(JSONValue.self, forKey: .tracks)
        captions = try c.decodeIfPresent([String: String].self, forKey: .captions) ?? [:]
        times = try c.decodeIfPresent([String: Double].self, forKey: .times) ?? [:]
        credits = try c.decodeIfPresent([String: String].self, forKey: .credits) ?? [:]
        len = try c.decodeIfPresent(Double.self, forKey: .len)
        map = try c.decodeIfPresent(String.self, forKey: .map) ?? "satellite"
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        if stops.count < 2 { stops += Array(repeating: Stop(), count: 2 - stops.count) }
        normalizeModes()
    }

    /// The renderer needs exactly one vehicle per journey.
    mutating func normalizeModes() {
        let need = max(1, stops.count - 1)
        if modes.count > need { modes.removeLast(modes.count - need) }
        while modes.count < need { modes.append(modes.last ?? "car") }
    }
}

struct Stop: Codable, Equatable {
    var name = ""
    var area = ""
    var cc = ""
    var country = ""
    var lat: Double?
    var lng: Double?
    /// Milliseconds since 1970, noon UTC of the day, when set by hand; otherwise the earliest photo time.
    var at: Double?
    var atSet: Bool?
    var via = false
    var photos: [String] = []

    init() {}

    init(place: Place, keeping old: Stop) {
        name = place.name
        area = place.area
        cc = place.cc
        country = place.country
        lat = place.lat
        lng = place.lng
        at = old.at
        atSet = old.atSet
        via = old.via
        photos = old.photos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        area = try c.decodeIfPresent(String.self, forKey: .area) ?? ""
        cc = try c.decodeIfPresent(String.self, forKey: .cc) ?? ""
        country = try c.decodeIfPresent(String.self, forKey: .country) ?? ""
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try c.decodeIfPresent(Double.self, forKey: .lng)
        at = try c.decodeIfPresent(Double.self, forKey: .at)
        atSet = try c.decodeIfPresent(Bool.self, forKey: .atSet)
        via = try c.decodeIfPresent(Bool.self, forKey: .via) ?? false
        photos = try c.decodeIfPresent([String].self, forKey: .photos) ?? []
    }

    var isPlaced: Bool { lat != nil && lng != nil }
    var coordinate: CLLocationCoordinate2D? {
        guard let lat, let lng else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
}

/// A photo from the road, placed along the route by the location saved in it.
struct Shot: Codable, Equatable {
    var id: String
    var at: Double?
    var lat: Double?
    var lng: Double?
}

/// A search result: a town from the bundled place list, or an address or landmark from Apple Maps.
struct Place: Codable, Equatable, Identifiable {
    var name: String
    var area = ""
    var cc = ""
    var country = ""
    var lat: Double
    var lng: Double
    var poi: Bool?
    var sub: String?

    var id: String { "\(name)|\(lat)|\(lng)" }
}
