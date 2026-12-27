import SwiftUI
import UIKit

/// Shows the rendering engine's map preview (or the finished video). Any number of surfaces may exist; the web view
/// moves to the newest one on screen. The app keeps one hidden, parked surface so the engine always has a home.
struct EngineSurface: UIViewRepresentable {
    @Environment(RenderEngine.self) private var engine
    var parked = false

    func makeUIView(context: Context) -> EngineHostView {
        let view = EngineHostView()
        view.backgroundColor = .clear
        view.clipsToBounds = true
        view.engine = engine
        engine.register(view, parked: parked)
        return view
    }

    func updateUIView(_ view: EngineHostView, context: Context) {}

    static func dismantleUIView(_ view: EngineHostView, coordinator: ()) {
        view.engine?.unregister(view)
    }
}

final class EngineHostView: UIView {
    weak var engine: RenderEngine?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        engine?.hostsChanged()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        subviews.forEach { $0.frame = bounds }
    }
}
