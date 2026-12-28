# CLAUDE.md

Travel Vlog for iPhone: an Xcode project (iOS 17+, SwiftUI). Native SwiftUI screens drive a bundled offline web renderer in one WKWebView. The user picks photos, the app reads their EXIF GPS and time, builds a trip of stops, animates a vehicle along the route on a map, pauses at each stop with the chosen photo, and exports a 1080x1920 MP4.

- `TravelMapVideo.xcodeproj`: the Xcode project. Bundle id is still `com.example.travelmapvideo`.
- `TravelMapVideo/App`, `Features`, `DesignSystem`: SwiftUI screens and the design system (Liquid Glass on iOS 26, materials before; keep the iOS 17 fallbacks).
- `TravelMapVideo/Services/TripStore.swift` is the source of truth for trips (one JSON file each, the same shape as `clean()` in `web/app.js`). Photos stay in the web view's IndexedDB.
- `TravelMapVideo/Bridge/RenderEngine.swift` owns the only WKWebView and calls `window.TV` in `web/app.js`; the page answers with events through `NativeBridge.swift`. `BundledFiles.swift` serves `web/`. See `docs/native-redesign.md`.
- New Swift files must be added to `project.pbxproj` (classic groups, no synchronized folders).
- `TravelMapVideo/web/`: the renderer (`app.js` trip logic and the `window.TV` API, `engine.js` renderer, `vehicles.js`, `worker.js`, `native.js` bridge). `web/t/` holds satellite map tiles and `web/data/` holds roads, rails, places and countries. These are large generated data files; do not hand-edit them.
- Licences for bundled libraries, fonts and map data: `TravelMapVideo/web/lib/LICENSES.txt`.

Photo placement and Create from Photos have tests: `python3 tests/web_placement_test.py` (needs Playwright with WebKit). Run them after changing `options()`, `placeShots()`, `plan()` or `fromTrack()` in `web/app.js`.
Apple Maps tiles (`MapDetail.swift`) may only be fetched and kept temporarily, as a video needs them (Apple's map data terms): don't prefetch them before Make video or keep them between launches.

Building needs a Mac with Xcode 15+; see README.md. Use Conventional Commits.
