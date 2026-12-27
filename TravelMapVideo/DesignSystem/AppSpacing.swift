import CoreGraphics

/// The spacing scale used across the app.
enum Spacing {
    /// 4 pt: minimal spacing.
    static let xxs: CGFloat = 4
    /// 8 pt: related elements.
    static let xs: CGFloat = 8
    /// 12 pt: component spacing.
    static let s: CGFloat = 12
    /// 16 pt: standard padding.
    static let m: CGFloat = 16
    /// 24 pt: section spacing.
    static let l: CGFloat = 24
    /// 32 pt: major separation.
    static let xl: CGFloat = 32

    /// Smallest comfortable touch target (Apple HIG).
    static let touch: CGFloat = 44
    /// Corner radius of cards.
    static let cardRadius: CGFloat = 20
}
