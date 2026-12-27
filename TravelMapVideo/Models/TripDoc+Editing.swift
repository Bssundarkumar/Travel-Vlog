import Foundation

/// Edits made by the native screens. They keep the renderer's rule of one vehicle per journey.
extension TripDoc {
    static func blank(unit: String = "km", shape: String = "tall") -> TripDoc {
        var d = TripDoc()
        d.unit = unit
        d.shape = shape
        return d
    }

    var placedStops: [Stop] { stops.filter(\.isPlaced) }
    var isEmpty: Bool { placedStops.isEmpty && shots.isEmpty && title.isEmpty }
    var photoCount: Int { stops.reduce(0) { $0 + $1.photos.count } + shots.count }
    var allPhotoIDs: Set<String> { Set(stops.flatMap(\.photos) + shots.map(\.id)) }

    /// Places where the trip stops (not those it only passes through).
    var destinationCount: Int { stops.enumerated().filter { $0.element.isPlaced && !isPassThrough($0.offset) }.count }

    func isPassThrough(_ i: Int) -> Bool { i > 0 && i < stops.count - 1 && stops[i].via }

    /// "Lisbon → Athens", or nil before two places are chosen.
    var routeName: String? {
        let named = placedStops.map(\.name).filter { !$0.isEmpty }
        guard let first = named.first, let last = named.last, named.count > 1 else { return named.first }
        return "\(first) → \(last)"
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? (routeName ?? "New trip") : t
    }

    /// First and last day of the trip, from the places' dates.
    var dateRange: ClosedRange<Date>? {
        let days = stops.compactMap(\.at).sorted()
        guard let a = days.first, let b = days.last else { return nil }
        return Date(timeIntervalSince1970: a / 1000)...Date(timeIntervalSince1970: b / 1000)
    }

    mutating func insertStop(at index: Int) {
        let i = min(max(index, 1), stops.count)
        stops.insert(Stop(), at: i)
        modes.insert(modes[min(i - 1, modes.count - 1)], at: min(i, modes.count))
        normalizeModes()
        sample = false
    }

    mutating func removeStop(at index: Int) {
        guard stops.indices.contains(index), stops.count > 2 else { return }
        stops.remove(at: index)
        modes.remove(at: min(index, modes.count - 1))
        normalizeModes()
        sample = false
    }

    mutating func moveStops(from source: IndexSet, to destination: Int) {
        stops.move(fromOffsets: source, toOffset: destination)
        if let i = stops.indices.first, stops[i].via { stops[i].via = false }
        if let i = stops.indices.last, stops[i].via { stops[i].via = false }
        sample = false
    }

    mutating func setPlace(_ place: Place, at index: Int) {
        guard stops.indices.contains(index) else { return }
        let old = stops[index]
        var next = Stop(place: place, keeping: old)
        // a Wikipedia photo belongs to the old place; your own photos stay
        if old.name != place.name { next.photos = old.photos.filter { credits[$0] == nil } }
        stops[index] = next
        sample = false
    }

    /// Sets a place's day (noon UTC, like the renderer), or clears it.
    mutating func setDay(_ day: Date?, at index: Int) {
        guard stops.indices.contains(index) else { return }
        if let day {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            let parts = cal.dateComponents([.year, .month, .day], from: day)
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC")!
            let noon = utc.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? day
            stops[index].at = noon.timeIntervalSince1970 * 1000
            stops[index].atSet = true
        } else {
            stops[index].at = nil
            stops[index].atSet = nil
        }
        sample = false
    }

    mutating func setMode(_ mode: TravelMode, forLeg leg: Int) {
        guard modes.indices.contains(leg) else { return }
        modes[leg] = mode.rawValue
        sample = false
    }

    mutating func removePhoto(_ id: String) {
        for i in stops.indices { stops[i].photos.removeAll { $0 == id } }
        shots.removeAll { $0.id == id }
        captions[id] = nil
        sample = false
    }

    mutating func movePhoto(_ id: String, inStop index: Int, by offset: Int) {
        guard stops.indices.contains(index), let from = stops[index].photos.firstIndex(of: id) else { return }
        let to = from + offset
        guard stops[index].photos.indices.contains(to) else { return }
        stops[index].photos.swapAt(from, to)
    }

    /// Moves a photo from the road to a place (each place holds up to 5 photos, as in the renderer).
    @discardableResult
    mutating func assignShot(_ id: String, toStop index: Int) -> Bool {
        guard stops.indices.contains(index), stops[index].photos.count < 5 else { return false }
        shots.removeAll { $0.id == id }
        stops[index].photos.append(id)
        return true
    }

    mutating func setCaption(_ text: String, for id: String) {
        let t = String(text.prefix(40))
        captions[id] = t.trimmingCharacters(in: .whitespaces).isEmpty ? nil : t
    }
}
