import Observation
import SwiftUI

/// The steps of making a trip. Any step can be opened directly, so editing never forces the whole flow again.
enum EditorStep: Int, CaseIterable, Identifiable, Hashable {
    case journey, transport, photos, review, video

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .journey: return "Places"
        case .transport: return "Transport"
        case .photos: return "Photos"
        case .review: return "Review"
        case .video: return "Video"
        }
    }

    var systemImage: String {
        switch self {
        case .journey: return "mappin.and.ellipse"
        case .transport: return "car.fill"
        case .photos: return "photo.on.rectangle"
        case .review: return "map"
        case .video: return "play.rectangle.fill"
        }
    }

    var next: EditorStep? { EditorStep(rawValue: rawValue + 1) }
    var previous: EditorStep? { EditorStep(rawValue: rawValue - 1) }
}

enum AppRoute: Hashable {
    case editor(UUID, EditorStep)
    case buildFromPhotos(UUID)
    case recording
}

/// Navigation state: two tabs, each with its own stack, and the settings sheet.
@Observable
@MainActor
final class AppRouter {
    enum Tab: Hashable { case home, trips }

    var tab: Tab = .home
    var homePath: [AppRoute] = []
    var tripsPath: [AppRoute] = []
    var showSettings = false

    func open(_ route: AppRoute) {
        switch tab {
        case .home: homePath.append(route)
        case .trips: tripsPath.append(route)
        }
    }

    /// Swaps the screen on top for another, such as the photo import for the finished trip.
    func replaceTop(with route: AppRoute) {
        switch tab {
        case .home: if !homePath.isEmpty { homePath[homePath.count - 1] = route } else { homePath = [route] }
        case .trips: if !tripsPath.isEmpty { tripsPath[tripsPath.count - 1] = route } else { tripsPath = [route] }
        }
    }

    /// Whether a screen for this trip is still open in either tab.
    func isOpen(_ id: UUID) -> Bool {
        (homePath + tripsPath).contains { route in
            switch route {
            case .editor(let t, _), .buildFromPhotos(let t): return t == id
            case .recording: return false
            }
        }
    }
}
