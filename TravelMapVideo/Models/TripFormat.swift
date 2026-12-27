import Foundation

/// Readable text for trips: dates, counts and video lengths.
enum TripFormat {
    /// "Mar 1 – 15, 2027". Trip days are kept as noon UTC, so they are shown in UTC to keep the same day.
    static func dates(_ doc: TripDoc) -> String? {
        guard let range = doc.dateRange else { return nil }
        let f = DateIntervalFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: range.lowerBound, to: range.upperBound)
    }

    static func places(_ n: Int) -> String { n == 1 ? "1 place" : "\(n) places" }
    static func photos(_ n: Int) -> String { n == 1 ? "1 photo" : "\(n) photos" }

    /// "1:05" for 65 seconds.
    static func duration(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// "1 minute 5 seconds", for VoiceOver.
    static func spokenDuration(_ seconds: Double) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = [.minute, .second]
        return f.string(from: max(0, seconds.rounded(.down))) ?? duration(seconds)
    }

    /// A day kept as noon UTC, as the same calendar day in this phone's time zone (for date pickers).
    static func localDay(fromMilliseconds ms: Double) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: ms / 1000))
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        return local.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? Date()
    }

    /// "2027-03-12" from the renderer, as a local day.
    static func localDay(fromISO text: String) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = .current
        return local.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
