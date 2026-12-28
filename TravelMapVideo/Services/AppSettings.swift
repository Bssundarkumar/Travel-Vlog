import ImageIO
import Observation
import SwiftUI
import UIKit

/// The few preferences the app has, kept in UserDefaults.
@Observable
@MainActor
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { self == .system ? "Automatic" : self == .light ? "Light" : "Dark" }
        var colorScheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    }

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    /// "km" or "mi", for new trips.
    var unit: String { didSet { defaults.set(unit, forKey: "unit") } }
    /// "tall", "portrait" (4:5), "square" or "wide", for new trips.
    var shape: String { didSet { defaults.set(shape, forKey: "shape") } }
    /// The video's short side in pixels: 1080, 1440 or 2160 (4K). A phone that can't make it makes the next size down.
    var exportResolution: Int { didSet { defaults.set(exportResolution, forKey: "exportResolution") } }
    /// 30 or 60 frames per second.
    var exportFPS: Int { didSet { defaults.set(exportFPS, forKey: "exportFPS") } }

    /// The traveller's own photo, a small square JPEG shown in a circle above the vehicle on every trip's map and
    /// video. Kept as a file next to the trips; nil when none is set.
    var profilePhoto: Data? {
        didSet {
            if let profilePhoto { try? profilePhoto.write(to: Self.profileURL, options: .atomic) }
            else { try? FileManager.default.removeItem(at: Self.profileURL) }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    private static var profileURL: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profile-photo.jpg")
    }

    /// A picked photo made ready for the video: upright, centre-cropped to a square, 400 px, JPEG.
    nonisolated static func profileJPEG(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 900,
              ] as CFDictionary) else { return nil }
        let side = min(image.width, image.height)
        guard side > 0, let square = image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2,
                                                               width: side, height: side)) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: format).image { _ in
            UIImage(cgImage: square).draw(in: CGRect(x: 0, y: 0, width: 400, height: 400))
        }
        return out.jpegData(compressionQuality: 0.85)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        profilePhoto = try? Data(contentsOf: Self.profileURL)
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        unit = defaults.string(forKey: "unit") ?? (Locale.current.measurementSystem == .metric ? "km" : "mi")
        shape = defaults.string(forKey: "shape") ?? "tall"
        let res = defaults.integer(forKey: "exportResolution")
        exportResolution = [1080, 1440, 2160].contains(res) ? res : 1080
        exportFPS = defaults.integer(forKey: "exportFPS") == 60 ? 60 : 30
    }
}
