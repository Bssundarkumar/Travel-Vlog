# Native iOS redesign (Liquid Glass)

Status: implemented on branch `feature/native-liquid-glass-ui`. **Not yet compiled or run**: Swift can't be built in the
cloud workspace, so the first Xcode build and the simulator and device tests below are still to do on a Mac.
The web side was checked in headless Chromium with a stand-in for the native bridge.

## 1. Repository audit (before the change)

**Architecture.** A SwiftUI shell (`TravelMapVideoApp` → `WebScreen`) showed one full-screen `WKWebView`. The whole app,
editor included, was the bundled web page `web/index.html` + `app.js`, served offline by `BundledFiles` from
`travelmap://localhost/` (a secure origin, which WebCodecs needs).

**User journeys (all in the web page).** Type places (offline GeoNames towns in `worker.js`, Apple Maps addresses through
the bridge, Google Maps links and coordinates); choose a vehicle per journey (plane, car, bus, train, motorbike, ship,
walk); optional dates per place; up to 5 photos per place with captions, and up to 30 "photos from the road" placed by
their GPS; build a whole trip from photos (EXIF time and place, clustering, vehicle guesses); record a trip with
background GPS (`Recorder.swift`); edit on the map (drag a pin, tap a route); look, shape, pace, units, route colour;
make the MP4; save to Photos, share, copy the journey list.

**Trip model and persistence.** One trip only, as JSON in `localStorage` (`travel-map-video:trip`, validated by
`clean()` in `app.js`). Photos are JPEG blobs in IndexedDB (`travel-map-video` → `photos`), referenced by id. On every
load the page deleted every stored photo the current trip didn't use.

**Bridge.** `window.webkit.messageHandlers.native` with reply (`NativeBridge.swift`): `places`, `landmark`, `pick`,
`pick-image`, `pick-clear`, `rec-*`, `awake` (screen wake lock), `begin`/`chunk`/`finish` (video sent in 1.5 MB
base64 pieces, saved to Photos with add-only permission) and `share`. No events went from page to native.

**Rendering.** three.js r15x (`lib/three.min.js`), satellite tiles in `web/t/`, roads/rails/places in `web/data/`,
`mp4-muxer`, WebCodecs H.264 at 30 fps; 1080 × 1920, 1080 × 1080 or 1920 × 1080, with a 720p fallback and a 6 s stall
timeout per encoder setting. The canvas text uses Barlow Condensed.

**Risks found.** (1) A multi-trip library would lose photos to the page's photo clean-up. (2) The page owned the only
copy of the trip, so a native UI would have needed a second, conflicting copy. (3) Nothing restricted the bridge to the
app's own page. (4) Moving the web view between screens must not reload it (the page takes seconds to start).

**Build status.** Main built with no errors or warnings on Xcode 26.2 for the simulator and an iPhone (per the project
history). This branch has not been built yet.

## 2. Architecture

```
SwiftUI screens ──edits──▶ TripStore (source of truth, one JSON file per trip)
      ▲                          │ show / push (debounced)
      │ state, playback,         ▼
      │ progress, messages   RenderEngine ── one WKWebView, created once, moved between screens
      └──────────────────────────┘   │ callAsyncJavaScript("TV.…")        ▲ events through "native"
                                     ▼                                     │
                               web/app.js  window.TV  (three.js, routes, photos, MP4) ─┘
```

* **Source of truth: `TripStore`** (`Services/TripStore.swift`). Each trip is `Trip { id, created, updated, doc }`
  where `doc` (`TripDoc`) is exactly the JSON the renderer's `clean()` accepts, so it crosses the bridge unchanged.
  Native edits go to the store and are pushed to the renderer. The renderer's own edits (pin drag, photos added,
  trip built from photos or a recording, Wikipedia photo) come back as a `trip` event tagged with the trip's id; a
  late event for a trip that is no longer shown is ignored. `localStorage` is now only the renderer's scratch copy.
* **Photos stay where they were** (IndexedDB inside the web view). In the app the page no longer deletes photos on
  load; `RenderEngine.purgePhotos` removes only photos no saved trip uses, and never when a trip file failed to read.
* **One renderer.** `RenderEngine` owns the only `WKWebView`. `EngineSurface` views ask for it; it moves to the newest
  one on screen, otherwise to a hidden 1-point parking surface in `RootView`, so it is never reloaded or recreated and
  keeps running behind native screens. Startup stays light: the page starts loading 1.5 s after launch.
* **Memory recovery.** If iOS ends the web process, the engine reloads the page and shows the same trip again; an
  export in progress ends with a clear message.

## 3. Swift–JavaScript bridge

Native → page: `RenderEngine.run("TV.<fn>(args)", [args], timeout:)` uses `callAsyncJavaScript`, so arguments are JSON
and promises resolve with JSON. Default timeout 20 s; none for steps the person controls (pickers, export).
Page exceptions come back as readable errors.

| `window.TV` function | Purpose |
|---|---|
| `load(doc, token)` / `update(doc)` | Show a trip (resets the preview) / apply an edit (keeps the position). Return `state()` |
| `state()` | `EngineState`: route ready, distance, video length, per-journey km and notes, per-place region, error and date, photo placement |
| `search(q)` | Towns (offline), Apple Maps addresses, links and coordinates → `[Place]` |
| `landmark(i)` | Wikipedia photo for a famous place |
| `addStopPhotos(i)`, `addTripPhotos()`, `thumbs(ids)` | Native photo picker into the renderer; 112 px thumbnails |
| `buildFromPhotos()`, `fromRecording()` | Build the shown trip; `{ built, message }` |
| `playPreview()`, `pausePreview()`, `seek(t)` | Preview playback |
| `makeVideo()`, `cancel()`, `save()`, `share()`, `discardVideo()`, `journeyList()` | Export, unchanged underneath |
| `undo()`, `purge(keep)`, `legacy()` | Undo the renderer's last change; photo clean-up; the old single trip for migration |

Page → native: `window.nativeEmit(type, data)` → `NativeBridge` op `event` → `RenderEngine.handle`:
`ready`, `trip {token, trip}`, `state`, `playback {now, dur, playing}`, `progress {p, stage}` (real frame count),
`message {text}`, `toast {text, undo}`, `busy {text}`. Every bridge message is now refused unless it comes from the
main frame of `travelmap://localhost`. Incoming JSON is decoded into Codable types; anything that doesn't decode is
dropped.

## 4. Screens

| Screen | File | Notes |
|---|---|---|
| Home | `Features/Home/HomeView.swift` | Logo, title, settings; scenic hero with "Every journey has a story."; Create a Trip, Create from Photos, Record a Journey; latest 3 trips; empty state |
| Trips | `Features/Trips/TripsView.swift` | All trips, search, duplicate, delete with confirmation |
| Editor | `Features/TripCreation/TripEditorView.swift` | Five steps in a tappable step bar, Back/Next bar; any step opens directly, so editing never forces the whole flow |
| 1 Places | `Features/Destinations/JourneyStepView.swift`, `PlaceSearchView.swift` | Trip name, start, stops, destination, optional dates, pass-through, rename on video, reorder (Edit or menu), remove with confirmation |
| 2 Transport | `Features/Transportation/TransportStepView.swift` | All 9 vehicles (bicycle and scooter added) as labelled buttons per journey, distance, route notes |
| 3 Photos | `Features/Photos/PhotosStepView.swift` | Native picker, thumbnails, captions, move earlier/later, remove, photos from the road with placement and reassignment |
| 4 Review | `Features/TripCreation/ReviewStepView.swift` | Live map with glass play bar, distance/length/places/photos, journey timeline, edit links; map editing still works |
| 5 Video | `Features/VideoPreview/VideoStepView.swift`, `Features/Export/ExportProgressPanel.swift` | Shape, More options (title, look, pace, units, colour), Create Video, real progress with stage and Cancel, Save to Photos, Share, Copy Journey List, Back to Editing |
| From Photos | `Features/Photos/BuildFromPhotosView.swift` | Explains, picks, builds, opens Review |
| Record | `Features/Recording/RecordingView.swift` | Start, live distance, stop and make the trip, discard with confirmation, location-off help |
| Settings | `Features/Settings/SettingsView.swift` | Appearance, units and shape for new trips, permissions, privacy, credits |

## 5. Design system

`DesignSystem/`: `AppColors` (ocean blue accent `#007FA8`, lighter in dark mode; teal, sunset and coral used for
icons only, darkened in light mode for contrast; system backgrounds otherwise), `AppTypography` (semantic system
styles, so SF Pro Display/Text and Dynamic Type), `AppSpacing` (4/8/12/16/24/32, 44 pt touch target),
`GlassComponents` (`glassSurface`, `primaryActionStyle`, `secondaryActionStyle`, `GlassGroup`,
`legacyBarBackground`, `PressableCardStyle`), and `Components/` (`SectionHeader`, `StatTile`, `MessageBanner`,
`AppLogo`). Glass uses `glassEffect`, `GlassEffectContainer` and the glass button styles on iOS 26; `.regularMaterial`
and bordered buttons on iOS 17–25; a solid surface with a hairline when Reduce Transparency is on. Glass is only on
floating controls (play bar, export panel, busy indicator, header settings button) and main buttons; tab bar and
navigation bars get it from the system.

Accessibility: semantic fonts throughout, layouts switch from rows to stacks at accessibility sizes, 44 pt targets,
labels and hints on every icon button, selected traits on choices, headers marked, VoiceOver announcements for
export start/finish and renderer notes, Reduce Motion removes animations, no gesture-only actions (every swipe and
drag has a menu or button alternative).

The web page uses `-apple-system, BlinkMacSystemFont, system-ui, sans-serif` for its interface; inside the app it shows
only the map. The video's own Barlow typography is unchanged.

## 6. Files

Added: `App/AppRouter.swift`, `App/RootView.swift`, `Bridge/RenderEngine.swift`, `Bridge/EngineSurface.swift`,
`DesignSystem/*` (8 files), `Models/*` (6 files), `Services/TripStore.swift`, `Services/AppSettings.swift`,
`Services/RouteSnapshot.swift`, `Features/**` (14 files), `Assets.xcassets/Logo.imageset`,
`Assets.xcassets/Hero.imageset`, this document.

Changed: `TravelMapVideoApp.swift` (environment and root view), `NativeBridge.swift` (event op, origin check),
`web/app.js` (`window.TV`, events, photo clean-up only by the app), `web/native.js` (`nativeEmit`),
`web/index.html` (system font for the interface, map-only layout inside the app), `project.pbxproj`, `README.md`,
`CLAUDE.md`.

Removed: `WebScreen.swift` (its job moved into `RenderEngine` and `EngineSurface`).

Untouched: `engine.js`, `vehicles.js`, `worker.js`, `lib/`, `data/`, `t/`, `Recorder.swift`, `Picker.swift`,
`Landmark.swift`, `BundledFiles.swift`, permissions in the project settings, export resolution and encoding.

## 7. Dependencies

None added. Apple frameworks only: SwiftUI, UIKit, WebKit, MapKit (route thumbnails), CoreLocation, Photos/PhotosUI,
Observation, OSLog. three.js, mp4-muxer and the map data stay as they are.

## 8. Data migration

On first launch of this version, the trip saved by the web-only editor (if it isn't the sample) is copied into the
trip library once (`importedWebEditorTrip`). Nothing is deleted; its photos are kept because they are referenced.

## 9. Tests still to run on a Mac

Build with Xcode 26 for an iOS 17 simulator and an iOS 26 simulator, then: manual trip, trip from photos (including
photos without location), recording (allow and deny), address search online and offline, several stops, pass
through, transport changes, photo add/remove/reorder/reassign, captions, leaving and reopening a trip, deleting a
trip, map pin drag and route tap, preview play/seek, video in each shape, cancel during export, save to Photos
(allow and deny), share, web process recovery (Safari Develop > terminate), dark mode, largest Dynamic Type,
VoiceOver, Reduce Motion, Reduce Transparency, iPhone SE and Pro Max sizes.

## 10. Known limitations

* Not compiled yet; expect a round of small compiler fixes on the first build.
* The hero picture is cropped from the approved design mock-up (about 920 px wide); a higher-resolution photo would look
  sharper on large iPhones.
* The route thumbnails on trip cards need Apple Maps (online); offline they show a placeholder.
* Photos still live in the web view's IndexedDB. Clearing website data for the app would remove them; moving them to
  native files would be a later step.
* Pin dragging on the map uses the renderer's own touch handling inside the preview area; it has not been tried on a
  device inside the new layout.
