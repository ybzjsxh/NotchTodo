import SwiftUI
import MarkdownView

/// Native text and math; parsing stays cached while the editor is visible.
struct MarkdownPreview: View {
    var source: String
    var isActive: Bool
    @Environment(\.appLanguage) private var language
    @State private var displayedSource: String

    init(source: String, isActive: Bool = true) {
        self.source = source
        self.isActive = isActive
        _displayedSource = State(initialValue: source)
    }

    var body: some View {
        let placeholder = language.text("preview.image")
        ScrollView {
            MarkdownReader(isActive ? source : displayedSource) { parsed in
                MarkdownView(parsed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .markdownMathRenderingEnabled()
            .markdownElementRenderer(.image(OfflineImagePlaceholder(placeholder: placeholder), urlScheme: "http"))
            .markdownElementRenderer(.image(OfflineImagePlaceholder(placeholder: placeholder), urlScheme: "https"))
            .markdownElementRenderer(.image(EmbeddedImageRenderer(placeholder: placeholder), urlScheme: "data"))
            .textSelection(.enabled)
            .padding(.vertical, 4)
        }
        // Match the existing local-only preview's link behavior.
        .environment(\.openURL, OpenURLAction { _ in .handled })
        .onChange(of: source) { _, value in
            if isActive { displayedSource = value }
        }
        .onChange(of: isActive) { _, active in
            if active { displayedSource = source }
        }
    }
}

private struct OfflineImagePlaceholder: MarkdownImageRenderer {
    let placeholder: String

    func makeBody(configuration: Configuration) -> some View {
        Text(configuration.alternativeText ?? placeholder)
            .foregroundStyle(.secondary)
    }
}

private struct EmbeddedImageRenderer: MarkdownImageRenderer {
    let placeholder: String

    func makeBody(configuration: Configuration) -> some View {
        let parts = configuration.url.absoluteString.split(separator: ",", maxSplits: 1)
        if parts.count == 2, parts[0].contains(";base64"),
           let data = Data(base64Encoded: String(parts[1])) {
            #if os(macOS)
            if let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit()
            } else { Text(configuration.alternativeText ?? placeholder) }
            #else
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else { Text(configuration.alternativeText ?? placeholder) }
            #endif
        } else { Text(configuration.alternativeText ?? placeholder) }
    }
}
