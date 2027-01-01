import SwiftUI

/// 右上角三个小圆点，像系统窗口的红黄绿：设置、休息、缩小。鼠标放上去显示里面的小图标
struct WindowDots: View {
    var showSettings = true
    @EnvironmentObject var store: PlanStore
    @Environment(\.panelState) private var panelState
    @State private var hovering = false

    var body: some View {
        let items = TodaySummaryView.items(store)
        let restable = items.filter { store.canRest($0.plan) }
        let resting = items.filter(\.resting)
        HStack(spacing: 8) {
            if showSettings {
                Menu { AppMenuItems() } label: { dot(Color(white: 0.55), "gearshape.fill") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help("设置：钉住、计时、缩小样式、开机启动、退出")
            }
            Button {
                if !resting.isEmpty { resting.forEach { store.cancelRest($0.plan.id) } }
                else { PlanActions.rest(restable.map(\.plan)) }
            } label: {
                dot(.orange, resting.isEmpty ? "cup.and.saucer.fill" : "arrow.uturn.backward")
                    .opacity(resting.isEmpty && restable.isEmpty ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .disabled(resting.isEmpty && restable.isEmpty)
            .help(!resting.isEmpty ? "取消休息：恢复原计划"
                  : restable.isEmpty ? "今天没有能休息的书" : "今日休息：所有在学的书今天休息，计划往后挪一天，不算断签")
            if let panelState {
                Button { panelState.collapse() } label: { dot(.green, "arrow.down.right.and.arrow.up.left") }
                    .buttonStyle(.plain)
                    .help(panelState.wantedStyle == .circle ? "缩小成小圆" : "缩小成一条")
            }
        }
        .onHover { hovering = $0 }
    }

    private func dot(_ c: Color, _ icon: String) -> some View {
        ZStack {
            Circle().fill(c)
            Circle().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5)
            if hovering {
                Image(systemName: icon).font(.system(size: 7, weight: .bold)).foregroundStyle(Color.black.opacity(0.6))
            }
        }
        .frame(width: 13, height: 13)
        .contentShape(Circle())
    }
}

/// 计时中才显示（从设置里的“计时”开始）
struct TimerBanner: View {
    @ObservedObject var timer = StudyTimer.shared
    var body: some View {
        if timer.active || timer.finished { StudyTimerView().padding(.bottom, 8) }
    }
}

/// 计划书管理：导入、归档和批量操作。
/// 点“选择”可以勾几本书，一起暂停 / 继续学习 / 自动顺延 / 归档
struct LibraryView: View {
    @EnvironmentObject var store: PlanStore
    let onBack: () -> Void
    let onOpen: (Plan) -> Void
    @State private var showArchived = false
    @State private var selecting = UserDefaults.standard.string(forKey: "snapshotPage") == "librarySelect"
    @State private var selected: Set<UUID> = UserDefaults.standard.string(forKey: "snapshotPage") == "librarySelect"
        ? Set(PlanStore.shared.plans.prefix(2).map(\.id)) : []

    var body: some View {
        let active = store.plans.filter { !$0.archived }
        let archived = store.plans.filter { $0.archived }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: onBack) { Image(systemName: "chevron.left") }.help("回去")
                    Spacer()
                }
                .buttonStyle(.borderless)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "books.vertical.fill").foregroundStyle(Color.accentColor)
                    Text("计划书管理").font(.title3.bold())
                    Spacer()
                    if !store.plans.isEmpty {
                        Button(selecting ? "完成" : "选择") {
                            selecting.toggle()
                            selected = []
                        }
                        .buttonStyle(.borderless)
                        .help(selecting ? "退出选择" : "勾选几本书，一起暂停、顺延、归档")
                    }
                }
                Text(selecting ? "点书勾选，再用下面的按钮一起改" : "点一本书进去学；右键可以编辑、暂停、归档、删除")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    if !selecting {
                        Button { PlanActions.openImport() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "plus").font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("新书").font(.headline)
                                    Text("导入计划文字，生成一本新书").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                                .foregroundStyle(.secondary))
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(active) { p in card(p, current: p.id == store.currentPlanID) }

                    if !archived.isEmpty {
                        DisclosureGroup(isExpanded: $showArchived) {
                            VStack(spacing: 10) {
                                ForEach(archived) { p in card(p, current: false) }
                            }
                            .padding(.top, 6)
                        } label: {
                            Text("已归档 \(archived.count) 本").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(16)
            }

            if selecting {
                Divider()
                BulkBar(selected: $selected, all: store.plans.map(\.id))
            }
        }
    }

    @ViewBuilder
    private func card(_ p: Plan, current: Bool) -> some View {
        if selecting {
            let on = selected.contains(p.id)
            HStack(spacing: 8) {
                Button { toggle(p.id) } label: {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(on ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                BookCard(plan: p, isCurrent: on) { toggle(p.id) }
            }
        } else {
            BookCard(plan: p, isCurrent: current) { onOpen(p) }
        }
    }

    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }
}

/// 选了几本书之后，底部一起操作的那一条
struct BulkBar: View {
    @EnvironmentObject var store: PlanStore
    @Binding var selected: Set<UUID>
    let all: [UUID]

    var body: some View {
        let books = store.plans.filter { selected.contains($0.id) }
        let none = books.isEmpty
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(none ? "还没选书" : "已选 \(books.count) 本").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button(selected.count == all.count ? "全不选" : "全选") {
                    selected = selected.count == all.count ? [] : Set(all)
                }
                .buttonStyle(.borderless).font(.subheadline)
            }
            HStack(spacing: 8) {
                Button { for p in books { store.pause(p.id) } } label: { Label("暂停", systemImage: "pause.fill") }
                    .disabled(!books.contains { !store.isPaused($0) })
                    .help("这几本都停在现在这天，不提醒、不算断签")
                Button { for p in books { store.resume(p.id) } } label: { Label("继续学习", systemImage: "play.fill") }
                    .disabled(!books.contains { store.isPaused($0) })
                    .help("暂停的那几本从今天接着学，后面的往后顺延")
                Menu {
                    Button("打开：没打卡时自动顺延") { for p in books { store.setAutoPostpone(p.id, true) } }
                    Button("关闭：没打卡时问我") { for p in books { store.setAutoPostpone(p.id, false) } }
                    Divider()
                    Button("没打卡的天现在顺延") { for p in books { store.postponeMissed(p.id) } }
                        .disabled(!books.contains { !store.missedDays($0).isEmpty })
                } label: { Label("顺延", systemImage: "calendar.badge.clock") }
                    .fixedSize()
                Menu {
                    Button("保底 1.5 小时版：打开") { for p in books { store.setHoursPerDay(p, 1.5) } }
                    Button("保底 1.5 小时版：关闭") { for p in books { store.setHoursPerDay(p, 2.5) } }
                    Divider()
                    Button("归档") { for p in books { store.setArchived(p.id, true) }; selected = [] }
                    Button("取消归档") { for p in books { store.setArchived(p.id, false) } }
                } label: { Label("更多", systemImage: "ellipsis.circle") }
                    .fixedSize()
            }
            .controlSize(.small)
            .disabled(none)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct BookCard: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let isCurrent: Bool
    let onOpen: () -> Void

    var body: some View {
        let done = store.completedCount(plan)
        let total = plan.days.count
        let status = store.status(plan)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(store.tint(plan)).frame(width: 8, height: 8)
                    Text(plan.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    if !plan.alias.isEmpty {
                        Text(plan.alias).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                            .help("简称：“今天要做”里每行前面显示它")
                    }
                    Spacer(minLength: 6)
                    Text(status.rawValue)
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(color(status).opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color(status).opacity(0.35), lineWidth: 0.5))
                        .foregroundStyle(color(status))
                }
                Text("\(total) 天 · 已完成 \(done) / \(total) · \(plan.days.first?.date ?? plan.startDate) 开始")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Text("连续打卡 \(store.streak(plan)) 天 · 累计 \(store.totalCheckins(plan)) 天 · 学习 \(String(format: "%g", store.totalHours(plan))) 小时")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(store.streak(plan) > 0 ? Color.orange : .secondary)
                if let last = store.lastStudied(plan) {
                    Text("上次学到 Day \(last.day)：\(last.learnTopic)")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    ProgressView(value: Double(done), total: Double(max(total, 1)))
                    Text("\(total == 0 ? 0 : done * 100 / total)%")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isCurrent ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: isCurrent ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("打开") { onOpen() }
            BookActions(plan: plan)
        }
        .help("点一下进去学这本书；右键可以编辑、归档、删除")
    }

    private func color(_ s: PlanStore.BookStatus) -> Color {
        switch s {
        case .studying: return .accentColor
        case .finished: return .green
        case .ended: return .secondary
        case .notStarted: return .orange
        case .archived: return .secondary
        case .paused: return .purple
        }
    }
}

/// 窗口里的 App 菜单：菜单栏图标被刘海挡住时也能找到开机启动、桌面模式、退出
struct AppMenuItems: View {
    var inWidget = false
    @AppStorage("autoPostponeDefault") private var autoPostponeDefault = false
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        if !inWidget {
            Button("打开书架") { AppDelegate.shared.showLibrary() }
            Button("显示今天组件") { AppDelegate.shared.showPanel() }
            Divider()
        }
        Menu("便签") {
            Button("Today") { AppDelegate.shared.openNoteWindow() }
            Button("新建普通便签") { AppDelegate.shared.newRegularNote() }
            Button("便签管理…") { AppDelegate.shared.showNoteManager() }
            Divider()
            Menu("便签样式") {
                Picker("便签样式", selection: $settings.noteStyle) {
                    ForEach(NoteStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.inline)
            }
        }
        Menu("外观与窗口") {
            Toggle("半透明（像桌面小组件）", isOn: $settings.translucent)
            Toggle("完成烟花特效", isOn: $settings.confettiEnabled)
            WidgetSizeMenu()
            Divider()
            Menu("计划显示") {
                Picker("计划显示", selection: $settings.planMode) { WindowModePickerItems() }.pickerStyle(.inline)
            }
            Menu("便签显示") {
                Picker("便签显示", selection: $settings.noteMode) { WindowModePickerItems() }.pickerStyle(.inline)
            }
            Divider()
            Menu("计划缩小") {
                Picker("计划缩小", selection: $settings.collapseStyle) {
                    ForEach(CollapseStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }.pickerStyle(.inline)
            }
            Menu("便签缩小") {
                Picker("便签缩小", selection: $settings.noteCollapseStyle) {
                    ForEach(CollapseStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }.pickerStyle(.inline)
            }
        }
        TimerMenu()
        Menu("更多设置") {
            Toggle("自动顺延（全部计划及新书）", isOn: Binding(
                get: { autoPostponeDefault },
                set: { PlanStore.shared.setAutoPostponeForAll($0) }))
            Toggle("开机启动", isOn: Binding(
                get: { LoginItem.isEnabled },
                set: { on in
                    UserDefaults.standard.set(!on, forKey: "loginItemUserDisabled")
                    LoginItem.set(on)
                }))
            Toggle("在程序坞显示", isOn: $settings.showInDock)
            Toggle("允许 AI / 外部程序操控（MCP）", isOn: $settings.allowAPI)
            Toggle("复习 / 重做提醒发系统通知", isOn: Binding(
                get: { UserDefaults.standard.bool(forKey: "reviewNotify") },
                set: { on in
                    UserDefaults.standard.set(on, forKey: "reviewNotify")
                    if on { ReviewNotifier.requestPermission() }
                }))
        }
        Divider()
        Button("隐藏今天组件") { AppDelegate.shared.hideWidget() }
        Button("退出每日计划（⌘Q）") { NSApp.terminate(nil) }
    }
}

/// 显示方式的三个选项：桌面 / 置顶 / 普通
struct WindowModePickerItems: View {
    var body: some View {
        ForEach(WindowMode.allCases, id: \.self) { Text($0.name).tag($0) }
    }
}

// MARK: - 今天组件和休息菜单共用的在学列表

enum TodaySummaryView {
    struct Item: Identifiable {
        let plan: Plan
        let day: PlanDay           // 休息中时是明天要学的那天
        var resting = false
        var id: UUID { plan.id }
    }

    static func items(_ store: PlanStore) -> [Item] {
        store.plans.filter { !$0.archived }.compactMap { p in
            switch store.state(for: p) {
            case .active(let d): return Item(plan: p, day: d)
            case .rest(let d): return Item(plan: p, day: d, resting: true)
            default: return nil
            }
        }
    }

}

extension PlanStore {
    /// 每本书自己的颜色（首页色条、计划书管理里书名前的小圆点）：按书 ID 稳定映射，增删其他书不变色
    func tint(_ plan: Plan) -> Color {
        let palette: [Color] = [.purple, .teal, .orange, .pink, .blue, .green, .indigo, .brown, .mint, .red]
        var hash: UInt64 = 14695981039346656037
        for b in plan.id.uuidString.utf8 {
            hash ^= UInt64(b)
            hash &*= 1099511628211
        }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

/// 休息中的那一行：今天休息、明天继续哪天
struct RestNote: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let next: PlanDay
    @Environment(\.panelFamily) private var family

    var body: some View {
        let over = store.isOverLimitRest(plan)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "cup.and.saucer.fill").foregroundStyle(over ? Color.orange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(over ? "今天休息（次数已用完，连续打卡会中断）" : "今天休息，连续打卡不会断").font(.callout)
                    .foregroundStyle(over ? Color.orange : .primary)
                    .lineLimit(family.isShort ? 1 : nil)
                // 一格高（小 / 中）放不下：次要的两行不显示
                if !family.isShort {
                    Text("休息次数：已用 \(store.restUsed(plan)) / \(store.restAllowance(plan)) 次").font(.subheadline).foregroundStyle(.secondary)
                    Text("明天 \(DateUtil.short(next.date)) 继续 Day \(next.day)：\(next.learnTopic)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// 设置菜单里的“计时”：选一个时长就开始；计时中页面上才显示剩余时间
struct TimerMenu: View {
    @ObservedObject var timer = StudyTimer.shared
    var body: some View {
        Menu(timer.active ? "计时（进行中）" : "计时") {
            ForEach(StudyTimer.presets + [90], id: \.self) { m in
                Button("\(m) 分钟") { timer.start(minutes: m) }
            }
            Button("自定义…") { TimerMenu.askCustom() }
            if timer.active {
                Divider()
                Button("结束这次计时") { timer.stop() }
            }
        }
    }

    static func askCustom() {
        let t = StudyTimer.shared
        let a = NSAlert()
        a.messageText = "自定义计时"
        a.informativeText = "多少分钟（1–600）"
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        f.stringValue = "\(t.customMinutes)"
        a.accessoryView = f
        a.addButton(withTitle: "开始")
        a.addButton(withTitle: "取消")
        a.window.initialFirstResponder = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn, let m = Int(f.stringValue.trimmingCharacters(in: .whitespaces)) else { return }
        t.customMinutes = min(max(m, 1), 600)
        t.start(minutes: t.customMinutes)
    }
}
