import SwiftUI

@main
struct NotchTodoApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #else
    @StateObject private var store = TodoStore()
    #endif
    var body: some Scene {
        #if os(macOS)
        Settings { Text("通过菜单栏打开 NotchTodo").padding() }
        #else
        WindowGroup {
            TodoListView().environmentObject(store).preferredColorScheme(.dark).tint(Theme.accent)
        }
        #endif
    }
}
