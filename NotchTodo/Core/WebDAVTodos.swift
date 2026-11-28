import Foundation

private final class WebDAVAuthentication: NSObject, URLSessionTaskDelegate {
    let username: String
    let password: String
    init(username: String, password: String) { self.username = username; self.password = password }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let method = challenge.protectionSpace.authenticationMethod
        if [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest].contains(method),
           !username.isEmpty, challenge.previousFailureCount == 0 {
            completionHandler(.useCredential, URLCredential(user: username, password: password, persistence: .none))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class WebDAVTodos: TodoCloudService {
    private let endpoint: WebDAVEndpoint
    private let session: URLSession
    init(endpoint: WebDAVEndpoint, password: String) {
        self.endpoint = endpoint
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        session = URLSession(configuration: config, delegate: WebDAVAuthentication(username: endpoint.username, password: password),
                             delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    func account() async throws -> String { endpoint.identity }

    private func request(_ method: String, _ url: URL, headers: [String: String] = [:], body: Data? = nil,
                         accepting: [Int]) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.allHTTPHeaderFields = headers
        if method == "PUT" { request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type") }
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WebDAVFailure.listing }
        if (300..<400).contains(http.statusCode) { throw WebDAVFailure.redirect }
        guard accepting.contains(http.statusCode) else { throw WebDAVFailure.http(http.statusCode) }
        return (data, http)
    }

    private func list(depth: Int, expecting file: String? = nil) async throws -> [UUID: String] {
        let xml = Data(#"<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>"#.utf8)
        let (data, _) = try await request("PROPFIND", endpoint.directory,
                                          headers: ["Depth": String(depth), "Content-Type": "application/xml"],
                                          body: xml, accepting: [207])
        return try WebDAVListing(directory: endpoint.directory, expecting: file).parse(data)
    }

    func openZone(for account: String, createIfMissing: Bool) async throws {
        do {
            _ = try await list(depth: 0)
        } catch WebDAVFailure.http(404) where createIfMissing {
            // A second device may have created the collection meanwhile (405).
            _ = try await request("MKCOL", endpoint.directory, accepting: [201, 405])
            _ = try await list(depth: 0)
        }
    }

    static func strongTag(_ value: String?) -> String? {
        guard let value, value.count >= 2, value.first == "\"", value.last == "\"",
              !value.dropFirst().dropLast().contains("\"") else { return nil }
        return value
    }

    private func readVersioned(_ url: URL) async throws -> (Data, String) {
        var (data, response) = try await request("GET", url, accepting: [200])
        if response.value(forHTTPHeaderField: "ETag")?.hasPrefix("W/") == true {
            // Apache mod_dav uses a weak validator during the first second after a write.
            try await Task.sleep(for: .milliseconds(1200))
            (data, response) = try await request("GET", url, accepting: [200])
        }
        guard let tag = Self.strongTag(response.value(forHTTPHeaderField: "ETag")) else { throw WebDAVFailure.etag }
        return (data, tag)
    }

    private func file(_ id: UUID) -> URL { endpoint.directory.appendingPathComponent(id.uuidString + ".plist") }

    func changes(for account: String, after token: Data?) async throws -> TodoCloudPage {
        var known = try token.map { try JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        let listing = try await list(depth: 1)
        let changed = listing.keys.filter { listing[$0] != known[$0.uuidString] }.sorted { $0.uuidString < $1.uuidString }
        let deletions = known.keys.compactMap(UUID.init(uuidString:)).filter { listing[$0] == nil }
        for id in deletions {
            // An incomplete directory listing must never delete tasks on every device.
            let (_, response) = try await request("HEAD", file(id), accepting: [200, 404, 410])
            guard response.statusCode != 200 else { throw WebDAVFailure.listing }
            known.removeValue(forKey: id.uuidString)
        }
        var records: [TodoCloudState.Record] = []
        var images: [UUID: Data] = [:]
        for id in changed.prefix(5) {
            let (data, tag) = try await readVersioned(file(id))
            let payload = try PropertyListDecoder().decode(TodoCloudPayload.self, from: data)
            try payload.validate(id: id.uuidString)
            records.append(.init(item: payload.item, systemFields: Data(tag.utf8)))
            images.merge(payload.images) { current, _ in current }
            known[id.uuidString] = tag
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return .init(records: records, images: images, deletions: deletions, token: try encoder.encode(known),
                     more: changed.count > records.count)
    }

    func save(_ item: TodoItem, fields: Data?, for account: String, from repository: TodoRepository) async throws -> Data {
        var images: [UUID: Data] = [:]
        for image in item.images {
            guard let data = try repository.imageData(for: image.id) else { throw CocoaError(.fileReadNoSuchFile) }
            images[image.id] = data
        }
        let payload = TodoCloudPayload(item: item, images: images)
        try payload.validate(id: item.id.uuidString)
        let encoded = try PropertyListEncoder().encode(payload)
        let condition: [String: String]
        if let fields {
            guard let tag = Self.strongTag(String(data: fields, encoding: .utf8)) else { throw WebDAVFailure.etag }
            condition = ["If-Match": tag]
        } else { condition = ["If-None-Match": "*"] }
        let url = file(item.id)
        let (_, http) = try await request("PUT", url, headers: condition, body: encoded, accepting: [200, 201, 204, 412])
        guard http.statusCode != 412 else { throw WebDAVFailure.conflict }
        if let tag = Self.strongTag(http.value(forHTTPHeaderField: "ETag")) { return Data(tag.utf8) }
        // Some servers only return their validator on GET.
        let (stored, tag) = try await readVersioned(url)
        guard stored == encoded else { throw WebDAVFailure.conflict }
        return Data(tag.utf8)
    }

    func testConnection() async throws {
        try await openZone(for: endpoint.identity, createIfMissing: true)
        let url = endpoint.directory.appendingPathComponent("probe-" + UUID().uuidString)
        let bytes = Data(UUID().uuidString.utf8)
        _ = try await request("PUT", url, headers: ["If-None-Match": "*"], body: bytes, accepting: [201, 204, 200])
        do {
            _ = try await list(depth: 1, expecting: url.lastPathComponent)
            let (stored, tag) = try await readVersioned(url)
            guard stored == bytes else { throw WebDAVFailure.mismatch }
            for condition in [["If-Match": "\"absent-\(UUID().uuidString)\""], ["If-None-Match": "*"]] {
                let (_, result) = try await request("PUT", url, headers: condition, body: bytes, accepting: [200, 201, 204, 412])
                guard result.statusCode == 412 else { throw WebDAVFailure.etag }
            }
            _ = try await request("PUT", url, headers: ["If-Match": tag], body: bytes, accepting: [200, 204])
        } catch {
            _ = try? await request("DELETE", url, accepting: [200, 204, 404])
            throw error
        }
        _ = try await request("DELETE", url, accepting: [200, 204])
    }
}
