import SwiftUI

/// Travel Vlog on Apple Watch: records a journey (a road trip, a hike or a bike ride) without the iPhone, then sends it
/// to the iPhone, where Travel Vlog makes the trip and the video.
@main
struct TravelVlogWatchApp: App {
    init() {
        _ = Recorder.shared   // a recording that was running when the app was ended carries on
        _ = PhoneLink.shared  // journeys still waiting in the outbox go to the iPhone
    }

    var body: some Scene {
        WindowGroup { WatchRecordView() }
    }
}
