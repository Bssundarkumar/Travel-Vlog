import Foundation

/// A photo of a famous place from its Wikipedia article, with the credit its licence asks for.
/// Only freely licensed pictures (Creative Commons or public domain) are used. Nothing is sent but the place's name and position.
enum Landmark {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpAdditionalHeaders = ["User-Agent": "TravelVlog/1.0 (iOS app; travel map video maker)"]
        return URLSession(configuration: c)
    }()

    /// ["data": base64 JPEG, "credit": "Photo: …"], or nil when there is no fitting free photo.
    static func photo(name: String, lat: Double, lng: Double) async -> [String: Any]? {
        guard let file = await articleImage(name: name, lat: lat, lng: lng),
              let info = await imageInfo(file),
              let (data, response) = try? await session.data(from: info.url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1000 else { return nil }
        return ["data": data.base64EncodedString(), "credit": info.credit]
    }

    /// The lead image of the Wikipedia article about this spot: an article within 400 m whose title shares a word with the name.
    private static func articleImage(name: String, lat: Double, lng: Double) async -> String? {
        var u = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        u.queryItems = [.init(name: "action", value: "query"), .init(name: "format", value: "json"),
                        .init(name: "generator", value: "geosearch"), .init(name: "ggscoord", value: "\(lat)|\(lng)"),
                        .init(name: "ggsradius", value: "400"), .init(name: "ggslimit", value: "20"),
                        .init(name: "prop", value: "pageimages"), .init(name: "piprop", value: "name")]
        guard let json = await get(u.url!), let pages = (json["query"] as? [String: Any])?["pages"] as? [String: Any] else { return nil }
        let want = words(name)
        guard !want.isEmpty else { return nil }
        let hits = pages.values.compactMap { $0 as? [String: Any] }.compactMap { page -> (Int, Int, String)? in
            guard let title = page["title"] as? String, let image = page["pageimage"] as? String else { return nil }
            let shared = want.intersection(words(title)).count
            return shared > 0 ? (shared, -(page["index"] as? Int ?? 99), image) : nil
        }
        return hits.max { ($0.0, $0.1) < ($1.0, $1.1) }?.2
    }

    private static func imageInfo(_ file: String) async -> (url: URL, credit: String)? {
        var u = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        u.queryItems = [.init(name: "action", value: "query"), .init(name: "format", value: "json"),
                        .init(name: "titles", value: "File:" + file), .init(name: "prop", value: "imageinfo"),
                        .init(name: "iiprop", value: "url|extmetadata"), .init(name: "iiurlwidth", value: "1280")]
        guard let json = await get(u.url!), let pages = (json["query"] as? [String: Any])?["pages"] as? [String: Any],
              let info = (pages.values.first as? [String: Any])?["imageinfo"] as? [[String: Any]], let first = info.first,
              let thumb = (first["thumburl"] as? String).flatMap(URL.init(string:)),
              let meta = first["extmetadata"] as? [String: Any] else { return nil }
        let value = { (key: String) in plain((meta[key] as? [String: Any])?["value"] as? String ?? "") }
        let licence = value("LicenseShortName")
        guard licence.range(of: #"^(CC|Public domain|PD)"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        var artist = value("Artist")
        if artist.count > 40 { artist = String(artist.prefix(38)) + "…" }
        let credit = (artist.isEmpty ? "Photo" : "Photo: " + artist) + ", " + licence + ", Wikimedia Commons"
        return (thumb, credit)
    }

    private static func get(_ url: URL) async -> [String: Any]? {
        guard let (data, _) = try? await session.data(from: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Lower-case words of 3+ letters, without accents or filler words, for matching a place name to an article title.
    private static func words(_ s: String) -> Set<String> {
        let skip: Set<String> = ["the", "and", "hotel", "les", "des", "del", "della", "von", "der", "place", "street", "road"]
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return Set(folded.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 3 && !skip.contains($0) })
    }

    /// Text from the HTML that Commons puts in its credit fields.
    private static func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'").replacingOccurrences(of: "&nbsp;", with: " ")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
