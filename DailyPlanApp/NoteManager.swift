import SwiftUI
import AppKit

struct RegularNoteWindowView: View {
    let id: String
    @ObservedObject private var store = RegularNoteStore.shared
    @StateObject private var editor = NoteEditorController()

    var body: some View {
        if let note = store.find(id) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Button { AppDelegate.shared.editNote(note) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(note.color.tint).frame(width: 9, height: 9)
                            Text(note.title).font(.headline).lineLimit(1)
                        }
                    }
                    .help("修改标题和颜色")
                    Spacer(minLength: 0)
                    Menu {
                        Button("新建普通便签") { AppDelegate.shared.newRegularNote() }
                        Button("标题与颜色…") { AppDelegate.shared.editNote(note) }
                        Button("便签管理…") { AppDelegate.shared.showNoteManager() }
                    } label: { Image(systemName: "ellipsis") }
                    .menuIndicator(.hidden).fixedSize()
                    CollapseButton()
                    NoteModeMenu()
                    Button { AppDelegate.shared.closeRegularNoteWindow(id) } label: { Image(systemName: "xmark") }
                        .help("关闭窗口，内容保留在便签管理里")
                }
                .buttonStyle(.borderless)
                if let error = store.errorMessage { Text(error).foregroundStyle(.red).font(.caption) }
                FormatBar(editor: editor)
                NoteEditor(controller: editor, date: id, backing: store)
                    .frame(maxHeight: .infinity)
                    .padding(6)
                    .widgetCard(note.color.tint.opacity(0.09))
            }
            .padding(16)
            .padding(.top, 12)
            .frame(minWidth: WidgetSize.small.width, maxWidth: .infinity,
                   minHeight: WidgetSize.small.height, maxHeight: .infinity, alignment: .top)
            .background(WindowBackground())
        }
    }
}

struct NoteProperties: View {
    let note: RegularNote
    let close: () -> Void
    @ObservedObject private var store = RegularNoteStore.shared
    @State private var title: String
    @State private var color: NoteColor
    @FocusState private var editing: Bool

    init(note: RegularNote, close: @escaping () -> Void) {
        self.note = note
        self.close = close
        _title = State(initialValue: note.title)
        _color = State(initialValue: note.color)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("便签标题", text: $title).focused($editing)
            HStack(spacing: 12) {
                ForEach(NoteColor.allCases, id: \.self) { c in
                    Button { color = c } label: {
                        Circle().fill(c.tint).frame(width: 24, height: 24)
                            .overlay { if c == color { Image(systemName: "checkmark").bold().foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain).help(c.name).accessibilityLabel(c.name)
                }
            }
            if let error = store.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消", action: close).keyboardShortcut(.cancelAction)
                Button("完成") {
                    if store.rename(note.id, title: title, color: color), let updated = store.find(note.id) {
                        AppDelegate.shared.updateNoteTitle(updated)
                        close()
                    }
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.find(note.id) == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .onAppear { editing = true }
        .onChange(of: store.notes.map(\.id)) { _, ids in if !ids.contains(note.id) { close() } }
    }
}

struct NoteManager: View {
    @ObservedObject private var store = RegularNoteStore.shared
    @State private var query = ""
    @State private var deleting: RegularNote?
    @State private var openIDs = Set<String>()
    @State private var todayOpen = false
    private var app: AppDelegate { AppDelegate.shared }

    private func refresh() {
        openIDs = Set(app.regularPanels.keys)
        todayOpen = app.notePanel != nil
    }

    private func section(_ title: String, opened: Bool) -> some View {
        let matches = store.notes.filter {
            openIDs.contains($0.id) == opened &&
            (query.isEmpty || $0.title.localizedStandardContains(query) || $0.text.localizedStandardContains(query))
        }
        return Section(title) {
            if opened == todayOpen && (query.isEmpty || "今日便签 Today".localizedStandardContains(query)
                || DailyNoteStore.shared.note(PlanStore.shared.today).localizedStandardContains(query)) {
                HStack {
                    Image(systemName: "sun.max").foregroundStyle(.blue)
                    Button("今日便签 · Today") { app.openNoteWindow() }
                    Spacer()
                    if todayOpen { Button("关闭") { app.closeNoteWindow() } }
                    else { Button("打开") { app.openNoteWindow() } }
                }
            }
            ForEach(matches) { note in
                HStack {
                    Circle().fill(note.color.tint).frame(width: 10, height: 10)
                    Button { app.openRegularNoteWindow(note.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title).lineLimit(1)
                            if !note.text.isEmpty {
                                Text(note.text.prefix(64)).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    if opened {
                        Button("关闭") { app.closeRegularNoteWindow(note.id) }
                    } else {
                        Button("打开") { app.openRegularNoteWindow(note.id) }
                    }
                    Menu {
                        Button("标题与颜色…") { app.editNote(note) }
                        Divider()
                        Button("删除…", role: .destructive) { deleting = note }
                    } label: { Image(systemName: "ellipsis") }
                    .menuIndicator(.hidden).fixedSize().help("管理这张便签")
                }
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("搜索标题或正文", text: $query)
                Button { app.newRegularNote() } label: { Label("新建普通便签", systemImage: "plus") }
                    .disabled(store.unreadable)
            }
            if let message = store.errorMessage {
                HStack {
                    Text(message).foregroundStyle(.red)
                    if !store.unreadable { Button("重试") { store.retrySave() } }
                }
            }
            List {
                section("桌面上", opened: true)
                section("已关闭", opened: false)
            }
            .buttonStyle(.borderless)
            if let removed = store.removed {
                HStack {
                    Text("已删除「\(removed.note.title)」").lineLimit(1)
                    Spacer()
                    Button("撤销删除") {
                        if let note = store.undoDelete() { app.openRegularNoteWindow(note.id) }
                    }
                }
            }
            HStack {
                Button("全部打开") {
                    app.openNoteWindow()
                    for note in store.notes { app.openRegularNoteWindow(note.id) }
                }
                Button("全部收起") {
                    for p in Array(app.regularPanels.values) + [app.notePanel].compactMap({ $0 }) {
                        if let state = p.collapseState, !state.collapsed { state.collapse() }
                    }
                }
                Spacer()
                Button("关闭普通便签") { app.closeRegularNotes() }
            }
        }
        .padding()
        .onAppear { refresh() }
        .onReceive(app.noteWindowsChanged) { refresh() }
        .alert("删除「\(deleting?.title ?? "")」？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { note in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                NoteTextView.flushAll()
                if store.delete(note.id) { app.closeRegularNoteWindow(note.id) }
            }
        } message: { _ in Text("将删除这张便签及其内容。只想移出桌面，请用「关闭」。") }
    }
}
