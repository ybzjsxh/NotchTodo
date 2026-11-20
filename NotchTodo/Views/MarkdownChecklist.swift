import Foundation
import Markdown

struct MarkdownChecklist {
    private struct Entry {
        let offset: Int
        let isChecked: Bool
    }

    let source: String
    private let entries: [Entry]
    private static let marker = try! NSRegularExpression(
        pattern: #"^(?:[-+*]|[0-9]{1,9}[.)])[ \t]+\[([ xX])\](?=[ \t\r\n]|$)"#
    )

    init(_ source: String) {
        self.source = source
        guard source.contains("[ ]") || source.contains("[x]") || source.contains("[X]") else {
            entries = []
            return
        }

        let bytes = Array(source.utf8)
        var lineOffsets = [0]
        for (index, byte) in bytes.enumerated() {
            if byte == UInt8(ascii: "\n") ||
                (byte == UInt8(ascii: "\r") && (index + 1 == bytes.count || bytes[index + 1] != UInt8(ascii: "\n"))) {
                lineOffsets.append(index + 1)
            }
        }
        var entries: [Entry] = []
        Self.collect(in: Document(parsing: source), bytes: bytes, lineOffsets: lineOffsets, into: &entries)
        self.entries = entries
    }

    var states: [Bool] { entries.map(\.isChecked) }
    var count: Int { entries.count }
    var completed: Int { entries.count(where: \.isChecked) }

    var titles: [String] {
        guard !entries.isEmpty else { return [] }
        let bytes = Array(source.utf8)
        return entries.map { entry in
            let text = bytes[(entry.offset + 2)...].prefix { $0 != UInt8(ascii: "\n") && $0 != UInt8(ascii: "\r") }
            return String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }
    }

    func setting(_ index: Int, checked: Bool) -> MarkdownChecklist {
        guard entries.indices.contains(index), entries[index].isChecked != checked else { return self }
        var bytes = Array(source.utf8)
        let offset = entries[index].offset
        bytes[offset] = checked ? UInt8(ascii: "x") : UInt8(ascii: " ")
        var changed = entries
        changed[index] = Entry(offset: offset, isChecked: checked)
        return MarkdownChecklist(source: String(decoding: bytes, as: UTF8.self), entries: changed)
    }

    // Give each rendered control the exact source entry, even when task labels repeat.
    func previewSource(anchorPrefix: String) -> String {
        guard !entries.isEmpty else { return source }
        let bytes = Array(source.utf8)
        var annotated: [UInt8] = []
        var start = 0
        for (index, entry) in entries.enumerated() {
            annotated += bytes[start..<(entry.offset - 1)]
            annotated += "[☐](#\(anchorPrefix)\(index))".utf8
            start = entry.offset + 2
        }
        annotated += bytes[start...]
        return String(decoding: annotated, as: UTF8.self)
    }

    private init(source: String, entries: [Entry]) {
        self.source = source
        self.entries = entries
    }

    private static func collect(in node: any Markup, bytes: [UInt8], lineOffsets: [Int], into entries: inout [Entry]) {
        // cmark can leave the marker as paragraph text in quoted lists.
        if let item = node as? ListItem, item.checkbox != nil || item.child(at: 0) is Paragraph,
           let start = item.range?.lowerBound,
           lineOffsets.indices.contains(start.line - 1) {
            let offset = lineOffsets[start.line - 1] + start.column - 1
            if bytes.indices.contains(offset) {
                let lineEnd = start.line < lineOffsets.count ? lineOffsets[start.line] : bytes.count
                let line = String(decoding: bytes[offset..<lineEnd], as: UTF8.self)
                if let match = marker.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) {
                    // The list marker, intervening whitespace and opening bracket are all ASCII.
                    let markerOffset = offset + match.range(at: 1).location
                    entries.append(Entry(offset: markerOffset, isChecked: bytes[markerOffset] != UInt8(ascii: " ")))
                }
            }
        }
        for child in node.children {
            collect(in: child, bytes: bytes, lineOffsets: lineOffsets, into: &entries)
        }
    }
}
