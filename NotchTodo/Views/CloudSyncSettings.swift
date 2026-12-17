import SwiftUI

struct CloudSyncSettings: View {
    @ObservedObject var store: TodoStore
    @ObservedObject var sync: TodoCloudSync
    let language: AppLanguage
    @Environment(\.accentPalette) private var palette

    var body: some View {
        Section {
            Toggle(language.text("sync.enable"), isOn: Binding(
                get: { store.archive.cloudEnabled == true },
                set: { store.setCloudEnabled($0) }
            ))
            if store.archive.cloudEnabled == true {
                Text(sync.status.message(language)).font(.caption).foregroundStyle(.secondary)
                Button(language.text("sync.now")) { sync.schedule() }
                    .disabled(sync.status == .syncing || sync.status == .editing)
                Picker(language.text("sync.provider"), selection: Binding(
                    get: { store.archive.provider },
                    set: { _ = store.configureSync(provider: $0, endpoint: store.archive.webDAV) }
                )) {
                    Text(verbatim: "iCloud").tag(TodoSyncProvider.iCloud)
                    Text(verbatim: "WebDAV").tag(TodoSyncProvider.webDAV)
                }
                .refreshPickerTint(palette.inkHex)
                if store.archive.provider == .webDAV {
                    WebDAVForm(store: store, language: language)
                }
            } else {
                Text(language.text("sync.offHint")).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text(language.text("sync.section"))
        } footer: {
            Text(language.text("sync.help")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct WebDAVForm: View {
    private struct Draft: Equatable {
        var address: String
        var port = ""
        var username: String
        var password = ""
        init(_ endpoint: WebDAVEndpoint?) {
            var parts = endpoint.flatMap { URLComponents(url: $0.url, resolvingAgainstBaseURL: false) }
            port = parts?.port.map(String.init) ?? ""
            parts?.port = nil
            address = parts?.url?.absoluteString ?? ""
            username = endpoint?.username ?? ""
        }
        func endpoint() throws -> WebDAVEndpoint { try WebDAVEndpoint(address: address, port: port, username: username) }
        func secret(for endpoint: WebDAVEndpoint) throws -> String {
            if !password.isEmpty { return password }
            return try endpoint.password()
        }
        func warnings(_ language: AppLanguage) -> [String] {
            guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
            var result: [String] = []
            if URLComponents(string: address)?.scheme?.lowercased() == "http" {
                result.append(language.text("dav.insecure"))
            }
            if username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(language.text("dav.anonymous"))
            }
            return result
        }
    }

    @ObservedObject var store: TodoStore
    let language: AppLanguage
    @State private var draft: Draft
    @State private var tested: Draft?
    @State private var failedTest: Draft?
    @State private var testing = false
    @State private var saved = false
    @State private var hasStoredPassword = false
    @State private var failure: String?

    init(store: TodoStore, language: AppLanguage) {
        self.store = store
        self.language = language
        _draft = State(initialValue: Draft(store.archive.webDAV))
    }

    var body: some View {
        Group {
            TextField(language.text("dav.address"), text: $draft.address,
                      prompt: Text(verbatim: "https://nas.example.com/dav/"))
                #if os(iOS)
                .keyboardType(.URL).textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            TextField(language.text("dav.port"), text: $draft.port)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            TextField(language.text("dav.username"), text: $draft.username)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            SecureField(language.text("dav.password"), text: $draft.password)
            if hasStoredPassword {
                Button(language.text("dav.forgetPassword")) { forgetPassword() }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
        }.disabled(testing)
            .onAppear { refreshStoredPassword() }
        ForEach(draft.warnings(language), id: \.self) { warning in
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
        HStack {
            Button(language.text("dav.test")) { test() }
                .disabled(testing || draft.address.isEmpty)
            if testing {
                ProgressView().controlSize(.small)
            } else if tested == draft {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            } else if failedTest == draft {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityHidden(true)
            }
            Spacer()
            Button(language.text("dav.save")) { save() }
                .disabled(testing || tested != draft || saved)
        }.buttonStyle(.borderless)
        if let failure {
            Text(failure).font(.caption).foregroundStyle(.red)
        } else if saved || tested == draft {
            Text(language.text(saved ? "dav.saved" : "dav.passed")).font(.caption).foregroundStyle(.secondary)
        }
        Text(language.text("dav.help")).font(.caption).foregroundStyle(.secondary)
            .onChange(of: draft) { _, newValue in
                if newValue != tested { saved = false; tested = nil; failedTest = nil; failure = nil }
            }
    }

    private func test() {
        let candidate = draft
        failedTest = nil
        testing = true
        failure = nil
        saved = false
        tested = nil
        Task {
            defer { testing = false }
            do {
                let endpoint = try candidate.endpoint()
                let service = try WebDAVTodos(endpoint: endpoint, password: candidate.secret(for: endpoint))
                try await service.testConnection()
                if draft == candidate { tested = candidate }
            } catch {
                guard draft == candidate else { return }
                failedTest = candidate
                failure = WebDAVFailure.describe(error, in: language)
            }
        }
    }

    private func save() {
        do {
            let endpoint = try draft.endpoint()
            if !draft.password.isEmpty { try endpoint.storePassword(draft.password) }
            guard store.configureSync(provider: .webDAV, endpoint: endpoint) else {
                failure = store.error?.message(in: language)
                return
            }
            draft = Draft(endpoint)
            tested = draft
            saved = true
            failure = nil
            refreshStoredPassword()
        } catch { failure = WebDAVFailure.describe(error, in: language) }
    }

    private func refreshStoredPassword() {
        guard let endpoint = store.archive.webDAV,
              let password = try? endpoint.password() else {
            hasStoredPassword = false
            return
        }
        hasStoredPassword = !password.isEmpty
    }

    private func forgetPassword() {
        do {
            if let endpoint = store.archive.webDAV { try endpoint.deletePassword() }
            if let endpoint = try? draft.endpoint() { try endpoint.deletePassword() }
            draft.password = ""
            hasStoredPassword = false
            tested = nil
            saved = false
            failure = nil
        } catch { failure = WebDAVFailure.describe(error, in: language) }
    }
}
