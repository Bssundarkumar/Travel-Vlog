import ImageIO
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// The iPhone's own photo picker. Unlike a web file picker, it hands over the original file as it is, so a big HEIC
/// photo isn't first turned into a full-size JPEG copy. Each pick is read once for its place and time, and a small
/// version is made only when the page asks for that photo.
@MainActor
final class Picker: NSObject, PHPickerViewControllerDelegate {
    static let shared = Picker()
    private var files: [String: URL] = [:]
    private var waiting: CheckedContinuation<[PHPickerResult], Never>?
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("picked", isDirectory: true)

    /// Opens the picker; returns one entry per photo, in the order picked: ["id", "lat"?, "lng"?, "at"?].
    /// `progress` hears (done, total) while the picked files are copied, which takes a while for hundreds of photos.
    func pick(limit: Int, progress: @escaping @MainActor (Int, Int) -> Void = { _, _ in }) async -> [[String: Any]] {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { return [] }
        while let next = top.presentedViewController { top = next }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = max(0, limit)
        config.preferredAssetRepresentationMode = .current   // the original file, no conversion
        let sheet = PHPickerViewController(configuration: config)
        sheet.delegate = self
        let results: [PHPickerResult] = await withCheckedContinuation { done in
            waiting = done
            top.present(sheet, animated: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dir = folder
        // A few at a time: hundreds of files asked for at once (from iCloud too) all finished late, together.
        let found = await withTaskGroup(of: (Int, URL?).self) { group in
            var next = results.enumerated().makeIterator(), running = 0, out: [(Int, URL?)] = []
            while true {
                while running < 6, let (i, result) = next.next() {
                    group.addTask { (i, await Self.copy(result.itemProvider, into: dir)) }
                    running += 1
                }
                guard running > 0, let item = await group.next() else { break }
                running -= 1
                out.append(item)
                if results.count > 1 { progress(out.count, results.count) }
            }
            return out.sorted { $0.0 < $1.0 }
        }
        return found.compactMap { _, url in
            guard let url else { return nil }
            let id = UUID().uuidString
            files[id] = url
            return ["id": id].merging(Self.placeAndTime(url)) { a, _ in a }
        }
    }

    /// A JPEG of the picked photo, at most `size` pixels on its long side, upright. Base64, for the page.
    func image(id: String, size: Int) async -> String? {
        guard let url = files[id] else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: size,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: small).jpegData(compressionQuality: 0.88)?.base64EncodedString()
        }.value
    }

    func clear() {
        files.removeAll()
        try? FileManager.default.removeItem(at: folder)
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor in
            picker.dismiss(animated: true)
            waiting?.resume(returning: results)
            waiting = nil
        }
    }

    /// The picked file only lives until the callback returns, so keep a copy.
    private nonisolated static func copy(_ provider: NSItemProvider, into dir: URL) async -> URL? {
        guard provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) else { return nil }
        return await withCheckedContinuation { done in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
                guard let url else { return done.resume(returning: nil) }
                let keep = dir.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
                done.resume(returning: (try? FileManager.default.copyItem(at: url, to: keep)) != nil ? keep : nil)
            }
        }
    }

    /// Where and when the photo was taken, the same way the page reads it from a file: the time is the camera's clock,
    /// moved to UTC when the photo says which time zone it was in.
    private nonisolated static func placeAndTime(_ url: URL) -> [String: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [:] }
        var out: [String: Any] = [:]
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           var lat = gps[kCGImagePropertyGPSLatitude] as? Double, var lng = gps[kCGImagePropertyGPSLongitude] as? Double {
            if (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
            if (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lng = -lng }
            if abs(lat) <= 84, abs(lng) <= 180, lat != 0 || lng != 0 { out["lat"] = lat; out["lng"] = lng }
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        if let text = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? exif?[kCGImagePropertyExifDateTimeDigitized] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let d = f.date(from: text), Calendar(identifier: .gregorian).component(.year, from: d) > 1980 {
                var ms = d.timeIntervalSince1970 * 1000
                if let z = (exif?["OffsetTimeOriginal" as CFString] ?? exif?["OffsetTime" as CFString]) as? String,
                   let m = z.wholeMatch(of: /([+-])(\d\d):(\d\d)/) {
                    let mins = (Double(m.2) ?? 0) * 60 + (Double(m.3) ?? 0)
                    ms -= (m.1 == "-" ? -1 : 1) * mins * 60_000
                }
                out["at"] = ms
            }
        }
        return out
    }
}
