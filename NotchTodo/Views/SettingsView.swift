import SwiftUI

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false
    var showsDone = false
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("设置", systemImage: "slider.horizontal.3").font(.title2.weight(.semibold))
                Spacer()
                if showsDone { Button("完成") { dismiss() }.keyboardShortcut(.defaultAction) }
            }.padding(24)
            Form {
                Section("外观") {
                    Picker("显示模式", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("主题色", selection: $settings.accent) {
                        ForEach(AccentTheme.allCases) { Text($0.title).tag($0) }
                    }
                    HStack(spacing: 14) {
                        ForEach(AccentTheme.allCases) { theme in
                            Button { settings.accent = theme } label: {
                                Circle().fill(theme.color).frame(width: 30, height: 30)
                                    .overlay { if settings.accent == theme { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                            }.buttonStyle(.plain).accessibilityLabel(theme.title)
                                .accessibilityAddTraits(settings.accent == theme ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                    Label("把重要的事，留在眼前", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.primary).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(settings.accent.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
                #if os(macOS)
                Section("刘海交互") {
                    Toggle("鼠标悬停时展开", isOn: $settings.hoverEnabled)
                    Picker("移出后的收起延迟", selection: $settings.collapseDelay) {
                        Text("灵敏 · 260 毫秒").tag(260)
                        Text("适中 · 500 毫秒").tag(500)
                        Text("从容 · 800 毫秒").tag(800)
                    }
                    Toggle("平滑展开与收起动画", isOn: $settings.animationsEnabled)
                    Text("关闭悬停后，仍可点击刘海或使用 ⌘⇧Space 展开。系统「减少动态效果」优先于动画设置。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                #endif
                Section("关于") {
                    LabeledContent("NotchTodo", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"))")
                    Text("设置自动保存在当前设备。待办保存在本地，iCloud 同步尚未接入。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("恢复默认设置", role: .destructive) { confirmReset = true }
                }
            }.formStyle(.grouped)
        }
        #if os(macOS)
        .frame(minWidth: 450, idealWidth: 480, minHeight: 570)
        #endif
        .modifier(AppStyle())
        .confirmationDialog("恢复默认外观和交互设置？待办内容不会改变。", isPresented: $confirmReset) {
            Button("恢复默认设置", role: .destructive) { settings.reset() }
        }
    }
}
