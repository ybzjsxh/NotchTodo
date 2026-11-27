import SwiftUI
import Markdown

struct NoteMarkdownImages {
    let source: String
    private let references: [(id: UUID, range: SourceRange?)]

    init(_ source: String) {
        self.source = source
        var references: [(UUID, SourceRange?)] = []
        if source.contains(NoteImageURL.scheme) {
            func collect(_ node: any Markup) {
                if let image = node as? Markdown.Image, let id = NoteImageURL.id(in: image.source) {
                    references.append((id, image.range))
                }
                for child in node.children { collect(child) }
            }
            collect(Document(parsing: source))
        }
        self.references = references
    }

    var ids: Set<UUID> { Set(references.map(\.id)) }

    func removing(_ id: UUID) -> String {
        let ranges = references.filter { $0.id == id }.compactMap(\.range)
        guard !ranges.isEmpty else { return source }
        var bytes = Array(source.utf8)
        var lineOffsets = [0]
        for (index, byte) in bytes.enumerated() {
            if byte == 10 || (byte == 13 && (index + 1 == bytes.count || bytes[index + 1] != 10)) {
                lineOffsets.append(index + 1)
            }
        }
        // cmark ranges use one-based lines and UTF-8 columns.
        for range in ranges.reversed() {
            let firstLine = range.lowerBound.line - 1
            let lastLine = range.upperBound.line - 1
            guard lineOffsets.indices.contains(firstLine), lineOffsets.indices.contains(lastLine) else { continue }
            let start = lineOffsets[firstLine] + range.lowerBound.column - 1
            let end = lineOffsets[lastLine] + range.upperBound.column - 1
            if start >= 0, start <= end, end <= bytes.count { bytes.removeSubrange(start..<end) }
        }
        let remaining = String(decoding: bytes, as: UTF8.self)
        return remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : remaining
    }

    func appending(_ images: [TodoImageAttachment]) -> String {
        guard !images.isEmpty else { return source }
        let blocks = images.map(\.markdown)
        let appended = ([source] + blocks).filter { !$0.isEmpty }.joined(separator: "\n\n")
        // An unclosed code fence can consume everything appended after it.
        if Set(images.map(\.id)).isSubset(of: NoteMarkdownImages(appended).ids) { return appended }
        return (blocks + [source]).joined(separator: "\n\n")
    }
}

extension TodoImageAttachment {
    var markdown: String {
        let name = name.components(separatedBy: .newlines).joined(separator: " ")
        let label = name.reduce(into: "") { result, character in
            if #"\[]*_\`$<>!"#.contains(character) { result.append("\\") }
            result.append(character)
        }
        return "![\(label)](\(NoteImageURL.string(for: id)))"
    }
}

struct NoteImageFiles: Sendable {
    let images: [TodoImageAttachment]
    let drafts: [TodoImageImport]
    let repository: TodoRepository

    func data(for id: UUID) -> Data? {
        guard images.contains(where: { $0.id == id }) else { return nil }
        if let draft = drafts.first(where: { $0.attachment.id == id }) {
            return try? Data(contentsOf: draft.url, options: .mappedIfSafe)
        }
        return try? repository.imageData(for: id)
    }
}

struct TodoImageView: View {
    let id: UUID
    let label: String
    let files: NoteImageFiles
    let maxPixels: Int

    @Environment(\.appLanguage) private var language
    @State private var image: CGImage?
    @State private var loaded = false

    var body: some View {
        Group {
            if let image {
                Image(image, scale: 1, label: Text(label))
                    .resizable()
                    .scaledToFit()
            } else if loaded {
                Label(label.isEmpty ? language.text("editor.imageUnavailable") : label, systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: id) {
            let result = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let data = files.data(for: id) else { return nil }
                return TodoImageAttachment.preview(data: data, maxPixels: maxPixels)
            }.value
            guard !Task.isCancelled else { return }
            image = result
            loaded = true
        }
    }
}
