import SwiftUI

/// 第一页（刚打开）：只有 📚（计划书管理）、▶（今天要做）、右上角三个点，下面是在学的书和简介
struct ShelfView: View {
    @EnvironmentObject var store: PlanStore
    let onOpen: (Plan) -> Void
    var onOpenToday: () -> Void = {}
    var onOpenLibrary: () -> Void = {}

    var body: some View {
        let books = store.plans.filter { !$0.archived }
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(action: onOpenLibrary) {
                    Image(systemName: "books.vertical.fill").font(.title3).foregroundStyle(Color.accentColor)
                }
                .help("计划书管理：所有的书、新书、简称、已归档")
                Button(action: onOpenToday) {
                    Image(systemName: "play.fill").font(.title3)
                }
                .help("今天要做")
                Spacer()
                WindowDots()
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    TimerBanner()
                    if books.isEmpty {
                        Button(action: onOpenLibrary) {
                            Text("还没有计划书，点 📚 加一本").font(.callout).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 20)
                    }
                    ForEach(books) { p in BookBrief(plan: p) { onOpen(p) } }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        }
    }
}

/// 第一页的一本书：颜色圆点、书名、简介（Day 几 / 共几天 · 百分比，或者暂停、休息）
struct BookBrief: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let onOpen: () -> Void
    @State private var hovering = false
    @Environment(\.panelFamily) private var family

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Circle().fill(store.tint(plan)).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(plan.name).font(.callout).lineLimit(1)
                    // 小号（一格）放不下两行：只留书名
                    if family != .small {
                        Text(brief).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6).padding(.horizontal, 6)
            .widgetCard(Color.primary.opacity(hovering ? 0.06 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("在新窗口打开") { AppDelegate.shared.openBookWindow(plan.id) }
            Button(plan.alias.isEmpty ? "设置简称…" : "修改简称…") { PlanActions.askAlias(plan) }
        }
    }

    private var brief: String {
        let n = plan.days.count
        let pct = n == 0 ? 0 : store.completedCount(plan) * 100 / n
        switch store.state(for: plan) {
        case .active(let d): return "Day \(d.day) / \(n) · \(pct)%"
        case .rest(let d): return "今天休息 · 明天 Day \(d.day) / \(n)"
        case .paused(let d): return "已暂停 · 停在 Day \(d.day) / \(n)"
        case .notStarted(let d): return "\(DateUtil.short(d.date)) 开始 · 共 \(n) 天"
        case .finished: return "已完成 · \(pct)%"
        case .empty: return "还没有内容"
        }
    }
}

/// 右上角三个小圆点，像系统窗口的红黄绿：设置、休息、缩小。鼠标放上去显示里面的小图标
struct WindowDots: View {
    @EnvironmentObject var store: PlanStore
    @Environment(\.panelState) private var panelState
    @State private var hovering = false

    var body: some View {
        let items = TodaySummaryView.items(store)
        let restable = items.filter { store.canRest($0.plan) }
        let resting = items.filter(\.resting)
        HStack(spacing: 8) {
            Menu { AppMenuItems() } label: { dot(Color(white: 0.55), "gearshape.fill") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("设置：钉住、计时、缩小样式、开机启动、退出")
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

/// 计划书管理：所有的书、新书、已归档（从“我的计划书”右边的书图标进来）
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
                    WindowDots()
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
                            .overlay(RoundedRectangle(cornerRadius: 10)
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
                    Button("打开：没打卡时自动顺延（不问）") { for p in books { store.setAutoPostpone(p.id, true) } }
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
                        Text(plan.alias).font(.subheadline).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                            .help("简称：“今天要做”里每行前面显示它")
                    }
                    Spacer(minLength: 6)
                    Text(status.rawValue)
                        .font(.subheadline.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(color(status).opacity(0.18), in: Capsule())
                        .foregroundStyle(color(status))
                }
                Text("\(total) 天 · 已完成 \(done) / \(total) · \(plan.days.first?.date ?? plan.startDate) 开始")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("连续打卡 \(store.streak(plan)) 天 · 累计 \(store.totalCheckins(plan)) 天 · 学习 \(String(format: "%g", store.totalHours(plan))) 小时")
                    .font(.subheadline)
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
            .widgetCard(Color.primary.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isCurrent ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isCurrent ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新窗口打开") { AppDelegate.shared.openBookWindow(plan.id) }
            Button(plan.alias.isEmpty ? "设置简称…" : "修改简称…") { PlanActions.askAlias(plan) }
            Button("编辑这本书…") { PlanActions.openEditor(plan) }
            Button("导出打勾记录（Markdown）…") { PlanActions.export(plan) }
            Divider()
            PauseMenuItems(plan: plan)
            Divider()
            Button(plan.archived ? "取消归档" : "归档") { store.setArchived(plan.id, !plan.archived) }
            Button("删除这本书…", role: .destructive) { PlanActions.confirmDelete(plan) }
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
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        // 成对的放在一行（横排）：计划 | 便签
        Section("显示") {
            ControlGroup {
                Menu("计划") {
                    Picker("计划", selection: $settings.planMode) { WindowModePickerItems() }.pickerStyle(.inline)
                }
                Menu("便签") {
                    Picker("便签", selection: $settings.noteMode) { WindowModePickerItems() }.pickerStyle(.inline)
                }
            }
        }
        Section("便签") {
            ControlGroup {
                Button("Today") { AppDelegate.shared.openNoteWindow() }
                Button("便签") { AppDelegate.shared.openRegularNoteWindow() }
            }
        }
        Section("缩小样式") {
            ControlGroup {
                Menu("计划") {
                    Picker("计划的", selection: $settings.collapseStyle) {
                        ForEach(CollapseStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                    }.pickerStyle(.inline)
                }
                Menu("便签") {
                    Picker("便签的", selection: $settings.noteCollapseStyle) {
                        ForEach(CollapseStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                    }.pickerStyle(.inline)
                }
            }
        }
        Section("背景") {
            Toggle("半透明（像桌面小组件）", isOn: $settings.translucent)
        }
        Divider()
        TimerMenu()
        Menu("更多") {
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
        Button("隐藏窗口") { AppDelegate.shared.panel.orderOut(nil) }
        Button("退出每日计划（⌘Q）") { NSApp.terminate(nil) }
    }
}

/// 显示方式的三个选项：桌面 / 置顶 / 普通
struct WindowModePickerItems: View {
    var body: some View {
        ForEach(WindowMode.allCases, id: \.self) { Text($0.name).tag($0) }
    }
}

// MARK: - 书架顶部：今天要做（所有在学的书的今天，放在一起）

struct TodaySummaryView: View {
    @EnvironmentObject var store: PlanStore
    let onOpen: (Plan) -> Void
    var onOpenToday: (() -> Void)? = nil

    struct Item: Identifiable {
        let plan: Plan
        let day: PlanDay           // 休息中时是明天要学的那天
        var resting = false
        var id: UUID { plan.id }
    }

    var body: some View {
        let items = Self.items(store)
        if !items.isEmpty {
            // 像便签一样：没有标题和横线，每本书左边一条自己颜色的细条；
            // 书名平时不显示，鼠标放到那本书上才出现在它上方的空隙里
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    BookToday(plan: item.plan, day: item.day, onOpen: { onOpen(item.plan) }, resting: item.resting, minimal: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetCard(Color.accentColor.opacity(0.07))
        }
    }

    /// 所有在学的书今天那一天
    static func items(_ store: PlanStore) -> [Item] {
        store.plans.filter { !$0.archived }.compactMap { p in
            switch store.state(for: p) {
            case .active(let d): return Item(plan: p, day: d)
            case .rest(let d): return Item(plan: p, day: d, resting: true)
            default: return nil
            }
        }
    }

    /// 一本书今天的几行：学什么、力扣、临时 / 重复任务，都能直接打勾
    struct BookToday: View {
        @EnvironmentObject var store: PlanStore
        let plan: Plan
        let day: PlanDay
        let onOpen: () -> Void
        var showNoteDot = false        // “今天要做”页：书名右边显示备注圆点
        var resting = false            // 这本书今天休息
        var showRestButton = false     // “今天要做”页：每本书能单独休息 / 取消休息
        var minimal = false            // 首页：不显示书名，左边色条；鼠标放上来才显示书名
        @State private var showLearn = false
        @State private var hovering = false
        @State private var showLeet = false

        var body: some View {
            if minimal {
                VStack(alignment: .leading, spacing: 2) {
                    // 书名的位置一直留着（就是书与书之间的空隙），鼠标放上来才显示，下面的行不会跳
                    header(small: true)
                        .frame(height: 16)
                        .opacity(hovering ? 1 : 0)
                        .allowsHitTesting(hovering)
                    rows
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5).fill(store.tint(plan)).frame(width: 3)
                        }
                }
                .padding(.top, 4)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    header(small: false)
                    rows
                }
            }
        }

        @ViewBuilder private func header(small: Bool) -> some View {
                HStack(spacing: 6) {
                    Button(action: onOpen) {
                        HStack(spacing: 4) {
                            Text(plan.name).font(small ? .subheadline : .subheadline.bold()).lineLimit(1)
                                .foregroundStyle(small ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                            Text(resting ? "· 今天休息" : "· Day \(day.day)").font(.subheadline).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("进到这本书")
                    Spacer()
                    if store.streak(plan) > 0 {
                        Label("\(store.streak(plan))", systemImage: "flame.fill")
                            .font(.subheadline).foregroundStyle(.orange)
                            .help("已连续打卡 \(store.streak(plan)) 天")
                    }
                    if showNoteDot { BookNoteDot(plan: plan) }
                    if showRestButton {
                        if resting {
                            Button("取消休息") { PlanStore.shared.cancelRest(plan.id) }
                                .font(.subheadline).buttonStyle(.borderless)
                                .help("恢复原计划：明天起的每一天挪回来一天")
                        } else if store.canRest(plan) {
                            let left = store.restLeft(plan)
                            Button { PlanActions.rest([plan]) } label: {
                                Label(left > 0 ? "休息（剩 \(left) 次）" : "休息（已用完）", systemImage: "cup.and.saucer")
                            }
                            .font(.subheadline).buttonStyle(.borderless)
                            .foregroundStyle(left > 0 ? Color.primary : Color.orange)
                            .help(left > 0 ? "这本书今天休息：今天和后面的计划都往后挪一天，不算断签。一共 \(store.restAllowance(plan)) 次，还剩 \(left) 次"
                                           : "次数已用完：还能休息，但会中断连续打卡")
                        }
                    }
                    Button { AppDelegate.shared.openBookWindow(plan.id) } label: {
                        Image(systemName: "macwindow.badge.plus")
                    }
                    .buttonStyle(.borderless)
                    .help("在新窗口打开这本书")
                }
                .font(small ? .subheadline : nil)
        }

        @ViewBuilder private var rows: some View {
            VStack(alignment: .leading, spacing: 6) {
                if resting {
                    RestNote(plan: plan, next: day)
                } else {
                MissedPrompt(plan: plan, compact: true)
                // 点具体事项看详情（和书里一样），点上面的书名才进到书里
                CheckRow(checked: store.binding(plan, day.date, \.learn),
                         text: "\(plan.rowLabel)：\(day.learnTopic)", review: !day.needsReview.isEmpty) { showLearn = true }
                    .popover(isPresented: $showLearn, arrowEdge: .leading) { NoteCard(plan: plan, day: day) }
                if !day.leetcode.isEmpty {
                    CheckRow(checked: store.binding(plan, day.date, \.leetcode),
                             text: "力扣：\(day.leetcode.title)", review: false) { showLeet = true }
                        .popover(isPresented: $showLeet, arrowEdge: .leading) { LeetCard(plan: plan, day: day) }
                }
                // 临时 / 重复任务：点名字修改，⋯ 里能改、删（重复任务会问只改今天还是以后都改）
                TaskSection(plan: plan, date: day.date)
                CarriedDays(plan: plan)
                }
            }
        }
    }
}

extension PlanStore {
    /// 每本书自己的颜色（首页色条、计划书管理里书名前的小圆点）：按书加进来的顺序分，不变
    func tint(_ plan: Plan) -> Color {
        let palette: [Color] = [.purple, .teal, .orange, .pink, .blue, .green, .indigo, .brown, .mint, .red]
        let i = plans.firstIndex { $0.id == plan.id } ?? 0
        return palette[i % palette.count]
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

// MARK: - 今天要做（单独一页，只显示今天要做的，不带书架）

struct TodayAllView: View {
    @EnvironmentObject var store: PlanStore
    let onBack: () -> Void
    let onOpen: (Plan) -> Void

    var body: some View {
        let items = TodaySummaryView.items(store)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                    .help("回去")
                Text(DateUtil.display(store.today)).font(.headline)
                Spacer()
                WindowDots()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 4)

            ScrollView {
                // 像便签一样：只有今天要做的，每本书左边一条自己颜色的细条；书名鼠标放上去才出现
                VStack(alignment: .leading, spacing: 0) {
                    TimerBanner()
                    if items.isEmpty {
                        Text("今天没有要做的").font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(items) { item in
                        TodaySummaryView.BookToday(plan: item.plan, day: item.day, onOpen: { onOpen(item.plan) },
                                                   showNoteDot: true, resting: item.resting, showRestButton: true, minimal: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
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

/// “今天要做”最下面：暂停中的书，一行一本，能直接继续学习
struct PausedBooksRow: View {
    @EnvironmentObject var store: PlanStore
    let onOpen: (Plan) -> Void

    var body: some View {
        let paused = store.plans.filter { !$0.archived && store.isPaused($0) }
        if !paused.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("暂停中").font(.subheadline).foregroundStyle(.secondary)
                ForEach(paused) { p in
                    HStack(spacing: 6) {
                        Image(systemName: "pause.circle").foregroundStyle(.secondary)
                        Button { onOpen(p) } label: {
                            (Text(p.name).font(.subheadline)
                             + Text(store.pausedDay(p).map { " · 停在 Day \($0.day)" } ?? "").font(.subheadline).foregroundColor(.secondary))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button("继续学习") { store.resume(p.id) }
                            .font(.subheadline).buttonStyle(.borderless)
                            .help("停着的那天挪到今天，后面的往后顺延")
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetCard(Color.primary.opacity(0.03))
        }
    }
}
