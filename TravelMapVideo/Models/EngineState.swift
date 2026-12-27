import Foundation

/// What the renderer has worked out about the loaded trip: routes, distances, dates and where photos go.
/// It is derived from the trip, never saved; `state()` in web/app.js builds it.
struct EngineState: Codable, Equatable {
    var ready = false
    /// Why there is no route yet ("Add at least two places"), when not ready.
    var sum = ""
    /// Video length in seconds.
    var dur: Double = 0
    /// Total distance, formatted in the trip's unit.
    var km = ""
    var busy = false
    var legs: [Leg] = []
    var stops: [StopInfo] = []
    var shots: [ShotInfo] = []

    struct Leg: Codable, Equatable {
        var km: String
        var note: String
    }

    struct StopInfo: Codable, Equatable {
        var placed: Bool
        /// Region and country, such as "Catalonia, Spain".
        var sub: String
        /// Why the place isn't on the map yet.
        var err: String
        /// The day shown for the place ("yyyy-mm-dd"), possibly worked out from photos.
        var date: String
        /// True when the date was worked out (from photo times or a recording) rather than set by hand.
        var auto: Bool
    }

    struct ShotInfo: Codable, Equatable {
        var id: String
        /// Where the photo will pop up, or why it can't be placed.
        var text: String
        /// True when the person has to choose a place for it.
        var needs: Bool
    }
}

struct Playback: Equatable {
    var now: Double = 0
    var duration: Double = 0
    var playing = false
}

/// The state of making the MP4.
enum ExportPhase: Equatable {
    case idle
    /// `progress` is 0...1, `stage` is the renderer's own words, such as "About 2 min left".
    case rendering(progress: Double, stage: String)
    case finished
    case failed(String)

    var isRendering: Bool { if case .rendering = self { return true } else { return false } }
}

/// A short note from the renderer, such as "Photo removed", sometimes with Undo.
struct EngineToast: Equatable, Identifiable {
    let id = UUID()
    var text: String
    var canUndo: Bool
}
