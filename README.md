# Travel Vlog for iPhone

Needs a Mac with Xcode 15 or later and an iPhone on iOS 17 or later. Build with Xcode 26 to get the Liquid Glass look on iOS 26; older Xcode versions build the same app with standard materials.

## Put it on your iPhone

1. Clone or download this repository, then double-click `TravelMapVideo.xcodeproj`.
2. In Xcode, click **TravelMapVideo** at the top of the left sidebar, choose the target, and open **Signing & Capabilities**.
3. Under **Team**, add or choose your Apple ID. Change **Bundle Identifier** from `com.example.travelmapvideo` to something of your own, such as `com.yourname.travelmap`.
4. Connect your iPhone, choose it at the top of the window, and press **Run** (Cmd+R).
5. The first time, the iPhone may ask for two settings: **Settings > Privacy & Security > Developer Mode** on, then **Settings > General > VPN & Device Management** to trust your Apple ID.

With a free Apple ID the app stops opening after 7 days; press Run again to renew it.

## Apple Watch

The **TravelVlogWatch** target is a watch app (watchOS 10 or later) that records a journey (Road Trip, Hike or Bike Ride) without the iPhone. When you stop, it sends the route to the iPhone, where **Record a Journey** lists it under *From Your Apple Watch*, ready to become a trip. Running the iPhone app on a phone with a paired watch installs the watch app too.

When you change the iPhone app's bundle identifier, change the watch app's to match: in the **TravelVlogWatch** target set **Bundle Identifier** to the iPhone one plus `.watchkitapp`, and in its **Info** set **WKCompanionAppBundleIdentifier** to the iPhone one. Choose the same team.

## What is inside

The screens are native SwiftUI; one bundled web page does the map, routes, 3D vehicles and video export. See `docs/native-redesign.md` for how they fit together.

| Folder or file | Job |
|---|---|
| `App/`, `Features/` | SwiftUI screens: Home, Trips, the five-step trip editor, Record, Settings |
| `DesignSystem/` | Colours, type, spacing, Liquid Glass helpers and shared components |
| `Models/`, `Services/` | The trip format and `TripStore`, which saves each trip as a file |
| `Bridge/RenderEngine.swift` | The one web view, and the typed calls and events between Swift and the page |
| `BundledFiles.swift` | Serves the `web` folder, so everything works offline |
| `NativeBridge.swift` | Saves the video to Photos, keeps the screen on, photo picker, address search, recording |
| `TravelVlogWatch/` (next to `TravelMapVideo/`) | The Apple Watch app: records a journey with the same `Recorder.swift` and sends it to the iPhone (`PhoneLink`, received by `Services/WatchLink.swift`) |
| `web/` | Map renderer and video export (`app.js` holds `window.TV`, the API the native screens call) |

If something fails, connect the iPhone and open Safari on the Mac > Develop > your iPhone to see the page's error messages.

Licences for the libraries, fonts and map data are in `web/lib/LICENSES.txt`.
