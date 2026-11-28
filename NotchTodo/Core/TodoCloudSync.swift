import CloudKit
import Combine
import Foundation

@MainActor
final class TodoCloudSync: ObservableObject {
    enum Status: Equatable {
        case waiting, editing, syncing, current, signature, signedOut, differentAccount, failed(String)

        func message(_ language: AppLanguage) -> String {
            switch self {
            case .waiting: language.text("sync.waiting")
            case .editing: language.text("sync.editing")
            case .syncing: language.text("sync.syncing")
            case .current: language.text("sync.current")
            case .signature: language.text("sync.signature")
            case .signedOut: language.text("sync.signedOut")
            case .differentAccount: language.text("sync.differentAccount")
            case .failed(let detail): language.text("sync.failed", detail)
            }
        }
    }

    @Published private(set) var status = Status.waiting
    private weak var store: TodoStore?
    private let service: TodoCloudService
    private var timer: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var accountObserver: AnyCancellable?
    private var openEditors = 0
    private var again = false
    private var retryAfter = Date.distantPast

    init(store: TodoStore, service: TodoCloudService = CloudKitTodos()) {
        self.store = store
        self.service = service
        accountObserver = NotificationCenter.default.publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                Task { @MainActor in
                    self?.stop()
                    self?.schedule()
                }
            }
    }

    func stop() {
        timer?.cancel()
        worker?.cancel()
        timer = nil
        worker = nil
        again = false
        retryAfter = .distantPast
        status = .waiting
    }

    // Editors hold an unsaved draft and image references. Pull after dismissal so that
    // remote edits use the same three-way merge as edits made while offline.
    func editorOpened() {
        openEditors += 1
        if store?.archive.cloudEnabled == true {
            stop()
            status = .editing
        }
    }

    func editorClosed() {
        openEditors = max(0, openEditors - 1)
        if openEditors == 0 { schedule() }
    }

    func schedule(after seconds: TimeInterval = 0) {
        guard store?.archive.cloudEnabled == true else { return }
        guard openEditors == 0 else { status = .editing; return }
        if worker != nil { again = true; return }
        timer?.cancel()
        let delay = max(seconds, retryAfter.timeIntervalSinceNow)
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.start()
        }
    }

    private func start() {
        guard let store, store.archive.cloudEnabled == true else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            status = .syncing
            var delay: TimeInterval = 60
            do {
                try await synchronize(store)
                try Task.checkCancellation()
                status = .current
            } catch {
                guard !Task.isCancelled else { return }
                switch error {
                case TodoCloudError.signature: status = .signature
                case TodoCloudError.signedOut: status = .signedOut
                case TodoCloudError.differentAccount: status = .differentAccount
                default:
                    status = .failed(error.localizedDescription)
                    if let ck = error as? CKError {
                        if ck.code == .serverRecordChanged { delay = 1 }
                        if let seconds = ck.retryAfterSeconds { retryAfter = Date().addingTimeInterval(seconds) }
                    }
                }
            }
            worker = nil
            if again { delay = 1; again = false }
            schedule(after: delay)
        }
    }

    func synchronize(_ store: TodoStore) async throws {
        let account = try await service.account()
        try Task.checkCancellation()
        if let state = store.archive.cloud {
            guard state.account == account else { throw TodoCloudError.differentAccount }
        } else {
            var next = store.archive
            next.cloud = TodoCloudState(account: account)
            next.prepareCloudOrder()
            try store.persistCloud(next)
        }

        try await service.openZone(for: account, createIfMissing: store.archive.cloud?.changeToken == nil)
        var more = true
        var token = store.archive.cloud?.changeToken
        while more {
            try Task.checkCancellation()
            let page: TodoCloudPage
            do {
                page = try await service.changes(for: account, after: token)
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                token = nil
                continue
            }
            try Task.checkCancellation()
            if page.records.isEmpty && page.deletions.isEmpty && token == page.token && !page.more { break }
            var next = store.archive
            let priorImages = next.items.flatMap(\.images)
            let conflictTitle = { (title: String) in AppSettings.shared.language.text("sync.conflictTitle", title) }
            for record in page.records {
                next.mergeCloudRecord(record, conflictTitle: conflictTitle)
            }
            for id in page.deletions {
                if var deleted = next.cloud?.records[id.uuidString]?.item {
                    deleted.deletedAt = deleted.deletedAt ?? Date()
                    deleted.images = []
                    next.mergeCloudRecord(.init(item: deleted, systemFields: Data()), conflictTitle: conflictTitle)
                    next.cloud?.records.removeValue(forKey: id.uuidString)
                }
            }
            next.sortByCloudOrder()
            next.cloud?.changeToken = page.token
            if !page.records.isEmpty || !page.deletions.isEmpty || store.archive.cloud?.changeToken != page.token {
                let retained = Set(next.items.flatMap { $0.images.map(\.id) })
                try store.persistCloud(next, downloaded: page.images.filter { retained.contains($0.key) },
                                       removing: priorImages.filter { !retained.contains($0.id) })
            }
            more = page.more
            token = page.token
        }

        // Read the live item before each upload. Acknowledge exactly the snapshot sent,
        // even when a user changes it while CloudKit is saving.
        let pending = store.items.filter { store.archive.cloud?.records[$0.id.uuidString]?.item != $0 }
        var firstRecordError: Error?
        for candidate in pending {
            try Task.checkCancellation()
            let key = candidate.id.uuidString
            guard let item = store.items.first(where: { $0.id == candidate.id }) else { continue }
            let fields: Data
            do {
                fields = try await service.save(item, fields: store.archive.cloud?.records[key]?.systemFields,
                                                for: account, from: store.repository)
            } catch let error as CKError where [.limitExceeded, .assetFileNotFound, .serverRecordChanged].contains(error.code) {
                // One oversized or contested record should not block other pending tasks.
                firstRecordError = firstRecordError ?? error
                continue
            }
            try Task.checkCancellation()
            var next = store.archive
            next.cloud?.records[key] = .init(item: item, systemFields: fields)
            try store.persistCloud(next)
        }
        if let firstRecordError { throw firstRecordError }
    }
}
