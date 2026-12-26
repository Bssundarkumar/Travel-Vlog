import SwiftUI

@main
struct TravelMapVideoApp: App {
    var body: some Scene {
        WindowGroup {
            WebScreen()
                .ignoresSafeArea()
                .background(Color(red: 15 / 255, green: 63 / 255, blue: 110 / 255).ignoresSafeArea())
        }
    }
}
