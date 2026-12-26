import SwiftUI
import WebKit

/// Shows the app's own pages, which are bundled in the "web" folder. The only thing fetched online is the
/// street-address search, which goes through Apple Maps (see NativeBridge).
struct WebScreen: UIViewRepresentable {
    static let start = URL(string: "travelmap://localhost/index.html")!

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundledFiles(), forURLScheme: "travelmap")
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addScriptMessageHandler(NativeBridge(), contentWorld: .page, name: "native")

        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.isOpaque = false
        view.backgroundColor = .clear
        #if DEBUG
        view.isInspectable = true // Safari on the Mac > Develop > your iPhone
        #endif
        view.load(URLRequest(url: Self.start))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        /// iOS can end the page's process when memory is short. The trip is saved, so reloading brings it back.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            UIApplication.shared.isIdleTimerDisabled = false
            webView.load(URLRequest(url: WebScreen.start))
        }

        /// The app never leaves its own pages; web links open in Safari.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if url.scheme == "https" {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}
