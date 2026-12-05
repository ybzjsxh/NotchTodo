import Foundation
import Security

enum TodoSyncProvider: String, Codable { case iCloud, webDAV }

struct WebDAVEndpoint: Codable, Equatable {
    let url: URL
    let username: String

    init(address: String, port: String = "", username: String) throws {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw WebDAVFailure.address }
        parts.scheme = scheme
        parts.host = host.lowercased()
        let port = port.trimmingCharacters(in: .whitespacesAndNewlines)
        if !port.isEmpty {
            guard let value = Int(port), (1...65535).contains(value) else { throw WebDAVFailure.port }
            parts.port = value
        }
        if let value = parts.port, !(1...65535).contains(value) { throw WebDAVFailure.port }
        if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
        if !parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath += "/" }
        guard let url = parts.url else { throw WebDAVFailure.address }
        self.url = url
        self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var identity: String { "webdav:" + url.absoluteString + "#" + username }
    var directory: URL { url.appendingPathComponent("NotchTodo-v1", isDirectory: true) }

    private var credentialQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "NotchTodo") + ".webdav",
         kSecAttrAccount as String: identity]
    }

    func password() throws -> String {
        guard !username.isEmpty else { return "" }
        var query = credentialQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else { throw WebDAVFailure.keychain(status) }
        return password
    }

    func storePassword(_ password: String) throws {
        guard !username.isEmpty else { return }
        let query = credentialQuery
        let attributes: [String: Any] = [
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, value in value } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw WebDAVFailure.keychain(status) }
    }

    func deletePassword() throws {
        guard !username.isEmpty else { return }
        let status = SecItemDelete(credentialQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WebDAVFailure.keychain(status)
        }
    }
}

enum WebDAVFailure: Error {
    case address, port, listing, etag, mismatch, conflict, redirect, notDAV, missingFile, tooLarge
    case http(Int), keychain(OSStatus)

    func message(_ language: AppLanguage) -> String {
        switch self {
        case .address: language.text("dav.invalidAddress")
        case .port: language.text("dav.invalidPort")
        case .listing: language.text("dav.invalidListing")
        case .etag: language.text("dav.etag")
        case .mismatch: language.text("dav.mismatch")
        case .conflict: language.text("dav.conflict")
        case .redirect: language.text("dav.redirect")
        case .notDAV: language.text("dav.notDAV")
        case .missingFile: language.text("dav.missingFile")
        case .tooLarge: language.text("dav.tooLarge")
        case .http(401): language.text("dav.auth")
        case .http(403): language.text("dav.denied")
        case .http(404), .http(409): language.text("dav.missing")
        case .http(let code): language.text("dav.http", code)
        case .keychain(let code): language.text("dav.keychain", Int(code))
        }
    }

    static func describe(_ error: Error, in language: AppLanguage) -> String {
        if let error = error as? Self { return error.message(language) }
        if let error = error as? TodoCloudError, case .payloadTooLarge = error {
            return language.text("sync.payloadTooLarge")
        }
        if let error = error as? URLError {
            switch error.code {
            case .userAuthenticationRequired: return language.text("dav.auth")
            case .appTransportSecurityRequiresSecureConnection: return language.text("dav.ats")
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .secureConnectionFailed:
                return language.text("dav.tls")
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .timedOut, .notConnectedToInternet:
                return language.text("dav.unreachable")
            default: break
            }
        }
        return error.localizedDescription
    }
}
