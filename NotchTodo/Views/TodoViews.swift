import SwiftUI

private struct TodoRowDrag {
    let id: UUID
    let translation: CGSize
}

private struct TodoRowFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct TodoListView: View {
    @EnvironmentObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme
    var compact = false
    var onOpenSettings: (() -> Void)?
    @State private var showingSettings = false
    @State private var query = ""
    @State private var newTitle = ""
    @State private var showCompleted = false
    @State private var selected: TodoItem?
    @State private var rowFrames: [UUID: CGRect] = [:]
    @GestureState private var drag: TodoRowDrag?
    @FocusState private var adding: Bool

    private var visible: [TodoItem] {
        store.active.filter { $0.isCompleted == showCompleted &&
            (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.notes.localizedCaseInsensitiveContains(query)) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 24) {
            if !compact {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("留一点空间，给重要的事。").font(.caption).foregroundStyle(.secondary)
                        Text("今天，专注当下").font(.system(size: 30, weight: .semibold, design: .rounded))
                    }
                    Spacer()
                    Button(action: openSettings) { Image(systemName: "gearshape").font(.title2) }.buttonStyle(.plain).accessibilityLabel("设置")
                }
            }
            HStack(spacing: 6) {
                filterButton("待办", count: store.remaining, completed: false)
                filterButton("已完成", count: store.active.filter(\.isCompleted).count, completed: true)
                Spacer()
                if compact { Text("TODAY").font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(2).foregroundStyle(.secondary) }
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").foregroundStyle(Theme.accent)
                TextField("添加待办，回车保存…", text: $newTitle)
                    .textFieldStyle(.plain).focused($adding).onSubmit(add)
                Button(action: add) { Image(systemName: "arrow.up.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("添加待办")
            }.padding(14).background(Theme.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
            if !compact {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索标题与笔记", text: $query).textFieldStyle(.plain)
                }.font(.callout).padding(.horizontal, 4)
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    if visible.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: showCompleted ? "checkmark.seal" : "leaf").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.accent)
                            Text(query.isEmpty ? (showCompleted ? "完成的事，会留在这里" : "给今天一个小目标") : "没有找到匹配的待办").font(.headline)
                            Text("写下一件事，然后慢慢完成它。").font(.caption).foregroundStyle(.secondary)
                            if store.active.isEmpty {
                                Button("载入示例 · Markdown / LaTeX") { store.addExamples() }.font(.caption).tint(Theme.accent)
                            }
                        }.frame(maxWidth: .infinity).padding(.vertical, compact ? 22 : 65)
                    }
                    ForEach(visible) { item in
                        let isDragging = drag?.id == item.id
                        HStack(alignment: .top, spacing: 12) {
                            Button { store.toggle(item) } label: {
                                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20, weight: .light)).foregroundStyle(item.isCompleted ? Theme.accent : Color.gray)
                            }.buttonStyle(.plain).accessibilityLabel(item.isCompleted ? "标记未完成" : "完成待办")
                            Button { selected = item } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(item.title).font(.system(size: compact ? 13 : 15, weight: .medium)).strikethrough(item.isCompleted).foregroundStyle(item.isCompleted ? .secondary : .primary).lineLimit(2)
                                    if !item.notes.isEmpty {
                                        Label("笔记 · Markdown", systemImage: "text.alignleft").font(.system(size: 10)).foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if item.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Theme.accent) }
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                                .highPriorityGesture(reorderGesture(for: item))
                                .accessibilityLabel("拖动排序")
                                .help("拖到同组待办上调整顺序")
                            Menu {
                                Button("编辑", systemImage: "pencil") { selected = item }
                                Button(item.isPinned ? "取消置顶" : "置顶", systemImage: "pin") { store.pin(item) }
                                Button("删除", systemImage: "trash", role: .destructive) { store.delete(item) }
                            } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 20, height: 20) }
                            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("待办操作")
                        }.padding(compact ? 12 : 16).background(Theme.surface(for: colorScheme), in: RoundedRectangle(cornerRadius: 14))
                        .background {
                            if isDragging {
                                RoundedRectangle(cornerRadius: 14).fill(Theme.background(for: colorScheme))
                            }
                        }
                        .compositingGroup()
                        .shadow(color: .black.opacity(isDragging ? 0.18 : 0), radius: 6, y: 3)
                        .opacity(isDragging ? 0.72 : 1)
                        .offset(isDragging ? drag?.translation ?? .zero : .zero)
                        .zIndex(isDragging ? 1 : 0)
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: TodoRowFrames.self, value: [item.id: geometry.frame(in: .global)])
                            }
                        }
                    }
                }
            }
            .onPreferenceChange(TodoRowFrames.self) { rowFrames = $0 }
            HStack {
                Circle().fill(Theme.accent).frame(width: 5, height: 5)
                Text("本地保存").font(.system(size: 10))
                Spacer()
                Text(compact ? "留在此刻。" : "Markdown + LaTeX · 离线可用").font(.system(size: 10))
            }.foregroundStyle(.secondary)
        }
        .padding(compact ? 18 : 28)
        .background(Theme.background(for: colorScheme))
        .sheet(item: $selected) { item in TodoEditor(item: item).environmentObject(store).modifier(AppStyle()) }
        .sheet(isPresented: $showingSettings) { SettingsView(showsDone: true) }
        .alert("数据保存", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("知道了") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
    private func reorderGesture(for source: TodoItem) -> some Gesture {
        func target(at point: CGPoint) -> UUID? {
            visible.first {
                $0.isPinned == source.isPinned && $0.id != source.id &&
                    rowFrames[$0.id]?.insetBy(dx: 0, dy: -4).contains(point) == true
            }?.id
        }
        return DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in
                drag = TodoRowDrag(id: source.id, translation: value.translation)
            }
            .onEnded { value in
                if let destination = target(at: value.location) {
                    _ = store.move(source.id, to: destination, visibleIDs: Set(visible.map(\.id)))
                }
            }
    }

    private func filterButton(_ title: String, count: Int, completed: Bool) -> some View {
        Button { showCompleted = completed } label: {
            HStack(spacing: 8) {
                Text(title)
                Text("\(count)").font(.system(size: 10, weight: .semibold, design: .monospaced)).padding(.horizontal, 6).padding(.vertical, 3).background(Color.white.opacity(0.08), in: Capsule())
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(showCompleted == completed ? (colorScheme == .dark ? Theme.accent : Color.primary) : Color.gray)
                .background(showCompleted == completed ? Theme.accent.opacity(0.09) : .clear, in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private func openSettings() {
        if let onOpenSettings {
            onOpenSettings()
        } else {
            showingSettings = true
        }
    }
    private func add() {
        if store.add(title: newTitle) != nil { newTitle = ""; showCompleted = false; adding = true }
    }
}

struct TodoEditor: View {
    @EnvironmentObject var store: TodoStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State var item: TodoItem
    @State private var preview = true
    @State private var confirmDelete = false
    @State private var compatibilityPreview = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(preview ? "待办详情" : "编辑待办").font(.headline)
                Spacer()
                Button { preview.toggle() } label: { Label(preview ? "编辑" : "预览", systemImage: preview ? "square.and.pencil" : "eye") }
                Menu {
                    Toggle("兼容预览（复杂公式）", isOn: $compatibilityPreview)
                } label: { Image(systemName: "ellipsis.circle") }
                .fixedSize()
                .accessibilityLabel("预览选项")
                Button("完成") { saveAndDismiss() }.buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(.black)
                    .disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TextField("待办标题", text: $item.title).font(.title2.weight(.semibold)).textFieldStyle(.plain)
            Divider()
            ZStack(alignment: .topLeading) {
                Group {
                    if compatibilityPreview {
                        WebMarkdownPreview(source: previewSource, isActive: preview)
                    } else {
                        MarkdownPreview(source: previewSource, isActive: preview)
                    }
                }
                    .opacity(preview ? 1 : 0)
                    .allowsHitTesting(preview)
                    .accessibilityHidden(!preview)
                if !preview {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("使用 Markdown；$…$ 行内公式，$$…$$ 块级公式").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $item.notes).font(.system(size: 14, design: .monospaced)).scrollContentBackground(.hidden)
                    }
                }
            }
            HStack {
                Toggle("已完成", isOn: $item.isCompleted).toggleStyle(.checkboxCompat)
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.accessibilityLabel("删除待办")
            }.font(.caption)
        }
        .padding(24).background(Theme.background(for: colorScheme))
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 600, minHeight: 420, idealHeight: 560)
        #endif
        .interactiveDismissDisabled()
        .confirmationDialog("删除这条待办？", isPresented: $confirmDelete) {
            Button("删除待办", role: .destructive) { store.delete(item); if store.error == nil { dismiss() } }
        }
        .alert("保存失败", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("保留编辑") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
    private var previewSource: String { item.notes.isEmpty ? "*还没有笔记，点击「编辑」写下想法。*" : item.notes }
    private func saveAndDismiss() { store.update(item); if store.error == nil { dismiss() } }
}

extension ToggleStyle where Self == SwitchToggleStyle {
    static var checkboxCompat: SwitchToggleStyle { SwitchToggleStyle() }
}
