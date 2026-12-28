import SwiftUI

struct RootView: View {
    @Environment(TripStore.self) private var store
    @Environment(RenderEngine.self) private var engine
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    /// Set once the first-launch guide has been shown (or skipped), so it appears only once.
    @AppStorage("seenWelcomeGuide") private var seenWelcomeGuide = false
    @State private var showWelcomeGuide = false

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            NavigationStack(path: $router.homePath) {
                HomeView().navigationDestination(for: AppRoute.self, destination: destination)
            }
            .tabItem { Label("Home", systemImage: "house") }
            .tag(AppRouter.Tab.home)

            NavigationStack(path: $router.tripsPath) {
                TripsView().navigationDestination(for: AppRoute.self, destination: destination)
            }
            .tabItem { Label("Trips", systemImage: "suitcase") }
            .tag(AppRouter.Tab.trips)
        }
        // The renderer's parking spot: a hidden 1-point surface behind everything, so the web view stays in the
        // window (and keeps working) while only native screens are shown.
        .background(alignment: .topLeading) {
            EngineSurface(parked: true)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $router.showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $showWelcomeGuide, onDismiss: { seenWelcomeGuide = true }) {
            WelcomeGuideView()
        }
        .onAppear {
            // First launch only. Someone updating from an earlier version who already has trips doesn't need it.
            guard !seenWelcomeGuide else { return }
            if store.trips.isEmpty { showWelcomeGuide = true } else { seenWelcomeGuide = true }
        }
        .task { await setUp() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.flush() }
        }
    }

    /// Pushed screens hide the tab bar so their own bottom buttons and content are not covered.
    private func destination(_ route: AppRoute) -> some View {
        Group {
            switch route {
            case .editor(let id, let step): TripEditorView(tripID: id, step: step)
            case .buildFromPhotos(let id): BuildFromPhotosView(tripID: id)
            case .recording: RecordingView()
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private func setUp() async {
        engine.onTripChange = { id, doc in store.update(id, doc) }
        engine.tripProvider = { store.trip($0)?.doc }
        // Home doesn't need the renderer, so it starts after the first screen is up.
        try? await Task.sleep(for: .seconds(1.5))
        engine.start()
        // One-time move of the trip made with the earlier, web-only editor. It is copied, never deleted.
        let key = "importedWebEditorTrip"
        if !UserDefaults.standard.bool(forKey: key) {
            if let doc = await engine.legacyTrip(), !store.trips.contains(where: { $0.doc == doc }) {
                store.create(doc)
            }
            UserDefaults.standard.set(true, forKey: key)
        }
        // Remove stored photos that no trip uses (only when every trip file was read).
        await engine.purgeUnusedPhotos(of: store)
    }
}
