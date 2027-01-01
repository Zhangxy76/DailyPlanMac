import SwiftUI
import AppKit

/// 用实际标题区域划分拖动范围，鼠标事件由非激活面板处理，不干预清单和菜单。
private struct TodayHandle: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? PlanPanel)?.todayHandle = self
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ nsView: Marker, context: Context) {}
}


/// 只投影现有计划及当天的勾选记录，补打仍写回原来的那一天。
struct TodayTask: Identifiable {
    let plan: Plan
    let day: PlanDay
    let key: String
    let title: String
    let done: Bool
    let extra: TaskRow?
    let details: TaskDetails

    var id: String { "\(plan.id)/\(day.id)/\(day.date)/\(key)" }

    init(_ plan: Plan, _ day: PlanDay, _ key: String, _ title: String,
         _ progress: DayProgress, extra: TaskRow? = nil) {
        self.plan = plan
        self.day = day
        self.key = key
        self.title = title
        self.extra = extra
        done = extra?.done ?? (key == "learn" ? progress.learn : progress.leetcode)
        details = progress.details[key] ?? TaskDetails()
    }

    @MainActor func toggle(_ store: PlanStore) {
        let willComplete = !done
        if let extra {
            store.toggleTask(plan, day.date, extra)
        } else {
            store.binding(plan, day.date, key == "learn" ? \.learn : \.leetcode).wrappedValue.toggle()
        }
        if willComplete {
            ConfettiController.shared.celebrateCheck(store: store)
        }
    }

    func edit(_ store: PlanStore, _ change: (inout TaskDetails) -> Void) {
        store.mutate(plan) { book in
            var info = book.days[day.date]?.details[key] ?? TaskDetails()
            change(&info)
            book.days[day.date, default: DayProgress()].details[key] = info.isEmpty ? nil : info
        }
    }
}

struct TodayGroup: Identifiable {
    let item: TodaySummaryView.Item
    let tasks: [TodayTask]
    var id: UUID { item.id }

    init(_ item: TodaySummaryView.Item, store: PlanStore) {
        self.item = item
        var rows: [TodayTask] = []
        let p = item.plan
        if !item.resting {
            for day in [item.day] + store.carriedDays(p) {
                let progress = store.progress(p, day.date)
                rows.append(TodayTask(p, day, "learn", day.learnTopic, progress))
                if !day.leetcode.isEmpty {
                    rows.append(TodayTask(p, day, "leetcode", day.leetcode.title, progress))
                }
                if day.date == store.today {
                    for t in store.tasks(p, day.date) {
                        rows.append(TodayTask(p, day, t.id, t.text, progress, extra: t))
                    }
                }
            }
        }
        tasks = rows
    }

    func visible(focus: Bool, small: Bool) -> [TodayTask] {
        let rows = tasks.filter { !focus || $0.details.starred }
        let ordered = rows.filter { $0.details.starred } + rows.filter { !$0.details.starred }
        if small, let next = ordered.first(where: { !$0.done }) ?? ordered.first { return [next] }
        return ordered
    }
}

enum WidgetTitle {
    static let key = "todayWidgetTitle"
    static let defaultText = "Just do it！"

    static func display(_ input: String) -> String {
        let text = input.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? defaultText : text
    }

    @MainActor static func edit() {
        let alert = NSAlert()
        alert.messageText = "自定义组件标题"
        alert.informativeText = "留空即可恢复「\(defaultText)」。"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = defaultText
        field.stringValue = UserDefaults.standard.string(forKey: key) ?? defaultText
        field.usesSingleLineMode = true
        alert.accessoryView = field
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = display(field.stringValue)
        let defaults = UserDefaults.standard
        guard value != (defaults.string(forKey: key) ?? defaultText) else { return }
        if value == defaultText { defaults.removeObject(forKey: key) }
        else { defaults.set(value, forKey: key) }
    }
}

struct TodayWidget: View {
    @EnvironmentObject private var store: PlanStore
    @Environment(\.panelFamily) private var family
    @Environment(\.widgetReceded) private var receded
    @State private var focus = false
    @State private var status = false
    @AppStorage(WidgetTitle.key) private var title = WidgetTitle.defaultText
    @AppStorage("todayBookLabels") private var showNames = false

    private var small: Bool { family == .small }
    private var short: Bool { family.isShort }

    var body: some View {
        let items = TodaySummaryView.items(store)
        let groups = items.map { TodayGroup($0, store: store) }.filter { group in
            !focus || group.tasks.contains { $0.details.starred }
        }
        let complete = items.filter { !$0.resting && store.isComplete($0.plan, $0.day) }.count
        let active = items.filter { !$0.resting }
        VStack(spacing: 0) {
            header(complete, active: active)
            ScrollView {
                VStack(alignment: .leading, spacing: short ? 5 : 10) {
                    TimerBanner()
                    if items.isEmpty {
                        Button { AppDelegate.shared.showLibrary() } label: {
                            Label(store.plans.isEmpty ? "导入第一本书" : "今天没有任务 · 打开书架", systemImage: "books.vertical")
                        }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
                    } else if groups.isEmpty {
                        Button("暂无重点 · 显示全部") { focus = false }.buttonStyle(.plain)
                    }
                    ForEach(groups) { g in
                        TodayBookGroup(group: g, small: small, short: short, names: showNames, focus: focus)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, small ? 10 : 14)
                .padding(.vertical, short ? 4 : 7)
            }
            if !short {
                Divider()
                HStack(spacing: 14) {
                    statusButton(complete, items)
                    Spacer()
                    Button { focus.toggle() } label: {
                        Label(focus ? "全部" : "重点", systemImage: focus ? "star.fill" : "star")
                    }
                    .foregroundStyle(focus ? Color.accentColor : .secondary)
                    Menu {
                        Button("今日便签") { AppDelegate.shared.openNoteWindow() }
                        Button("新建普通便签") { AppDelegate.shared.newRegularNote() }
                        Button("便签管理…") { AppDelegate.shared.showNoteManager() }
                    } label: { Label("便签", systemImage: "note.text") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                .buttonStyle(.plain).font(.subheadline)
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WindowBackground())
    }

    private func header(_ count: Int, active: [TodaySummaryView.Item]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: small ? 4 : 8) {
                    Text(WidgetTitle.display(title))
                        .font(.system(size: small ? 13 : 14, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1).truncationMode(.tail)
                    if !small {
                        Text(DateUtil.short(store.today))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                    if short {
                        Text("\(count)/\(active.count)")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .accessibilityLabel("已打卡 \(count) 本，共 \(active.count) 本")
                    }
                }
                .padding(.leading, small ? 14 : 18)
                .padding(.trailing, small ? 14 : 10)
                .padding(.top, small ? 6 : 6)
                .padding(.bottom, small ? 4 : 4)
                .frame(maxWidth: .infinity, minHeight: short ? 34 : 38)
                .contentShape(Rectangle())
                .background(TodayHandle())
                .contextMenu {
                    Menu("添加任务") {
                        if active.isEmpty { Button("新书…", action: PlanActions.openImport) }
                        ForEach(active) { item in Button(item.plan.name) { addTask(item.plan, item.day.date) } }
                    }
                    Button("打开书架") { AppDelegate.shared.showLibrary() }
                    Button("自定义标题…") { WidgetTitle.edit() }
                    Toggle("只看重点", isOn: $focus)
                    Toggle("始终显示书名", isOn: $showNames)
                    if small { Button("缩小组件") { AppDelegate.shared.panel.collapseState?.collapse() } }
                    Divider()
                    AppMenuItems(inWidget: true)
                }
                .help("按住拖动，右键修改标题、添加任务或打开书架")
                if !small {
                    WindowDots(showSettings: false)
                        .padding(.top, 2)
                        .padding(.trailing, 18)
                }
            }
            .buttonStyle(.plain)
            Divider()
        }
    }

    private func statusButton(_ count: Int, _ items: [TodaySummaryView.Item]) -> some View {
        Button { status.toggle() } label: {
            Label("已打卡 \(count) 本", systemImage: "checkmark.circle")
        }
        .foregroundStyle(Color.accentColor)
        .popover(isPresented: $status) {
            VStack(alignment: .leading, spacing: 10) {
                Text("今日打卡").font(.headline)
                ForEach(items) { item in
                    HStack {
                        Circle().fill(store.tint(item.plan)).frame(width: 8, height: 8)
                        Text(item.plan.name).lineLimit(1)
                        Spacer()
                        Text(item.resting ? "休息" : store.isComplete(item.plan, item.day) ? "已打卡" : "未打卡")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("完成学习和当天安排的力扣即可打卡。临时和重复任务另计。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding().frame(width: 275)
        }
    }

    private func addTask(_ plan: Plan, _ date: String) {
        focus = false
        AppDelegate.shared.openWindow(title: plan.name + " · 添加任务", size: NSSize(width: 380, height: 410)) { close in
            TaskEditor(plan: plan, date: date, row: nil, scope: .future, close: close)
        }
    }
}

private struct TodayBookGroup: View {
    @EnvironmentObject var store: PlanStore
    let group: TodayGroup
    let small: Bool
    let short: Bool
    let names: Bool
    let focus: Bool
    @State private var hover = false
    @State private var all = false
    @State private var details: String?

    var body: some View {
        let item = group.item
        let plan = item.plan
        let shown = group.visible(focus: focus, small: small && !all)
        let remaining = small ? group.tasks.filter { !focus || $0.details.starred }.count - shown.count : 0
        VStack(alignment: .leading, spacing: short ? 1 : 3) {
            if names || !short || item.resting {
                HStack(spacing: 4) {
                    Button { AppDelegate.shared.openInLibrary(plan) } label: {
                        Text("\(plan.name) · Day \(item.day.day)").lineLimit(1)
                    }.help("在书架打开")
                    Spacer(minLength: 0)
                    if !small {
                        BookNoteDot(plan: plan)
                        if item.resting {
                            Button("取消休息") { store.cancelRest(plan.id) }
                        } else if store.canRest(plan) {
                            Button("休息") { PlanActions.rest([plan]) }
                                .help("剩余 \(store.restLeft(plan)) 次")
                        }
                    }
                }
                .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                .frame(height: 16).opacity(hover || names || item.resting ? 1 : 0)
                .allowsHitTesting(hover || names || item.resting)
            }
            VStack(alignment: .leading, spacing: short ? 3 : 6) {
                if item.resting {
                    if small { Button("取消休息") { store.cancelRest(plan.id) }.font(.caption) }
                    else { RestNote(plan: plan, next: item.day) }
                } else {
                    MissedPrompt(plan: plan, compact: true)
                    ForEach(shown) { task in
                        taskRow(task, remaining: remaining, firstID: shown.first?.id)
                    }
                }
            }
            .padding(.leading, small ? 5 : 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 0.5).fill(store.tint(plan)).frame(width: 3)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onChange(of: item.day.id) { _, _ in
            details = nil
            all = false
        }
        .contextMenu {
            Button("在书架打开「\(plan.name)」") { AppDelegate.shared.openInLibrary(plan) }
            Button("在独立窗口打开") { AppDelegate.shared.openBookWindow(plan.id) }
            if item.resting { Button("取消休息") { store.cancelRest(plan.id) } }
            else if store.canRest(plan) { Button("今天休息") { PlanActions.rest([plan]) } }
        }
    }

    private func taskRow(_ t: TodayTask, remaining: Int, firstID: String?) -> some View {
        let title = (t.day.id == group.item.day.id ? "" : "补 Day \(t.day.day) · ") +
            (small ? "" : t.key == "learn" ? t.plan.rowLabel + "：" : t.key == "leetcode" ? "力扣：" : "") + t.title
        return HStack(spacing: small ? 3 : 6) {
            Button { t.toggle(store) } label: {
                Image(systemName: t.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(t.done ? Color.accentColor : .secondary)
                    .font(.system(size: 16)).frame(width: 19, height: 21)
            }.help(t.done ? "取消完成" : "完成任务")
            Button { details = t.id } label: {
                Text(title).lineLimit(short ? 1 : 2).multilineTextAlignment(.leading)
                    .strikethrough(t.done).foregroundStyle(t.done ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .help(t.plan.name + " · " + t.title)
            .popover(isPresented: Binding(get: { details == t.id }, set: { if !$0 && details == t.id { details = nil } })) {
                TodayTaskDetail(task: t)
            }
            if t.key == "learn" && t.day.id == group.item.day.id { ShiftDot(t.plan, in: store, day: t.day) }
            if !small && t.extra?.rule != nil { Image(systemName: "repeat").font(.caption).foregroundStyle(.secondary) }
            if small && remaining > 0 {
                Button("+\(remaining)") { all = true }.font(.caption).foregroundStyle(Color.accentColor)
            } else if small && all && t.id == firstID {
                Button { all = false } label: { Image(systemName: "chevron.up").font(.caption) }
            } else {
                TaskStar(task: t)
            }
        }
        .font(small ? .caption : .callout)
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
    }
}

private struct TaskStar: View {
    @EnvironmentObject var store: PlanStore
    let task: TodayTask
    private var starred: Bool { store.progress(task.plan, task.day.date).details[task.key]?.starred == true }
    var body: some View {
        Button { task.edit(store) { $0.starred.toggle() } } label: {
            Image(systemName: starred ? "star.fill" : "star")
                .font(.system(size: 13)).foregroundStyle(starred ? Color.accentColor : .secondary)
                .frame(width: 18, height: 20)
        }.buttonStyle(.plain).help(starred ? "取消重点" : "标为重点")
    }
}

private struct TodayTaskDetail: View {
    @EnvironmentObject var store: PlanStore
    let task: TodayTask
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let book = task.plan
        let day = task.day
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Button { dismiss(); AppDelegate.shared.openInLibrary(book) } label: {
                    Label(book.name, systemImage: "book")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                Spacer()
                Text("Day \(day.day) · \(DateUtil.short(day.date))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                TaskStar(task: task)
            }
            Divider()
            if let row = task.extra {
                TaskSection(plan: book, date: day.date, onlyID: row.id)
                if let r = row.rule {
                    Text("重复频率：\(r.frequency.summary)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if task.key == "learn" {
                ScrollView {
                    NoteCard(plan: book, day: day, embedded: true)
                }
                .frame(maxHeight: 400)
            } else {
                LeetCard(plan: book, day: day, embedded: true)
                if !day.leetcode.title.contains("重做") {
                    Divider()
                    HStack {
                        Spacer()
                        WrongBookButton(plan: book, day: day)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 340, alignment: .leading)
    }
}
