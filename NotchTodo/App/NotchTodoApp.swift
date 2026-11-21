import SwiftUI

@main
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
