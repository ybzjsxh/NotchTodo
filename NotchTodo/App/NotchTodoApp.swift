import SwiftUI

/// Checks for the MCP helper flag before SwiftUI starts, so `NotchTodo --mcp` can serve
/// stdio JSON-RPC without spinning up an app instance.
@main
enum NotchTodoEntry {
    static func main() {
        #if os(macOS)
        if CommandLine.arguments.contains("--mcp") {
            TodoMCPHost.run()
            return
        }
        #endif
        NotchTodoApp.main()
    }
}

struct NotchTodoApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #else
    @StateObject private var store = TodoLiveActivityController.shared.store
    #endif
    var body: some Scene {
        #if os(macOS)
        Settings { SettingsView(store: delegate.store) }
        #else
        WindowGroup {
            TodoListView()
                .environmentObject(store)
                .modifier(AppStyle())
                .modifier(TodoLiveActivityLifecycle(store: store))
        }
        #endif
    }
}
