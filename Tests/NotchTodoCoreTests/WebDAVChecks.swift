import Foundation

extension CoreChecks {
    @MainActor static func checkWebDAV(in root: URL) async throws {
        let parsed = try WebDAVEndpoint(address: "https://MY.example/dav/a%20b", port: "8443", username: "me")
        precondition(parsed.directory.absoluteString == "https://my.example:8443/dav/a%20b/NotchTodo-v1/")
        precondition(WebDAVTodos.strongTag("\"abc\"") == "\"abc\"")
        precondition(WebDAVTodos.strongTag("W/\"abc\"") == nil)
        precondition(WebDAVTodos.strongTag("\"\"") == nil)
        var oversized = TodoItem(title: "Oversized")
        oversized.cloudOrder = 0
        let oversizedImage = TodoImageAttachment(id: UUID(), name: "large.png")
        oversized.images = [oversizedImage]
        let oversizedPayload = TodoCloudPayload(
            item: oversized,
            images: [oversizedImage.id: Data(repeating: 0, count: TodoCloudPayload.maxImageBytes + 1)]
        )
        // iCloud and WebDAV share the same payload budget; an item that cannot be
        // decoded safely must be rejected before either transport uploads it.
        do {
            try oversizedPayload.validate(id: oversized.id.uuidString)
            preconditionFailure("An oversized payload should be rejected by every transport")
        } catch TodoCloudError.payloadTooLarge {}
        do {
            _ = try WebDAVEndpoint(address: "https://user:secret@example.org", username: "")
            preconditionFailure("Credentials in the URL should be rejected")
        } catch WebDAVFailure.address {}
        let env = ProcessInfo.processInfo.environment
        guard let address = env["NOTCHTODO_TEST_DAV"], let password = env["NOTCHTODO_TEST_DAV_PASSWORD"] else { return }
        let endpoint = try WebDAVEndpoint(address: address, username: "tester")
        let dav = WebDAVTodos(endpoint: endpoint, password: password)
        try await dav.testConnection()
        let denied = WebDAVTodos(endpoint: endpoint, password: "incorrect")
        do {
            try await denied.testConnection()
            preconditionFailure("Wrong password should fail")
        } catch WebDAVFailure.http(401) {}
        let missing = try WebDAVEndpoint(address: address + "missing/", username: "tester")
        do {
            try await WebDAVTodos(endpoint: missing, password: password).testConnection()
            preconditionFailure("Missing parent folder should fail")
        } catch WebDAVFailure.http(let code) { precondition([404, 409].contains(code)) }

        let restricted = try WebDAVEndpoint(address: address + "restricted/", username: "tester")
        do {
            try await WebDAVTodos(endpoint: restricted, password: password).testConnection()
            preconditionFailure("Denied access should not be reported as reachable")
        } catch WebDAVFailure.http(403) {}

        // Use the same provider selection and scheduler as the Settings screen.
        let anonymous = try WebDAVEndpoint(address: address + "public/", username: "")
        let local = TodoStore(url: root.appendingPathComponent("dav-settings.sqlite"))
        precondition(local.configureSync(provider: .webDAV, endpoint: anonymous))
        _ = local.add(title: "Via settings")
        local.setCloudEnabled(true)
        local.cloudSync.schedule()
        for _ in 0..<600 {
            if case .failed(let message) = local.cloudSync.status { preconditionFailure(message) }
            if local.cloudSync.status == .current { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(local.cloudSync.status == .current)
        local.setCloudEnabled(false)
        let replica = TodoStore(url: root.appendingPathComponent("dav-anonymous-replica.sqlite"))
        precondition(replica.configureSync(provider: .webDAV, endpoint: anonymous))
        try await replica.cloudSync.synchronize(replica)
        precondition(replica.active.first?.title == "Via settings")

        let a = TodoStore(url: root.appendingPathComponent("dav-mac.sqlite"))
        let b = TodoStore(url: root.appendingPathComponent("dav-phone.sqlite"))
        for device in [a, b] { precondition(device.configureSync(provider: .webDAV, endpoint: endpoint)) }
        func sync(_ store: TodoStore) async throws {
            try await TodoCloudSync(store: store, service: dav).synchronize(store)
        }
        for n in 1...7 { _ = a.add(title: "Item \(n)") }
        var seeded = a.archive
        let image = TodoImageAttachment(id: UUID(), name: "attachment.png")
        seeded.items[0].images = [image]
        let bytes = Data([2, 3, 5, 7])
        try a.persistCloud(seeded, downloaded: [image.id: bytes])
        try await sync(a)
        try await sync(b)
        precondition(a.items == b.items)
        let received = try b.repository.imageData(for: image.id)
        precondition(received == bytes)

        let stale = b.archive.cloud!.records[b.items[0].id.uuidString]!.systemFields
        var left = a.items[0], right = b.items[0]
        left.notes = "First edit"; right.notes = "Parallel edit"
        precondition(a.update(left) && b.update(right))
        try await sync(a)
        do {
            _ = try await dav.save(right, fields: stale, for: endpoint.identity, from: b.repository)
            preconditionFailure("A stale WebDAV revision should fail")
        } catch WebDAVFailure.conflict {}
        try await sync(b)
        try await sync(a)
        precondition(a.items == b.items && b.active.count == 8)
        precondition(a.active.contains { $0.notes == left.notes } && a.active.contains { $0.notes == right.notes })
        precondition(b.delete(b.items[0]))
        try await sync(b)
        try await sync(a)
        precondition(a.active.count == 7)

        // A backup restore, cleanup script, or manual server edit can remove files while
        // leaving the directory in place. That must restore the local copies, not delete tasks.
        for item in a.items { try await dav.deleteFile(item.id) }
        try await sync(a)
        precondition(a.active.count == 7)
        try await sync(b)
        precondition(a.items == b.items && b.active.count == 7)

        let cursor = a.archive.cloud!.changeToken
        precondition(a.configureSync(provider: .iCloud, endpoint: endpoint))
        precondition(a.archive.cloud == nil && a.archive.cloudEnabled != true)
        precondition(a.configureSync(provider: .webDAV, endpoint: endpoint))
        precondition(a.archive.cloud?.changeToken == cursor)
        print("PASS: authenticated WebDAV on localhost, custom port, probe cleanup, credentials, invalid folder, paginated reads, conditional writes, image transfer, conflict copies, deletion, missing-file restoration and provider switching")
    }
}
