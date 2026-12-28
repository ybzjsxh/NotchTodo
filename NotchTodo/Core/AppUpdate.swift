import Foundation
import SwiftUI

/// Semantic version used to compare the running app with the latest GitHub release.
/// Accepts an optional leading `v`, build metadata after `+`, and a pre-release suffix
/// after `-`; missing numeric components are padded with zero, so `1.2` equals `1.2.0`.
struct AppVersion: Equatable, Comparable, CustomStringConvertible {
    let components: [Int]
    let prerelease: String?

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        if let plus = text.firstIndex(of: "+") {
            text = String(text[..<plus])
        }
        let pieces = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = pieces[0].split(separator: ".", omittingEmptySubsequences: false)
        guard !numbers.isEmpty,
              numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let components = numbers.compactMap { Int($0) }
        guard !components.isEmpty else { return nil }
        self.components = components
        prerelease = pieces.count > 1 && !pieces[1].isEmpty ? String(pieces[1]) : nil
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return false }
        }
        return lhs.prerelease == rhs.prerelease
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, _):
            return false
        case (_, nil):
            return true
        case let (left?, right?):
            let leftParts = left.split(separator: ".").map(String.init)
            let rightParts = right.split(separator: ".").map(String.init)
            for index in 0..<max(leftParts.count, rightParts.count) {
                let l = index < leftParts.count ? leftParts[index] : ""
                let r = index < rightParts.count ? rightParts[index] : ""
                if l == r { continue }
                if l.isEmpty { return true }
                if r.isEmpty { return false }
                if let ln = Int(l), let rn = Int(r) { return ln < rn }
                if Int(l) != nil { return true }
                if Int(r) != nil { return false }
                return l < r
            }
            return false
        }
    }

    var description: String {
        components.map(String.init).joined(separator: ".") + (prerelease.map { "-\($0)" } ?? "")
    }
}

struct AppRelease: Equatable {
    /// Normalized version compared with the running app, for example `0.19.0`.
    let version: String
    let tag: String
    let pageURL: URL
    let downloadURL: URL?
    let notes: String
}

enum UpdateCheckFailure: Error, Equatable {
    case network
    case rateLimited
    case server(Int)
    case invalidResponse
    case noRelease

    func message(in language: AppLanguage) -> String {
        switch self {
        case .network: language.text("update.error.network")
        case .rateLimited: language.text("update.error.rateLimited")
        case .server(let code): language.text("update.error.server", code)
        case .invalidResponse: language.text("update.error.invalidResponse")
        case .noRelease: language.text("update.error.noRelease")
        }
    }
}

/// Checks the public GitHub Releases feed for a newer macOS build.
@MainActor
final class AppUpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate(current: String)
        case available(AppRelease)
        case failed(UpdateCheckFailure)
    }

    nonisolated static let repository = "ybzjsxh/NotchTodo"
    nonisolated static let latestReleaseURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    nonisolated static let automaticCheckInterval: TimeInterval = 24 * 60 * 60

    private enum Keys {
        static let lastCheck = "update.lastCheckDate"
        static let notifiedVersion = "update.notifiedVersion"
    }

    @Published private(set) var state: State = .idle
    let currentVersion: String
    private let defaults: UserDefaults
    private let transport: (URLRequest) async throws -> (Data, URLResponse)
    private let now: () -> Date

    static let shared = AppUpdateChecker(
        currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    )

    init(
        currentVersion: String,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        transport: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.now = now
        self.transport = transport
    }

    var isChecking: Bool { state == .checking }

    /// Fetches the latest release and compares it with the running version.
    @discardableResult
    func checkForUpdates() async -> State {
        guard state != .checking else { return state }
        state = .checking
        let result: State
        do {
            let (data, response) = try await transport(makeRequest())
            guard let http = response as? HTTPURLResponse else {
                throw UpdateCheckFailure.invalidResponse
            }
            if http.statusCode == 429
                || (http.statusCode == 403 && http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0") {
                throw UpdateCheckFailure.rateLimited
            }
            guard http.statusCode == 200 else { throw UpdateCheckFailure.server(http.statusCode) }
            let payload = try JSONDecoder().decode(ReleasePayload.self, from: data)
            result = evaluate(payload)
        } catch let failure as UpdateCheckFailure {
            result = .failed(failure)
        } catch is URLError {
            result = .failed(.network)
        } catch {
            result = .failed(.invalidResponse)
        }
        defaults.set(now(), forKey: Keys.lastCheck)
        state = result
        return result
    }

    /// Runs an automatic check when enabled, at most once per day, and returns a release
    /// that has not prompted the user yet. The caller is responsible for showing the prompt
    /// and then calling `markNotified(_:)`.
    func checkAutomaticallyIfDue(isEnabled: Bool) async -> AppRelease? {
        guard isEnabled else { return nil }
        if let last = defaults.object(forKey: Keys.lastCheck) as? Date,
           now().timeIntervalSince(last) < Self.automaticCheckInterval {
            return nil
        }
        guard case .available(let release) = await checkForUpdates() else { return nil }
        if defaults.string(forKey: Keys.notifiedVersion) == release.version { return nil }
        return release
    }

    /// Remembers the version the user was already prompted about so automatic checks do not
    /// repeat the same alert every day.
    func markNotified(_ release: AppRelease) {
        defaults.set(release.version, forKey: Keys.notifiedVersion)
    }

    private func makeRequest() -> URLRequest {
        var request = URLRequest(url: Self.latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("NotchTodo/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func evaluate(_ payload: ReleasePayload) -> State {
        guard payload.draft != true, payload.prerelease != true else {
            return .failed(.noRelease)
        }
        guard let latest = AppVersion(payload.tagName),
              let current = AppVersion(currentVersion) else {
            return .failed(.invalidResponse)
        }
        let assets = payload.assets ?? []
        let dmg = assets.first { asset in
            let name = asset.name.lowercased()
            return name.hasSuffix(".dmg") && name.contains("macos")
        } ?? assets.first { $0.name.lowercased().hasSuffix(".dmg") }
        let pageURL = payload.htmlURL.flatMap(URL.init(string:))
            ?? URL(string: "https://github.com/\(Self.repository)/releases/tag/\(payload.tagName)")!
        let downloadURL = dmg.flatMap { URL(string: $0.browserDownloadURL) }.flatMap { $0.scheme == "https" ? $0 : nil }
        let release = AppRelease(
            version: latest.description,
            tag: payload.tagName,
            pageURL: pageURL,
            downloadURL: downloadURL,
            notes: payload.body ?? ""
        )
        return latest > current ? .available(release) : .upToDate(current: current.description)
    }
}

private struct ReleasePayload: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let htmlURL: String?
    let body: String?
    let draft: Bool?
    let prerelease: Bool?
    let assets: [Asset]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body, draft, prerelease, assets
    }
}