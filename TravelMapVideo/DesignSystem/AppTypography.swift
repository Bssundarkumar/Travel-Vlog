import SwiftUI

/// Native text styles only: they are San Francisco (SF Pro Display for large sizes, SF Pro Text for small ones)
/// and they all follow Dynamic Type. The video keeps its own typography inside the web renderer.
extension Font {
    /// Screen titles such as "Travel Vlog".
    static let appTitle = Font.largeTitle.weight(.bold)
    /// Section headings such as "Your Trips".
    static let sectionTitle = Font.title2.weight(.semibold)
    /// Card and row titles.
    static let cardTitle = Font.headline
    /// Supporting text under a title.
    static let supporting = Font.subheadline
    /// Small details: dates, counts, distances.
    static let detail = Font.footnote
}
