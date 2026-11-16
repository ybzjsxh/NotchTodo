import SwiftUI
import WebKit

#if os(macOS)
struct MarkdownPreview: NSViewRepresentable {
    var source: String
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator() }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.makeView(source: source) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.update(source) }
}
#else
struct MarkdownPreview: UIViewRepresentable {
    var source: String
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator() }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.makeView(source: source) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.update(source) }
}
#endif

@MainActor
final class PreviewCoordinator: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var source = ""
    private var ready = false
    func makeView(source: String) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        #if os(macOS)
        view.setValue(false, forKey: "drawsBackground")
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        #endif
        self.webView = view
        self.source = source
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return view
    }
    func update(_ text: String) {
        guard text != source else { return }
        source = text
        render()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { ready = true; render() }
    private func render() {
        guard ready else { return }
        webView?.callAsyncJavaScript("window.renderNote(source)", arguments: ["source": source], in: nil, in: .page) { _ in }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Preview is local-only. Links are selectable, but cannot navigate the embedded renderer.
        decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow)
    }
}
