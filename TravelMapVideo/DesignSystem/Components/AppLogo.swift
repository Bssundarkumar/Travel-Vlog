import SwiftUI

/// Sundar's Travel Vlog logo, shown small in the home header. The same artwork is the app icon.
struct AppLogo: View {
    var size: CGFloat = 52

    var body: some View {
        Image("Logo")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .accessibilityHidden(true)
    }
}
