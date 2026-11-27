import SwiftUI
import CoreText
import Markdown
import MarkdownView

/// Native text and math; parsing stays cached while the editor is visible.
struct MarkdownPreview: View {
    var source: String
    var isActive: Bool
    var checklist: PreviewChecklist?
    var typography: NoteTypography
    var pointSize: CGFloat
    var imageFiles: NoteImageFiles
    var onImageOpen: (UUID) -> Void
    var onChecklistToggle: (Int) -> Void
    @Environment(\.appLanguage) private var language
    @State private var displayedSource: String
    @State private var checklistCache = ChecklistLayoutCache()

    init(source: String, isActive: Bool = true, checklist: PreviewChecklist? = nil,
         typography: NoteTypography, pointSize: CGFloat, imageFiles: NoteImageFiles,
         onImageOpen: @escaping (UUID) -> Void,
         onChecklistToggle: @escaping (Int) -> Void = { _ in }) {
        self.source = source
        self.isActive = isActive
        self.checklist = checklist
        self.typography = typography
        self.pointSize = pointSize
        self.imageFiles = imageFiles
        self.onImageOpen = onImageOpen
        self.onChecklistToggle = onChecklistToggle
        _displayedSource = State(initialValue: source)
    }

    var body: some View {
        let placeholder = language.text("preview.image")
        ScrollView {
            MarkdownReader(isActive ? source : displayedSource) { parsed in
                Group {
                    if let checklist {
                        let layout = checklistCache.layout(for: parsed, anchorPrefix: checklist.anchorPrefix)
                        MarkdownView(layout.document)
                            .markdownElementRenderer(.blockDirective(
                                ChecklistListRenderer(layout: layout, checklist: checklist, onToggle: onChecklistToggle),
                                name: NativeChecklistLayout.directiveName
                            ))
                    } else {
                        MarkdownView(parsed)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .markdownFontGroup(NoteMarkdownFonts(typography: typography, pointSize: pointSize))
            .markdownMathRenderingEnabled()
            .markdownElementRenderer(.image(OfflineImagePlaceholder(placeholder: placeholder), urlScheme: "http"))
            .markdownElementRenderer(.image(OfflineImagePlaceholder(placeholder: placeholder), urlScheme: "https"))
            .markdownElementRenderer(.image(EmbeddedImageRenderer(placeholder: placeholder), urlScheme: "data"))
            .markdownElementRenderer(.image(
                NoteImageRenderer(files: imageFiles, placeholder: placeholder, onOpen: onImageOpen),
                urlScheme: NoteImageURL.scheme
            ))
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

private struct NoteImageRenderer: MarkdownImageRenderer {
    let files: NoteImageFiles
    let placeholder: String
    let onOpen: (UUID) -> Void

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if let id = NoteImageURL.id(in: configuration.url.absoluteString),
           let image = files.images.first(where: { $0.id == id }) {
            let label = configuration.alternativeText ?? image.name
            Button { onOpen(id) } label: {
                TodoImageView(id: id, label: label, files: files, maxPixels: 1600)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        } else {
            Text(configuration.alternativeText ?? placeholder).foregroundStyle(.secondary)
        }
    }
}

private struct NoteMarkdownFonts: MarkdownFontGroup {
    let typography: NoteTypography
    let pointSize: CGFloat
    private let defaults = DefaultFontGroup.automatic

    var h1: any CustomCTFontConvertible { scaled(defaults.h1, using: typography.heading) }
    var h2: any CustomCTFontConvertible { scaled(defaults.h2, using: typography.heading) }
    var h3: any CustomCTFontConvertible { scaled(defaults.h3, using: typography.heading) }
    var h4: any CustomCTFontConvertible { scaled(defaults.h4, using: typography.heading) }
    var h5: any CustomCTFontConvertible { scaled(defaults.h5, using: typography.heading) }
    var h6: any CustomCTFontConvertible { scaled(defaults.h6, using: typography.heading) }
    var body: any CustomCTFontConvertible { scaled(defaults.body, using: typography.body) }
    var blockQuote: any CustomCTFontConvertible { scaled(defaults.blockQuote, using: typography.body) }
    var codeBlock: any CustomCTFontConvertible { scaled(defaults.codeBlock, using: typography.code) }
    var tableHeader: any CustomCTFontConvertible { scaled(defaults.tableHeader, using: typography.body) }
    var tableBody: any CustomCTFontConvertible { body }
    var inlineMath: any CustomCTFontConvertible { scaled(defaults.inlineMath) }
    var displayMath: any CustomCTFontConvertible { scaled(defaults.displayMath) }

    private func scaled(_ font: any CustomCTFontConvertible, using selection: NoteFont = .automatic) -> CTFont {
        let base = font.ctFont
        let size = pointSize * CTFontGetSize(base) / CTFontGetSize(defaults.body.ctFont)
        return selection.font(at: size, matching: base)
    }
}

private final class ChecklistLayoutCache {
    private var anchorPrefix: String?
    private var layout: NativeChecklistLayout?

    func layout(for parsed: MarkdownParseResult, anchorPrefix: String) -> NativeChecklistLayout {
        if self.anchorPrefix == anchorPrefix, let layout,
           layout.document.sourceSnapshot.text == parsed.sourceSnapshot.text {
            return layout
        }
        let layout = NativeChecklistLayout(parsed, anchorPrefix: anchorPrefix)
        self.anchorPrefix = anchorPrefix
        self.layout = layout
        return layout
    }
}

struct NativeChecklistLayout {
    struct Row {
        let index: Int?
        let marker: String
        let content: MarkdownParseResult
    }

    struct List {
        let rows: [Row]
        let indentation: CGFloat
    }

    static let directiveName = "NotchTodoChecklist"
    let document: MarkdownParseResult
    let lists: [List]

    init(_ parsed: MarkdownParseResult, anchorPrefix: String) {
        var builder = Builder(parsed: parsed, anchorPrefix: anchorPrefix)
        var document = parsed
        if let rewritten = builder.rewrite(parsed.document) as? Document {
            document.document = rewritten
        }
        self.document = document
        lists = builder.lists
    }

    private struct Builder {
        let parsed: MarkdownParseResult
        let anchorPrefix: String
        var lists: [List] = []

        // Keep native block rendering, including block quotes, and replace only lists with task rows.
        mutating func rewrite(_ node: any Markup) -> (any Markup)? {
            if let list = node as? any ListItemContainer {
                let items = Array(list.listItems)
                let indices = items.map(taskIndex)
                if indices.contains(where: { $0 != nil }) {
                    let rows = items.enumerated().map { offset, item in
                        row(for: item, index: indices[offset], number: (list as? OrderedList).map { $0.startIndex + UInt(offset) })
                    }
                    let id = lists.count
                    lists.append(List(rows: rows, indentation: list.parent is ListItem ? 0 : 12))
                    return BlockDirective(name: NativeChecklistLayout.directiveName, argumentText: "id: \"\(id)\"")
                }
            }
            guard node is Document || node is BlockQuote || node is ListItem || node is any ListItemContainer else {
                return nil
            }
            var changed = false
            let children = node.children.map { child in
                guard let replacement = rewrite(child) else { return child }
                changed = true
                return replacement
            }
            return changed ? node.withUncheckedChildren(children) : nil
        }

        private func taskIndex(_ item: ListItem) -> Int? {
            guard let paragraph = item.child(at: 0) as? Paragraph,
                  let link = paragraph.child(at: 0) as? Markdown.Link,
                  let destination = link.destination, destination.hasPrefix("#" + anchorPrefix) else { return nil }
            return Int(destination.dropFirst(anchorPrefix.count + 1))
        }

        private mutating func row(for item: ListItem, index: Int?, number: UInt?) -> Row {
            var blocks = Array(item.blockChildren)
            if index != nil, let paragraph = blocks.first as? Paragraph {
                var label = Array(paragraph.inlineChildren.dropFirst())
                if var text = label.first as? Markdown.Text {
                    text.string = String(text.string.drop(while: { $0 == " " || $0 == "\t" }))
                    if text.string.isEmpty { label.removeFirst() } else { label[0] = text }
                }
                if label.isEmpty { blocks.removeFirst() } else { blocks[0] = Paragraph(label) }
            }
            var content = parsed
            content.document = Document(blocks.map { rewrite($0) as? any BlockMarkup ?? $0 })
            return Row(index: index, marker: number.map { "\($0)." } ?? "•", content: content)
        }
    }
}

private struct ChecklistListRenderer: MarkdownBlockDirectiveRenderer {
    let layout: NativeChecklistLayout
    let checklist: PreviewChecklist
    let onToggle: (Int) -> Void

    func makeBody(configuration: Configuration) -> some View {
        if let argument = configuration.arguments.first?.value, let id = Int(argument),
           layout.lists.indices.contains(id) {
            let list = layout.lists[id]
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(list.rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let index = row.index, checklist.states.indices.contains(index) {
                            let title = checklist.titles.indices.contains(index) ? checklist.titles[index] : ""
                            ChecklistButton(
                                title: title.isEmpty ? checklist.fallbackLabel : title,
                                isChecked: checklist.states[index],
                                action: { onToggle(index) }
                            )
                        } else {
                            SwiftUI.Text(row.marker)
                                .monospacedDigit()
                                .frame(minWidth: 20)
                                .accessibilityHidden(true)
                        }
                        MarkdownView(row.content)
                    }
                }
            }
            .padding(.leading, list.indentation)
        }
    }
}

private struct ChecklistButton: View {
    let title: String
    let isChecked: Bool
    let action: () -> Void
    @Environment(\.appLanguage) private var language

    var body: some View {
        Button(action: action) {
            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                .foregroundStyle(isChecked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(minWidth: 20, minHeight: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(language.text(isChecked ? "list.completed" : "list.pending"))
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
