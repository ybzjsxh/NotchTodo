import Foundation

/// A depth-one PROPFIND can return multiple propstat elements, each with its own status.
final class WebDAVListing: NSObject, XMLParserDelegate {
    private static let maxBytes = 8 * 1024 * 1024
    private static let maxEntries = 20_000
    private static let maxHrefBytes = 4 * 1024
    private static let maxETagBytes = 1 * 1024
    private var stack: [String] = []
    private var content = ""
    private var href = ""
    private var status = ""
    private var responseStatus = ""
    private var propertyTag = ""
    private var etag = ""
    private var files: [UUID: String] = [:]
    private var isMultistatus = false
    private var sawDirectory = false
    private var invalid = false
    private let directory: URL
    private let expectedFile: String?
    private var sawExpectedFile = false

    init(directory: URL, expecting file: String?) {
        self.directory = directory
        expectedFile = file
    }

    func parse(_ data: Data) throws -> [UUID: String] {
        guard data.count <= Self.maxBytes else { throw WebDAVFailure.tooLarge }
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse(), isMultistatus, sawDirectory, !invalid, expectedFile == nil || sawExpectedFile else { throw WebDAVFailure.listing }
        return files
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = namespaceURI == "DAV:" ? elementName : ""
        if stack.isEmpty { isMultistatus = name == "multistatus" }
        stack.append(name)
        content = ""
        if name == "response" { href = ""; etag = ""; responseStatus = "" }
        if name == "propstat" { status = ""; propertyTag = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { content += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = stack.removeLast()
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (name, stack.last) {
        case ("href", "response"): href = text
        case ("getetag", "prop"): propertyTag = text
        case ("status", "propstat"): status = text
        case ("status", "response"): responseStatus = text
        case ("propstat", "response"):
            if status.split(separator: " ").dropFirst().first == "200" && !propertyTag.isEmpty { etag = propertyTag }
        case ("response", "multistatus"): addResponse()
        default: break
        }
        content = ""
    }

    private func addResponse() {
        guard !href.isEmpty, href.utf8.count <= Self.maxHrefBytes,
              let url = URL(string: href, relativeTo: directory)?.absoluteURL else {
            invalid = true
            return
        }
        if !responseStatus.isEmpty && responseStatus.split(separator: " ").dropFirst().first != "200" {
            invalid = true
            return
        }
        let path = url.standardized.path
        if path == directory.standardized.path { sawDirectory = true; return }
        guard url.deletingLastPathComponent().standardized.path == directory.standardized.path else { return }
        if url.lastPathComponent == expectedFile, !etag.isEmpty { sawExpectedFile = true }
        guard url.pathExtension == "plist", let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        else { return }
        guard !etag.isEmpty, etag.utf8.count <= Self.maxETagBytes, files.count < Self.maxEntries else {
            invalid = true
            return
        }
        files[id] = etag
    }
}
