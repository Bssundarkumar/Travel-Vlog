# Travel Vlog for iPhone

Needs a Mac with Xcode 15 or later and an iPhone on iOS 17 or later.

## Put it on your iPhone

1. Clone or download this repository, then double-click `TravelMapVideo.xcodeproj`.
2. In Xcode, click **TravelMapVideo** at the top of the left sidebar, choose the target, and open **Signing & Capabilities**.
3. Under **Team**, add or choose your Apple ID. Change **Bundle Identifier** from `com.example.travelmapvideo` to something of your own, such as `com.yourname.travelmap`.
4. Connect your iPhone, choose it at the top of the window, and press **Run** (Cmd+R).
5. The first time, the iPhone may ask for two settings: **Settings > Privacy & Security > Developer Mode** on, then **Settings > General > VPN & Device Management** to trust your Apple ID.

With a free Apple ID the app stops opening after 7 days; press Run again to renew it.

## What is inside

| File | Job |
|---|---|
| `WebScreen.swift` | Shows the bundled app full screen and recovers if iOS clears its memory |
| `BundledFiles.swift` | Serves the `web` folder, so everything works offline |
| `NativeBridge.swift` | Saves the video to Photos and keeps the screen on while it draws |
| `web/` | The app itself: editor, routes, 3D renderer, video export, world map |
| `web/native.js` | Connects the page to the Swift side |

If something fails, connect the iPhone and open Safari on the Mac > Develop > your iPhone to see the page's error messages.

Licences for the libraries, fonts and map data are in `web/lib/LICENSES.txt`.
