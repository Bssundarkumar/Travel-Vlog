import SwiftUI

@main
struct TravelMapVideoApp: App {
    init() { _ = Recorder.shared } // a recording that was running when the app was ended carries on
    var body: some Scene {
        WindowGroup {
            WebScreen()
                .ignoresSafeArea()
                .background(Color(red: 15 / 255, green: 63 / 255, blue: 110 / 255).ignoresSafeArea())
        }
    }
}
