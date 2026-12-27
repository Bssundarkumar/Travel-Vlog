import SwiftUI

// Liquid Glass on iOS 26 and newer, system materials on iOS 17 to 25, and a solid surface whenever
// Reduce Transparency is on. Glass is kept for navigation, floating controls and interactive surfaces only.
// The glass code needs the iOS 26 SDK (Xcode 26, Swift 6.2); older Xcode versions build the material fallback.

/// A glass (or material) background in the given shape.
struct GlassBackground<S: Shape>: ViewModifier {
    let shape: S
    var interactive = false
    var tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(AppColors.surface, in: shape)
                .overlay(shape.stroke(AppColors.separator, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(glass, in: shape)
            } else {
                content.background(.regularMaterial, in: shape)
            }
            #else
            content.background(.regularMaterial, in: shape)
            #endif
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        return interactive ? g.interactive() : g
    }
    #endif
}

extension View {
    /// Floating glass surface, for controls that sit above content (playback bar, export panel).
    func glassSurface<S: Shape>(_ shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(GlassBackground(shape: shape, interactive: interactive, tint: tint))
    }

    /// The main action on a screen: glass prominent on iOS 26, bordered prominent before.
    @ViewBuilder
    func primaryActionStyle() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).controlSize(.large).tint(AppColors.accentFill)
        } else {
            buttonStyle(.borderedProminent).controlSize(.large).tint(AppColors.accentFill)
        }
        #else
        buttonStyle(.borderedProminent).controlSize(.large).tint(AppColors.accentFill)
        #endif
    }

    /// A secondary action: glass on iOS 26, bordered before.
    @ViewBuilder
    func secondaryActionStyle() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            buttonStyle(.glass).controlSize(.large)
        } else {
            buttonStyle(.bordered).controlSize(.large)
        }
        #else
        buttonStyle(.bordered).controlSize(.large)
        #endif
    }

    /// A bar background for bottom action bars before iOS 26; on iOS 26 the glass buttons float on the content.
    @ViewBuilder
    func legacyBarBackground() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self
        } else {
            background(.bar)
        }
        #else
        background(.bar)
        #endif
    }
}

/// Groups glass controls so they blend and morph together on iOS 26; a plain container before.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = Spacing.s
    @ViewBuilder var content: Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Press feedback for large tappable cards. Without motion when Reduce Motion is on.
struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
