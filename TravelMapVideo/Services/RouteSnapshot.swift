import MapKit
import UIKit

/// A small Apple Maps picture of a trip's route for trip cards. Made once per route and appearance, then cached.
/// Offline, it fails quietly and the card shows a plain placeholder.
enum RouteSnapshot {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for coordinates: [CLLocationCoordinate2D], size: CGSize, dark: Bool) async -> UIImage? {
        guard coordinates.count >= 1, size.width > 0, size.height > 0 else { return nil }
        let key = (coordinates.map { String(format: "%.3f,%.3f", $0.latitude, $0.longitude) }.joined(separator: ";")
                   + "|\(Int(size.width))x\(Int(size.height))|\(dark)") as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let options = MKMapSnapshotter.Options()
        options.region = region(coordinates)
        options.size = size
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let config = MKStandardMapConfiguration(emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = config
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }

        let image = UIGraphicsImageRenderer(size: size).image { _ in
            snapshot.image.draw(at: .zero)
            let points = coordinates.map { snapshot.point(for: $0) }
            let path = UIBezierPath()
            for (i, p) in points.enumerated() { i == 0 ? path.move(to: p) : path.addLine(to: p) }
            path.lineWidth = 3
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            UIColor(hex: 0xFF416C).setStroke()
            path.stroke()
            for (i, p) in points.enumerated() {
                let r: CGFloat = (i == 0 || i == points.count - 1) ? 5 : 3.5
                let dot = UIBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                UIColor.white.setFill(); dot.fill()
                UIColor(hex: 0x007FA8).setStroke(); dot.lineWidth = 2; dot.stroke()
            }
        }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func region(_ c: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let lats = c.map(\.latitude), lngs = c.map(\.longitude)
        let minLat = lats.min()!, maxLat = lats.max()!, minLng = lngs.min()!, maxLng = lngs.max()!
        let span = MKCoordinateSpan(latitudeDelta: min(170, max(0.5, (maxLat - minLat) * 1.5)),
                                    longitudeDelta: min(350, max(0.5, (maxLng - minLng) * 1.5)))
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2), span: span)
    }
}
