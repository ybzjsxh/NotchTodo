import SwiftUI
import WebKit

enum PreviewFailure: String {
    case missingResources = "preview.missingResources"
    case loadFailed = "preview.loadFailed"
}

struct PreviewChecklist {
    let anchorPrefix: String
    let states: [Bool]
    let fallbackLabel: String
    var titles: [String] = []
}

enum NoteImageURL {
    static let scheme = "notchtodo-image"

    static func string(for id: UUID) -> String { "\(scheme)://local/\(id.uuidString.lowercased())" }

    static func id(in source: String?) -> UUID? {
        let prefix = "\(scheme)://local/"
        guard let source, source.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(source.dropFirst(prefix.count)))
    }
}

struct NoteImageLoader: Sendable {
    let data: @Sendable (UUID) -> Data?
}

// Keep the renderer mounted while the editor is visible.
struct WebMarkdownPreview: View {
    var source: String
    var isActive = true
    var checklist: PreviewChecklist? = nil
    var typography: NoteTypography
    var scale: CGFloat
    var imageLoader = NoteImageLoader { _ in nil }
    var onImageOpen: (UUID) -> Void = { _ in }
    var onChecklistChange: (Int, Bool) -> Void = { _, _ in }
    @Environment(\.appLanguage) private var language
    @State private var error: PreviewFailure?

    var body: some View {
        MarkdownWebView(
            source: source, isActive: isActive, checklist: checklist, typography: typography, scale: scale,
            imageLoader: imageLoader, onImageOpen: onImageOpen, onChecklistChange: onChecklistChange, onError: { error = $0 }
        )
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
    var checklist: PreviewChecklist?
    var typography: NoteTypography
    var scale: CGFloat
    var imageLoader: NoteImageLoader
    var onImageOpen: (UUID) -> Void
    var onChecklistChange: (Int, Bool) -> Void
    var onError: (PreviewFailure?) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator(onError: onError) }
    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.loadImage = imageLoader.data
        return context.coordinator.makeView(
            source: source, dark: colorScheme == .dark,
            accent: settings.accent.palette(for: colorScheme).inkHex)
    }
    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.loadImage = imageLoader.data
        context.coordinator.onImageOpen = onImageOpen
        context.coordinator.onChecklistChange = onChecklistChange
        context.coordinator.update(
            source, isActive: isActive, dark: colorScheme == .dark,
            accent: settings.accent.palette(for: colorScheme).inkHex,
            checklist: checklist, typography: typography, scale: scale)
    }
}
#else
private struct MarkdownWebView: UIViewRepresentable {
    var source: String
    var isActive: Bool
    var checklist: PreviewChecklist?
    var typography: NoteTypography
    var scale: CGFloat
    var imageLoader: NoteImageLoader
    var onImageOpen: (UUID) -> Void
    var onChecklistChange: (Int, Bool) -> Void
    var onError: (PreviewFailure?) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var settings = AppSettings.shared
    func makeCoordinator() -> PreviewCoordinator { PreviewCoordinator(onError: onError) }
    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.loadImage = imageLoader.data
        return context.coordinator.makeView(
            source: source, dark: colorScheme == .dark,
            accent: settings.accent.palette(for: colorScheme).inkHex)
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.loadImage = imageLoader.data
        context.coordinator.onImageOpen = onImageOpen
        context.coordinator.onChecklistChange = onChecklistChange
        context.coordinator.update(
            source, isActive: isActive, dark: colorScheme == .dark,
            accent: settings.accent.palette(for: colorScheme).inkHex,
            checklist: checklist, typography: typography, scale: scale)
    }
}
#endif

@MainActor
final class PreviewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private weak var webView: WKWebView?
    private var source = ""
    private var ready = false
    private var isActive = true
    private var dark = true
    private var accent = "#BAE87D"
    private var typography = NoteTypography()
    private var scale: CGFloat = 1
    private var renderedSource: String?
    private var generation = 0
    private var checklist: PreviewChecklist?
    private let onError: (PreviewFailure?) -> Void
    private let images = NoteImageSchemeHandler()
    var loadImage: @Sendable (UUID) -> Data? {
        get { images.loadImage }
        set { images.loadImage = newValue }
    }
    var onImageOpen: (UUID) -> Void = { _ in }
    var onChecklistChange: (Int, Bool) -> Void = { _, _ in }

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
        configuration.userContentController.add(self, name: "checklistChange")
        configuration.userContentController.add(self, name: "noteImageOpen")
        configuration.setURLSchemeHandler(images, forURLScheme: NoteImageURL.scheme)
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
    func update(_ text: String, isActive: Bool, dark: Bool, accent: String, checklist: PreviewChecklist? = nil,
                typography: NoteTypography = NoteTypography(), scale: CGFloat = 1) {
        let changed = text != source || self.dark != dark || self.accent != accent
            || self.typography != typography || self.scale != scale
            || self.checklist?.anchorPrefix != checklist?.anchorPrefix
            || self.checklist?.fallbackLabel != checklist?.fallbackLabel
        let statesChanged = self.checklist?.states != checklist?.states
        let becameActive = isActive && !self.isActive
        source = text
        self.dark = dark
        self.accent = accent
        self.typography = typography
        self.scale = scale
        self.isActive = isActive
        self.checklist = checklist
        // Invalidate pending completions so an old render cannot reveal stale content.
        if changed {
            generation += 1
            renderedSource = nil
            setVisible(false)
        }
        // Editing does not run Markdown/KaTeX on every keystroke.
        guard isActive else { return }
        if changed || renderedSource != source {
            render()
        } else if statesChanged || becameActive, let checklist {
            webView?.callAsyncJavaScript(
                "window.syncChecklist(states, generation);",
                arguments: ["states": checklist.states, "generation": generation],
                in: nil, in: .page, completionHandler: nil
            )
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        render()
    }
    private func render() {
        guard ready, isActive, let webView else { return }
        generation += 1
        let currentGeneration = generation
        renderedSource = source
        webView.callAsyncJavaScript("""
            document.documentElement.dataset.appearance = dark ? 'dark' : 'light';
            const style = document.documentElement.style;
            style.setProperty('--accent', accent);
            style.setProperty('--note-size', pointSize + 'px');
            style.setProperty('--note-body', bodyFont);
            style.setProperty('--note-heading', headingFont);
            style.setProperty('--note-code', codeFont);
            window.renderNote(source, anchorPrefix, states, fallbackLabel, generation);
            // Formula fonts are loaded lazily, after KaTeX inserts its markup.
            document.body.getBoundingClientRect();
            await document.fonts.ready;
            """, arguments: [
                "source": source, "dark": dark, "accent": accent,
                "pointSize": typography.pointSize * scale,
                "bodyFont": typography.body.cssFamily(fallback: "-apple-system, sans-serif"),
                "headingFont": typography.heading.cssFamily(fallback: "-apple-system, sans-serif"),
                "codeFont": typography.code.cssFamily(fallback: "ui-monospace, monospace"),
                "anchorPrefix": checklist?.anchorPrefix ?? "", "states": checklist?.states ?? [],
                "fallbackLabel": checklist?.fallbackLabel ?? "", "generation": currentGeneration
            ], in: nil, in: .page) { [weak self] result in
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
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard isActive, ready, message.frameInfo.isMainFrame, message.webView === webView,
              let payload = message.body as? [String: Any], payload["generation"] as? Int == generation else { return }
        switch message.name {
        case "checklistChange":
            guard let index = payload["index"] as? Int, checklist?.states.indices.contains(index) == true,
                  let checked = payload["checked"] as? Bool else { return }
            onChecklistChange(index, checked)
        case "noteImageOpen":
            if let id = NoteImageURL.id(in: payload["source"] as? String) { onImageOpen(id) }
        default: break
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

@MainActor
private final class NoteImageSchemeHandler: NSObject, WKURLSchemeHandler {
    var loadImage: @Sendable (UUID) -> Data? = { _ in nil }
    private var requests: [ObjectIdentifier: Task<Void, Never>] = [:]

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, let id = NoteImageURL.id(in: url.absoluteString) else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let key = ObjectIdentifier(urlSchemeTask)
        let loadImage = loadImage
        requests[key] = Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) { loadImage(id) }.value
            guard !Task.isCancelled else { return }
            self?.requests.removeValue(forKey: key)
            guard let data else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let mimeType = data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
            urlSchemeTask.didReceive(URLResponse(url: url, mimeType: mimeType, expectedContentLength: data.count, textEncodingName: nil))
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        requests.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }
}

private extension NoteFont {
    func cssFamily(fallback: String) -> String {
        self == .automatic ? fallback : "\"\(rawValue)\", \(fallback)"
    }
}
