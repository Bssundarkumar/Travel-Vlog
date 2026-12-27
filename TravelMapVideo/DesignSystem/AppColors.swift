import SwiftUI
import UIKit

/// Brand colours from the Travel Vlog logo, used sparingly. Everything else uses the system's own
/// backgrounds and label colours, so light mode, dark mode and Increase Contrast work without extra code.
enum AppColors {
    /// Ocean blue, the app's accent. A little lighter in dark mode so text and icons keep their contrast.
    static let accent = dynamic(light: 0x007FA8, dark: 0x3DB8E0)
    static let ocean = Color(hex: 0x007FA8)
    /// Fill behind white text and icons (selected chips, main buttons). Ocean blue in both modes: the lighter
    /// dark-mode accent gave white text only about 2.3:1 contrast; this keeps it at 4.5:1 or more.
    static let accentFill = Color(hex: 0x007FA8)
    static let teal = dynamic(light: 0x00828E, dark: 0x00B8C8)   // darker in light mode for 4.5:1 text contrast
    static let sunset = dynamic(light: 0xC45F00, dark: 0xFF9500)
    static let coral = dynamic(light: 0xD62A55, dark: 0xFF416C)

    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let raised = Color(uiColor: .tertiarySystemGroupedBackground)
    static let separator = Color(uiColor: .separator)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }

    /// A colour from the trip's "#rrggbb" route colour; nil when it isn't one.
    init?(css: String) {
        guard css.hasPrefix("#"), css.count == 7, let v = UInt32(css.dropFirst(), radix: 16) else { return nil }
        self.init(hex: v)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
