# CLAUDE.md

Travel Vlog for iPhone: an Xcode project (iOS 17+, SwiftUI) that shows a bundled offline web app in a WKWebView. The user picks photos, the app reads their EXIF GPS and time, builds a trip of stops, animates a vehicle along the route on a map, pauses at each stop with the chosen photo, and exports a 1080x1920 MP4.

- `TravelMapVideo.xcodeproj`: the Xcode project. Bundle id is still `com.example.travelmapvideo`.
- `TravelMapVideo/*.swift`: app shell. `BundledFiles.swift` serves `web/`, `NativeBridge.swift` saves the video to Photos and keeps the screen awake, `WebScreen.swift` hosts the web view.
- `TravelMapVideo/web/`: the app itself (`app.js` editor, `engine.js` renderer, `vehicles.js`, `worker.js`, `native.js` bridge). `web/t/` holds satellite map tiles and `web/data/` holds roads, rails, places and countries. These are large generated data files; do not hand-edit them.
- Licences for bundled libraries, fonts and map data: `TravelMapVideo/web/lib/LICENSES.txt`.

Building needs a Mac with Xcode 15+; see README.md. Use Conventional Commits.
