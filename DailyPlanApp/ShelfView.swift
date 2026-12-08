import SwiftUI

/// 书架：像背单词 App 选单词书一样，一本书就是一个计划
struct ShelfView: View {
    @EnvironmentObject var store: PlanStore
    @EnvironmentObject var settings: WindowSettings
    let onOpen: (Plan) -> Void
    var onOpenToday: () -> Void = {}
    @State private var showArchived = false

    var body: some View {
        let active = store.plans.filter { !$0.archived }
        let archived = store.plans.filter { $0.archived }
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("我的计划书").font(.title3.bold())
                    Text("选一本计划书，开始每日学习").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu { AppMenuItems() } label: { Image(systemName: "gearshape") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("开机启动、桌面模式、退出")
                CollapseButton()
                PinButton().buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    StudyTimerView()
                    if settings.showTodaySummary {
                        TodaySummaryView(onOpen: onOpen, onOpenToday: onOpenToday)
                    }
                    ForEach(active) { p in
                        BookCard(plan: p, isCurrent: p.id == store.currentPlanID) { onOpen(p) }
                    }

                    Button { PlanActions.openImport() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus").font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("新书").font(.headline)
                                Text("导入计划文字，生成一本新书").font(.caption).foregroundStyle(.secondary)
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

                    if !archived.isEmpty {
                        DisclosureGroup(isExpanded: $showArchived) {
                            VStack(spacing: 10) {
                                ForEach(archived) { p in
                                    BookCard(plan: p, isCurrent: false) { onOpen(p) }
                                }
                            }
                            .padding(.top, 6)
                        } label: {
                            Text("已归档 \(archived.count) 本").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(12)
            }
        }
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
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Text(status.rawValue)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(color(status).opacity(0.18), in: Capsule())
                        .foregroundStyle(color(status))
                }
                Text("\(total) 天 · 已完成 \(done) / \(total) · \(plan.days.first?.date ?? plan.startDate) 开始")
                    .font(.caption).foregroundStyle(.secondary)
                Text("连续打卡 \(store.streak(plan)) 天 · 累计 \(store.totalCheckins(plan)) 天 · 学习 \(String(format: "%g", store.totalHours(plan))) 小时")
                    .font(.caption)
                    .foregroundStyle(store.streak(plan) > 0 ? Color.orange : .secondary)
                if let last = store.lastStudied(plan) {
                    Text("上次学到 Day \(last.day)：\(last.learnTopic)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    ProgressView(value: Double(done), total: Double(max(total, 1)))
                    Text("\(total == 0 ? 0 : done * 100 / total)%")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isCurrent ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isCurrent ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("打开") { onOpen() }
            Button("在新窗口打开") { AppDelegate.shared.openBookWindow(plan.id) }
            Button("编辑这本书…") { PlanActions.openEditor(plan) }
            Button("导出打勾记录（Markdown）…") { PlanActions.export(plan) }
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
        }
    }
}

/// 窗口里的 App 菜单：菜单栏图标被刘海挡住时也能找到开机启动、桌面模式、退出
struct AppMenuItems: View {
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        Toggle("开机启动", isOn: Binding(
            get: { LoginItem.isEnabled },
            set: { on in
                UserDefaults.standard.set(!on, forKey: "loginItemUserDisabled")
                LoginItem.set(on)
            }))
        Toggle("钉住（一直在最前面）", isOn: $settings.pinned).disabled(settings.desktopMode)
        Toggle("桌面模式（贴在桌面上）", isOn: $settings.desktopMode)
        Toggle("在程序坞显示", isOn: $settings.showInDock)
        Toggle("书架顶部显示“今天要做”", isOn: $settings.showTodaySummary)
        Toggle("半透明背景（像桌面小组件）", isOn: $settings.translucent)
        if settings.translucent {
            Picker("玻璃底色", selection: $settings.glassLevel) {
                ForEach(0..<3, id: \.self) { Text(WindowSettings.glassLevelNames[$0]).tag($0) }
            }
        }
        Toggle("允许 AI / 外部程序操控（MCP）", isOn: $settings.allowAPI)
        Toggle("复习 / 重做提醒发系统通知", isOn: Binding(
            get: { UserDefaults.standard.bool(forKey: "reviewNotify") },
            set: { on in
                UserDefaults.standard.set(on, forKey: "reviewNotify")
                if on { ReviewNotifier.requestPermission() }
            }))
        Divider()
        Button("隐藏窗口") { AppDelegate.shared.panel.orderOut(nil) }
        Button("退出每日计划（⌘Q）") { NSApp.terminate(nil) }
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
            VStack(alignment: .leading, spacing: 10) {
                Button { onOpenToday?() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("今天要做").font(.headline)
                        if onOpenToday != nil {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(DateUtil.display(store.today)).font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(onOpenToday == nil)
                .help("只看今天要做的")
                ForEach(items) { item in
                    BookToday(plan: item.plan, day: item.day, onOpen: { onOpen(item.plan) }, resting: item.resting)
                    if item.id != items.last?.id { Divider() }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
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
        @State private var showLearn = false
        @State private var showLeet = false

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: onOpen) {
                        HStack(spacing: 4) {
                            Text(plan.name).font(.subheadline.bold()).lineLimit(1)
                            Text(resting ? "· 今天休息" : "· Day \(day.day)").font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("进到这本书")
                    Spacer()
                    if store.streak(plan) > 0 {
                        Label("\(store.streak(plan))", systemImage: "flame.fill")
                            .font(.caption).foregroundStyle(.orange)
                            .help("已连续打卡 \(store.streak(plan)) 天")
                    }
                    if showNoteDot { BookNoteDot(plan: plan) }
                    if showRestButton {
                        if resting {
                            Button("取消休息") { PlanStore.shared.cancelRest(plan.id) }
                                .font(.caption).buttonStyle(.borderless)
                                .help("恢复原计划：明天起的每一天挪回来一天")
                        } else if store.canRest(plan) {
                            let left = store.restLeft(plan)
                            Button { PlanActions.rest([plan]) } label: {
                                Label(left > 0 ? "休息（剩 \(left) 次）" : "休息（已用完）", systemImage: "cup.and.saucer")
                            }
                            .font(.caption).buttonStyle(.borderless)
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
                if resting {
                    RestNote(plan: plan, next: day)
                } else {
                MissedPrompt(plan: plan, compact: true)
                // 点具体事项看详情（和书里一样），点上面的书名才进到书里
                CheckRow(checked: store.binding(plan, day.date, \.learn),
                         text: "学什么：\(day.learnTopic)", review: !day.needsReview.isEmpty) { showLearn = true }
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

/// 休息中的那一行：今天休息、明天继续哪天
struct RestNote: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let next: PlanDay

    var body: some View {
        let over = store.isOverLimitRest(plan)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "cup.and.saucer.fill").foregroundStyle(over ? Color.orange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(over ? "今天休息（次数已用完，连续打卡会中断）" : "今天休息，连续打卡不会断").font(.callout)
                    .foregroundStyle(over ? Color.orange : .primary)
                Text("休息次数：已用 \(store.restUsed(plan)) / \(store.restAllowance(plan)) 次").font(.caption2).foregroundStyle(.secondary)
                Text("明天 \(DateUtil.short(next.date)) 继续 Day \(next.day)：\(next.learnTopic)")
                    .font(.caption).foregroundStyle(.secondary)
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
        let working = items.filter { !$0.resting }
        let restable = items.filter { store.canRest($0.plan) }
        // 加到今天的“补”的那几天也算进今天的进度
        let carried = working.flatMap { i in store.carriedDays(i.plan).map { (i.plan, $0) } }
        let total = working.reduce(0) { n, i in n + 1 + (i.day.leetcode.isEmpty ? 0 : 1) + store.tasks(i.plan, i.day.date).count }
            + carried.reduce(0) { n, c in n + 1 + (c.1.leetcode.isEmpty ? 0 : 1) }
        let done = working.reduce(0) { n, i in
            let p = store.progress(i.plan, i.day.date)
            return n + (p.learn ? 1 : 0) + (!i.day.leetcode.isEmpty && p.leetcode ? 1 : 0)
                + store.tasks(i.plan, i.day.date).filter(\.done).count
        } + carried.reduce(0) { n, c in
            let p = store.progress(c.0, c.1.date)
            return n + (p.learn ? 1 : 0) + (!c.1.leetcode.isEmpty && p.leetcode ? 1 : 0)
        }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button(action: onBack) { Label("书架", systemImage: "chevron.left") }
                    Spacer()
                    Menu { AppMenuItems() } label: { Image(systemName: "gearshape") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    CollapseButton()
                    PinButton()
                }
                .buttonStyle(.borderless)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("今天要做").font(.title3.bold())
                    DailyNoteButton()          // 小花：今日便签
                    Spacer()
                    if !restable.isEmpty {
                        Button { PlanActions.rest(restable.map(\.plan)) } label: { Label("今日休息", systemImage: "cup.and.saucer") }
                            .help("所有在学的书今天都休息：今天和后面的计划往后挪一天，不算断签")
                    } else if items.contains(where: \.resting) {
                        Button { items.filter(\.resting).forEach { store.cancelRest($0.plan.id) } } label: {
                            Label("取消休息", systemImage: "arrow.uturn.backward")
                        }
                        .help("恢复原计划")
                    }
                }
                .buttonStyle(.borderless)
                HStack {
                    Text(DateUtil.display(store.today))
                    Spacer()
                    if total > 0 { Text("已完成 \(done) / \(total) 项") }
                }
                .font(.caption).foregroundStyle(.secondary)
                if total > 0 {
                    ProgressView(value: Double(done), total: Double(total))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            Divider()

            ScrollView {
                VStack(spacing: 10) {
                    StudyTimerView()
                    if items.isEmpty {
                        VStack(spacing: 8) {
                            Text("今天没有在学的书").foregroundStyle(.secondary)
                            Button("回书架", action: onBack)
                        }
                        .padding(.top, 30)
                    }
                    ForEach(items) { item in
                        TodaySummaryView.BookToday(plan: item.plan, day: item.day, onOpen: { onOpen(item.plan) },
                                                   showNoteDot: true, resting: item.resting, showRestButton: true)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(12)
            }
        }
    }
}
