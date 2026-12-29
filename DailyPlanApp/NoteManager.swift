import SwiftUI
import AppKit

struct RegularNoteWindowView: View {
    let id: String
    @EnvironmentObject private var settings: WindowSettings
    @ObservedObject private var store = RegularNoteStore.shared
    @StateObject private var editor = NoteEditorController()
    @State private var hovering = false

    private var style: NoteStyle { settings.noteStyle }

    var body: some View {
        if let note = store.find(id) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Button { AppDelegate.shared.editNote(note) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(note.color.tint).frame(width: 7, height: 7)
                            Text(note.title).font(.system(size: 12.5, weight: .bold)).lineLimit(1)
                        }
                    }
                    .help("修改标题和颜色")
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: 24)
                        .contentShape(Rectangle())
                        .background(PanelDragHandle())
                    Menu {
                        Button("新建普通便签") { AppDelegate.shared.newRegularNote() }
                        Button("标题与颜色…") { AppDelegate.shared.editNote(note) }
                        Button("便签管理…") { AppDelegate.shared.showNoteManager() }
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(style == .darkTop ? Color.white : Color.primary)
                    }
                    .menuIndicator(.hidden).fixedSize()
                    CollapseButton()
                    NoteModeMenu(tint: style == .darkTop ? .white : .primary)
                    Button { AppDelegate.shared.closeRegularNoteWindow(id) } label: { Image(systemName: "xmark") }
                        .help("关闭窗口，内容保留在便签管理里")
                }
                .font(.system(size: 12))
                .foregroundStyle(style == .darkTop ? Color.white : Color.primary)
                .tint(style == .darkTop ? Color.white : Color.primary)
                .buttonStyle(.borderless)
                .padding(.horizontal, style == .widget ? 16 : 12)
                .padding(.top, style == .widget ? 10 : 5)
                .padding(.bottom, 5)
                .background(headerBg(for: note), in: Rectangle())

                Rectangle().fill(headerLine(for: note)).frame(height: 1)

                VStack(alignment: .leading, spacing: 4) {
                    if let error = store.errorMessage { Text(error).foregroundStyle(.red).font(.caption) }
                    NoteEditor(controller: editor, date: id, backing: store)
                        .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, style == .widget ? 14 : 12)
                .padding(.top, 8)
                .padding(.bottom, 4)

                if style != .darkTop || hovering {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    FormatBar(editor: editor)
                        .padding(.horizontal, style == .widget ? 14 : 12)
                        .padding(.vertical, 5)
                        .padding(.bottom, style == .widget ? 4 : 0)
                }
            }
            .frame(minWidth: WidgetSize.small.width, maxWidth: .infinity,
                   minHeight: WidgetSize.small.height, maxHeight: .infinity, alignment: .top)
            .background(paperBg(for: note), in: Rectangle())
            .background {
                if style == .widget { WindowBackground() }
            }
            .overlay {
                if style == .darkTop && !settings.translucent {
                    Rectangle().strokeBorder(Color.black.opacity(0.22), lineWidth: 1)
                }
            }
            .onHover { hovering = $0 }
        }
    }

    private func headerBg(for note: RegularNote) -> Color {
        let alpha: Double = settings.translucent ? 0.92 : 1.0
        switch style {
        case .darkTop: return Color(white: 0.22).opacity(alpha)
        case .sticky: return stickyHeaderColor(note.color).opacity(alpha)
        case .widget: return note.color.tint.opacity(0.16)
        }
    }

    private func headerLine(for note: RegularNote) -> Color {
        switch style {
        case .darkTop: return Color.black.opacity(0.28)
        case .sticky: return Color.black.opacity(0.10)
        case .widget: return Color.primary.opacity(0.10)
        }
    }

    private func paperBg(for note: RegularNote) -> Color {
        let alpha: Double = settings.translucent ? 0.90 : 1.0
        switch style {
        case .darkTop: return Color(white: 0.93).opacity(alpha)
        case .sticky: return stickyPaperColor(note.color).opacity(alpha)
        case .widget: return note.color.tint.opacity(0.04)
        }
    }

    private func stickyPaperColor(_ c: NoteColor) -> Color {
        switch c {
        case .yellow: return Color(red: 0.99, green: 0.94, blue: 0.62)
        case .blue: return Color(red: 0.80, green: 0.91, blue: 0.99)
        case .mint: return Color(red: 0.78, green: 0.94, blue: 0.88)
        case .purple: return Color(red: 0.90, green: 0.85, blue: 0.98)
        case .coral: return Color(red: 0.99, green: 0.84, blue: 0.88)
        case .gray: return Color(white: 0.92)
        }
    }

    private func stickyHeaderColor(_ c: NoteColor) -> Color {
        switch c {
        case .yellow: return Color(red: 0.97, green: 0.90, blue: 0.48)
        case .blue: return Color(red: 0.70, green: 0.85, blue: 0.97)
        case .mint: return Color(red: 0.67, green: 0.89, blue: 0.81)
        case .purple: return Color(red: 0.83, green: 0.76, blue: 0.96)
        case .coral: return Color(red: 0.97, green: 0.75, blue: 0.81)
        case .gray: return Color(white: 0.85)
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
    @ObservedObject private var settings = WindowSettings.shared
    @State private var query = ""
    @State private var deleting: RegularNote?
    @State private var selecting = false
    @State private var selected = Set<String>()
    @State private var confirmBulkDelete = false
    @State private var openIDs = Set<String>()
    @State private var todayOpen = false
    private var app: AppDelegate { AppDelegate.shared }

    private var filteredNotes: [RegularNote] {
        store.notes.filter {
            query.isEmpty || $0.title.localizedStandardContains(query) || $0.text.localizedStandardContains(query)
        }
    }

    private func toggleSelection(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func refresh() {
        openIDs = Set(app.regularPanels.keys)
        todayOpen = app.notePanel != nil
        let valid = Set(store.notes.map(\.id))
        selected.formIntersection(valid)
        if store.notes.isEmpty { selecting = false }
    }

    private func section(_ title: String, opened: Bool) -> some View {
        let matches = filteredNotes.filter { openIDs.contains($0.id) == opened }
        return Section(title) {
            if !selecting && opened == todayOpen && (query.isEmpty || "今日便签 Today".localizedStandardContains(query)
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
                let isSelected = selected.contains(note.id)
                HStack {
                    if selecting {
                        Button { toggleSelection(note.id) } label: {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        }
                    }
                    Circle().fill(note.color.tint).frame(width: 10, height: 10)
                    Button {
                        if selecting { toggleSelection(note.id) }
                        else { app.openRegularNoteWindow(note.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.title).lineLimit(1)
                            if !note.text.isEmpty {
                                Text(note.text.prefix(64)).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    if !selecting {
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
    }

    var body: some View {
        let visibleIDs = Set(filteredNotes.map(\.id))
        let allSelected = !visibleIDs.isEmpty && visibleIDs.isSubset(of: selected)
        VStack(spacing: 12) {
            HStack {
                TextField("搜索标题或正文", text: $query)
                if !store.notes.isEmpty {
                    Button(selecting ? "完成" : "多选") {
                        selecting.toggle()
                        if !selecting { selected.removeAll() }
                    }
                }
                if !selecting {
                    Button { app.newRegularNote() } label: { Label("新建普通便签", systemImage: "plus") }
                        .disabled(store.unreadable)
                }
            }
            HStack(spacing: 8) {
                Text("便签样式").font(.subheadline).foregroundStyle(.secondary)
                Picker("便签样式", selection: $settings.noteStyle) {
                    ForEach(NoteStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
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
            if selecting {
                VStack(spacing: 8) {
                    HStack {
                        Text(selected.isEmpty ? "请选择要批量操作的便签" : "已选 \(selected.count) 张")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(allSelected ? "全不选" : "全选") {
                            if allSelected { selected.subtract(visibleIDs) }
                            else { selected.formUnion(visibleIDs) }
                        }
                        .disabled(visibleIDs.isEmpty)
                    }
                    HStack(spacing: 8) {
                        Menu("改颜色") {
                            ForEach(NoteColor.allCases, id: \.self) { c in
                                Button {
                                    let updated = store.setColor(selected, color: c)
                                    for note in updated { app.updateNoteTitle(note) }
                                } label: {
                                    Label(c.name, systemImage: "circle.fill")
                                }
                            }
                        }
                        .disabled(selected.isEmpty)
                        Button("打开") {
                            for id in selected { app.openRegularNoteWindow(id) }
                        }
                        .disabled(selected.isEmpty || selected.isSubset(of: openIDs))
                        Button("关闭") {
                            for id in selected where openIDs.contains(id) { app.closeRegularNoteWindow(id) }
                        }
                        .disabled(selected.isDisjoint(with: openIDs))
                        Spacer()
                        Button("删除…", role: .destructive) { confirmBulkDelete = true }
                            .disabled(selected.isEmpty)
                    }
                }
            } else {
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
        }
        .padding()
        .onAppear { refresh() }
        .onReceive(app.noteWindowsChanged) { refresh() }
        .onChange(of: store.notes.map(\.id)) { _, _ in refresh() }
        .alert("删除「\(deleting?.title ?? "")」？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { note in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                NoteTextView.flushAll()
                if store.delete(note.id) { app.closeRegularNoteWindow(note.id) }
            }
        } message: { _ in Text("将删除这张便签及其内容。只想移出桌面，请用「关闭」。") }
        .alert("删除选中的 \(selected.count) 张便签？", isPresented: $confirmBulkDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                NoteTextView.flushAll()
                let deletedIDs = store.delete(selected)
                for id in deletedIDs { app.closeRegularNoteWindow(id) }
                selected.subtract(deletedIDs)
                if store.notes.isEmpty { selecting = false }
            }
        } message: { Text("将永久删除这些便签及其内容。只想移出桌面，请用「关闭」。") }
    }
}
