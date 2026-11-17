import SwiftUI
import WebKit

#if os(macOS)
struct MarkdownPreview: NSViewRepresentable {
    var source: String
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator() }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.makeView(source: source, dark: colorScheme == .dark, accent: settings.accent.hex) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.update(source, dark: colorScheme == .dark, accent: settings.accent.hex) }
}
#else
struct MarkdownPreview: UIViewRepresentable {
    var source: String
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator() }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.makeView(source: source, dark: colorScheme == .dark, accent: settings.accent.hex) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.update(source, dark: colorScheme == .dark, accent: settings.accent.hex) }
}
#endif

@MainActor
final class PreviewCoordinator: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var source = ""
    private var ready = false
    private var dark = true
    private var accent = "#BAE87D"
    func makeView(source: String, dark: Bool, accent: String) -> WKWebView {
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
        self.dark = dark
        self.accent = accent
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return view
    }
    func update(_ text: String, dark: Bool, accent: String) {
        guard text != source || self.dark != dark || self.accent != accent else { return }
        source = text
        self.dark = dark
        self.accent = accent
        render()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { ready = true; render() }
    private func render() {
        guard ready else { return }
        webView?.callAsyncJavaScript("document.documentElement.dataset.appearance = dark ? 'dark' : 'light'; document.documentElement.style.setProperty('--accent', accent); window.renderNote(source)", arguments: ["source": source, "dark": dark, "accent": accent], in: nil, in: .page) { _ in }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Preview is local-only. Links are selectable, but cannot navigate the embedded renderer.
        decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow)
    }
}
