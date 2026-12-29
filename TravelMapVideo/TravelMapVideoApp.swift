import SwiftUI

@main
struct TravelMapVideoApp: App {
    @State private var store = TripStore()
    @State private var engine = RenderEngine()
    @State private var settings = AppSettings()
    @State private var router = AppRouter()

    init() {
        _ = Recorder.shared   // a recording that was running when the app was ended carries on
        _ = WatchLink.shared  // journeys recorded on the Apple Watch arrive
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(engine)
                .environment(settings)
                .environment(router)
                .tint(AppColors.accent)
                .preferredColorScheme(settings.appearance.colorScheme)
                .onChange(of: settings.profilePhoto, initial: true) { engine.setProfilePhoto(settings.profilePhoto) }
        }
    }
}
