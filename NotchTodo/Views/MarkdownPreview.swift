import SwiftUI
import WebKit

enum PreviewFailure: String {
    case missingResources = "preview.missingResources"
    case loadFailed = "preview.loadFailed"
}

// Keep the renderer mounted while the editor is visible.
struct WebMarkdownPreview: View {
    var source: String
    var isActive = true
    @Environment(\.appLanguage) private var language
    @State private var error: PreviewFailure?

    var body: some View {
        MarkdownWebView(source: source, isActive: isActive, onError: { error = $0 })
            .overlay {
                if let error {
                    Text(language.text(error.rawValue)).font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
    }
}

#if os(macOS)
private struct MarkdownWebView: NSViewRepresentable {
    var source: String
    var isActive: Bool
    var onError: (PreviewFailure?) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator(onError: onError) }
    func makeNSView(context: Context) -> WKWebView { context.coordinator.makeView(source: source, dark: colorScheme == .dark, accent: settings.accent.hex) }
    func updateNSView(_ view: WKWebView, context: Context) { context.coordinator.update(source, isActive: isActive, dark: colorScheme == .dark, accent: settings.accent.hex) }
}
#else
private struct MarkdownWebView: UIViewRepresentable {
    var source: String
    var isActive: Bool
    var onError: (PreviewFailure?) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator(onError: onError) }
    func makeUIView(context: Context) -> WKWebView { context.coordinator.makeView(source: source, dark: colorScheme == .dark, accent: settings.accent.hex) }
    func updateUIView(_ view: WKWebView, context: Context) { context.coordinator.update(source, isActive: isActive, dark: colorScheme == .dark, accent: settings.accent.hex) }
}
#endif

@MainActor
final class PreviewCoordinator: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var source = ""
    private var ready = false
    private var dark = true
    private var accent = "#BAE87D"
    private var renderedSource: String?
    private var generation = 0
    private let onError: (PreviewFailure?) -> Void

    init(onError: @escaping (PreviewFailure?) -> Void) { self.onError = onError }

    private func setVisible(_ visible: Bool) {
        #if os(macOS)
        webView?.alphaValue = visible ? 1 : 0
        #else
        webView?.alpha = visible ? 1 : 0
        #endif
    }
    func makeView(source: String, dark: Bool, accent: String) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Apply the appearance before the document's first paint, not in didFinish.
        let theme = "document.documentElement.dataset.appearance = '\(dark ? "dark" : "light")'; document.documentElement.style.setProperty('--accent', '\(accent)');"
        configuration.userContentController.addUserScript(WKUserScript(source: theme, injectionTime: .atDocumentStart, forMainFrameOnly: true))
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
        setVisible(false)
        self.source = source
        self.dark = dark
        self.accent = accent
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            DispatchQueue.main.async { [weak self] in self?.onError(.missingResources) }
        }
        return view
    }
    func update(_ text: String, isActive: Bool, dark: Bool, accent: String) {
        let changed = text != source || self.dark != dark || self.accent != accent
        source = text
        self.dark = dark
        self.accent = accent
        // Invalidate pending completions so an old render cannot reveal stale content.
        if changed {
            generation += 1
            renderedSource = nil
            setVisible(false)
        }
        // Editing does not run Markdown/KaTeX on every keystroke.
        if isActive && (changed || renderedSource != source) { render() }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        render()
    }
    private func render() {
        guard ready, let webView else { return }
        generation += 1
        let currentGeneration = generation
        renderedSource = source
        webView.callAsyncJavaScript("""
            document.documentElement.dataset.appearance = dark ? 'dark' : 'light';
            document.documentElement.style.setProperty('--accent', accent);
            window.renderNote(source);
            // Formula fonts are loaded lazily, after KaTeX inserts its markup.
            document.body.getBoundingClientRect();
            await document.fonts.ready;
            """, arguments: ["source": source, "dark": dark, "accent": accent], in: nil, in: .page) { [weak self] result in
                guard let self, self.generation == currentGeneration else { return }
                switch result {
                case .success:
                    self.onError(nil)
                    self.setVisible(true)
                case .failure:
                    self.onError(.loadFailed)
                }
            }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failNavigation()
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failNavigation()
    }
    private func failNavigation() {
        ready = false
        generation += 1
        setVisible(false)
        onError(.loadFailed)
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Preview is local-only. Links are selectable, but cannot navigate the embedded renderer.
        decisionHandler(navigationAction.navigationType == .linkActivated ? .cancel : .allow)
    }
}
