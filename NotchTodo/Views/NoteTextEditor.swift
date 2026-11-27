import SwiftUI
import CoreText
import UniformTypeIdentifiers

private enum PastedNoteImage: Sendable {
    case file(URL)
    case data(Data, name: String)

    func makeDraft() throws -> TodoImageImport {
        switch self {
        case .file(let url): try TodoImageImport(from: url)
        case .data(let bytes, let name): try TodoImageImport(data: bytes, name: name)
        }
    }

    static func preferredType(in identifiers: [String]) -> String? {
        let images = identifiers.filter { UTType($0)?.conforms(to: .image) == true }
        return images.first { $0 == UTType.png.identifier }
            ?? images.first { $0 != UTType.image.identifier }
            ?? images.first
    }
}

#if os(macOS)
import AppKit

struct NoteTextEditor: NSViewRepresentable {
    @Binding var text: String
    let font: CTFont
    let imageName: String
    let onImagePasteStart: () -> Void
    let onImagePasteEnd: ([TodoImageImport], Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true

        let textView = NotePasteTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: 8)
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NotePasteTextView else { return }
        context.coordinator.text = $text
        textView.imageName = imageName
        textView.onImagePasteStart = onImagePasteStart
        textView.onImagePasteEnd = onImagePasteEnd
        if !textView.string.utf8.elementsEqual(text.utf8) { textView.string = text }
        if textView.font != font as NSFont { textView.font = font as NSFont }
        if textView.textColor != .labelColor { textView.textColor = .labelColor }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            if let textView = notification.object as? NSTextView { text.wrappedValue = textView.string }
        }
    }
}

private final class NotePasteTextView: NSTextView {
    var imageName = ""
    var onImagePasteStart: () -> Void = {}
    var onImagePasteEnd: ([TodoImageImport], Bool) -> Void = { _, _ in }
    private var loadingImages = false

    private static let imageFileOptions: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true,
        .urlReadingContentsConformToTypes: [UTType.image.identifier]
    ]

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, !loadingImages {
            let pasteboard = NSPasteboard.general
            if PastedNoteImage.preferredType(in: (pasteboard.types ?? []).map(\.rawValue)) != nil ||
                pasteboard.canReadObject(forClasses: [NSURL.self], options: Self.imageFileOptions) { return true }
        }
        return super.validateUserInterfaceItem(item)
    }

    override func paste(_ sender: Any?) {
        guard isEditable, !loadingImages else { return }
        let pasteboard = NSPasteboard.general
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: Self.imageFileOptions) as? [URL] ?? []
        let sources: [PastedNoteImage]
        if files.isEmpty {
            sources = (pasteboard.pasteboardItems ?? []).compactMap { item in
                guard let type = PastedNoteImage.preferredType(in: item.types.map(\.rawValue)),
                      let data = item.data(forType: NSPasteboard.PasteboardType(type)) else { return nil }
                return .data(data, name: imageName)
            }
        } else {
            sources = files.map(PastedNoteImage.file)
        }
        guard !sources.isEmpty else { super.paste(sender); return }

        let selection = selectedRange()
        loadingImages = true
        onImagePasteStart()
        Task {
            let drafts = await Task.detached(priority: .userInitiated) {
                sources.compactMap { try? $0.makeDraft() }
            }.value
            loadingImages = false
            if !drafts.isEmpty {
                insertText(drafts.map(\.attachment.markdown).joined(separator: "\n\n"), replacementRange: selection)
            }
            onImagePasteEnd(drafts, drafts.count != sources.count)
        }
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        !loadingImages && super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }
}
#else
import UIKit

struct NoteTextEditor: UIViewRepresentable {
    @Binding var text: String
    let font: CTFont
    let imageName: String
    let onImagePasteStart: () -> Void
    let onImagePasteEnd: ([TodoImageImport], Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(editor: self) }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.pasteDelegate = context.coordinator
        // UIKit includes image providers in the system Paste menu when rich paste is enabled.
        textView.allowsEditingTextAttributes = true
        textView.pasteConfiguration = UIPasteConfiguration(
            acceptableTypeIdentifiers: [UTType.text.identifier, UTType.image.identifier, UTType.url.identifier]
        )
        textView.backgroundColor = .clear
        textView.text = text
        textView.keyboardDismissMode = .interactive
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.editor = self
        if !textView.text.utf8.elementsEqual(text.utf8) { textView.text = text }
        if textView.font != font as UIFont { textView.font = font as UIFont }
        if textView.textColor != .label { textView.textColor = .label }
    }

    final class Coordinator: NSObject, UITextViewDelegate, UITextPasteDelegate {
        var editor: NoteTextEditor

        init(editor: NoteTextEditor) { self.editor = editor }

        func textViewDidChange(_ textView: UITextView) {
            editor.text = textView.text
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                      suggestedActions: [UIMenuElement]) -> UIMenu? {
            UIMenu(children: suggestedActions.filter { element in
                guard let menu = element as? UIMenu else { return true }
                return menu.identifier != .format && menu.identifier != .textStyle
            })
        }

        func textPasteConfigurationSupporting(_ textPasteConfigurationSupporting: any UITextPasteConfigurationSupporting,
                                             combineItemAttributedStrings strings: [NSAttributedString],
                                             for textRange: UITextRange) -> NSAttributedString {
            let attributes = (textPasteConfigurationSupporting as? UITextView)?.typingAttributes
            return NSAttributedString(string: strings.map(\.string).joined(), attributes: attributes)
        }

        func textPasteConfigurationSupporting(_ textPasteConfigurationSupporting: any UITextPasteConfigurationSupporting,
                                             transform item: any UITextPasteItem) {
            let provider = item.itemProvider
            let imageType = PastedNoteImage.preferredType(in: provider.registeredTypeIdentifiers)
            guard imageType != nil || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
                item.setDefaultResult()
                return
            }
            editor.onImagePasteStart()
            Task {
                let source: PastedNoteImage?
                if let imageType {
                    let data: Data? = await withCheckedContinuation { continuation in
                        _ = provider.loadDataRepresentation(forTypeIdentifier: imageType) { data, _ in
                            continuation.resume(returning: data)
                        }
                    }
                    source = data.map { .data($0, name: provider.suggestedName ?? editor.imageName) }
                } else {
                    let file: URL? = await withCheckedContinuation { continuation in
                        _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                            continuation.resume(returning: object as? URL)
                        }
                    }
                    guard let file, file.isFileURL, UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true else {
                        item.setDefaultResult()
                        editor.onImagePasteEnd([], false)
                        return
                    }
                    source = .file(file)
                }
                let draft = await Task.detached(priority: .userInitiated) { try? source?.makeDraft() }.value
                if let draft {
                    item.setResult(string: draft.attachment.markdown)
                    editor.onImagePasteEnd([draft], false)
                } else {
                    item.setNoResult()
                    editor.onImagePasteEnd([], true)
                }
            }
        }
    }
}
#endif
