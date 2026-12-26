import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 页面：书架 → 某本书的今天页 → 总览 → 某一天
enum Page: Equatable {
    case shelf
    case todayAll           // 只显示今天要做的（所有在学的书），不带书架
    case library            // 计划书管理：所有书、新书、已归档
    case today
    case overview
    case wrongBook
    case day(UUID)
}

struct ContentView: View {
    @EnvironmentObject var store: PlanStore
    @EnvironmentObject var settings: WindowSettings
    @State private var page: Page = ContentView.initialPage
    /// 从哪里进的书：书里左上角的返回按钮回到这里（书架 或 今天要做）
    @State private var home: Page = UserDefaults.standard.string(forKey: "snapshotPage") == "bookFromToday" ? .todayAll : .shelf

    /// 打开 App 先看到书架（调试截图时可以用 -snapshotPage today / overview 直接进书）
    static var initialPage: Page {
        switch UserDefaults.standard.string(forKey: "snapshotPage") {
        case "today": return .today
        case "overview": return .overview
        case "wrongBook": return .wrongBook
        case "todayAll": return .todayAll
        case "library", "librarySelect": return .library
        case "bookFromToday": return .today        // 调试：假装是从“今天要做”点进来的
        default: return .shelf
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if page == .todayAll {
                TodayAllView(onBack: { page = .shelf }) { plan in
                    store.currentPlanID = plan.id
                    home = .todayAll
                    page = .today
                }
            } else if page == .library {
                LibraryView(onBack: { page = .shelf }) { plan in
                    store.currentPlanID = plan.id
                    home = .library
                    page = .today
                }
            } else if page == .shelf || store.currentPlan == nil {
                ShelfView(onOpen: { plan in
                    store.currentPlanID = plan.id
                    home = .shelf
                    page = .today
                }, onOpenToday: { page = .todayAll }, onOpenLibrary: { page = .library })
            } else if let plan = store.currentPlan {
                BookPages(plan: plan, page: $page, standalone: false, home: home)
            }
        }
        .padding(.top, 16)     // 没有标题栏，顶部多留点，避开大圆角
        .background {
            Button("") { NSApp.terminate(nil) }.keyboardShortcut("q").hidden()
        }
        .frame(minWidth: WidgetSize.small.width, minHeight: WidgetSize.small.height)
        .background(WindowBackground())
        .onChange(of: store.plans.map(\.id)) { _, ids in
            // 当前这本书被删了 → 回书架
            if let id = store.currentPlanID, !ids.contains(id) { page = .shelf }
        }
    }
}

/// 一本书里的页面：今天 / 总览 / 错题本 / 某一天。主窗口和“单独窗口”共用
struct BookPages: View {
    let plan: Plan
    @Binding var page: Page
    let standalone: Bool          // true = 单独弹出的窗口，固定显示这本书，没有“书架”按钮
    var home: Page = .shelf       // 左上角返回到哪：书架 或 今天要做

    var body: some View {
        VStack(spacing: 0) {
            BookHeader(plan: plan, page: $page, standalone: standalone, home: home)
            Divider()
            Group {
                switch page {
                case .today, .shelf, .todayAll, .library:
                    TodayView(plan: plan)
                case .overview:
                    OverviewView(plan: plan, onOpenWrongBook: { page = .wrongBook }) { page = .day($0.id) }
                case .wrongBook:
                    WrongBookView(plan: plan)
                case .day(let id):
                    if let day = plan.days.first(where: { $0.id == id }) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Day \(day.day) · \(DateUtil.display(day.date))")
                                    .font(.subheadline.bold())
                                DayDetail(plan: plan, day: day)
                            }
                            .padding(16)
                        }
                    } else {
                        OverviewView(plan: plan, onOpenWrongBook: { page = .wrongBook }) { page = .day($0.id) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

/// 单独弹出的窗口：固定显示一本书
struct BookWindowView: View {
    @EnvironmentObject var store: PlanStore
    @EnvironmentObject var settings: WindowSettings
    let planID: UUID
    @State private var page: Page = .today

    var body: some View {
        Group {
            if let plan = store.plans.first(where: { $0.id == planID }) {
                BookPages(plan: plan, page: $page, standalone: true)
            } else {
                Text("这本书已经删除了").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 16)     // 没有标题栏，顶部多留点，避开大圆角
        .frame(minWidth: WidgetSize.small.width, minHeight: WidgetSize.small.height)
        .background(WindowBackground())
    }
}

// MARK: - 书里的顶部：< 书架 + 书名 + Day X / N · 日期 + 进度 + 钉住

struct BookHeader: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    @Binding var page: Page
    var standalone = false
    var home: Page = .shelf
    @State private var addingTask = false

    /// “+”加到哪一天：看某一天时加到那天，其他页面加到今天这一天
    private var taskDate: String? {
        if case .day(let id) = page { return plan.days.first { $0.id == id }?.date }
        return store.state(for: plan).day?.date
    }

    var body: some View {
        let state = store.state(for: plan)
        let done = store.completedCount(plan)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                switch page {
                case .day, .wrongBook:
                    Button { page = .overview } label: { Label("总览", systemImage: "chevron.left") }
                case .overview:
                    Button { page = .today } label: { Label("今天", systemImage: "chevron.left") }
                default:
                    if standalone {
                        Label("单独窗口", systemImage: "macwindow").foregroundStyle(.secondary)
                            .help("这个窗口固定显示这一本书；关掉它不影响主窗口")
                    } else {
                        Button { page = home } label: {
                            Label(home == .todayAll ? "今天要做" : (home == .library ? "计划书" : "书架"), systemImage: "chevron.left")
                        }
                    }
                }
                Spacer()
                if page == .today {
                    Button { page = .overview } label: { Label("总览", systemImage: "list.bullet") }
                        .help("看全部 \(plan.days.count) 天")
                }
                Menu {
                    if standalone {
                        Button("关闭这个窗口") { AppDelegate.shared.closeBookWindow(plan.id) }
                    } else {
                        Button("在新窗口打开") { AppDelegate.shared.openBookWindow(plan.id) }
                    }
                    Divider()
                    Button("编辑这本书…") { PlanActions.openEditor(plan) }
                    Button(plan.alias.isEmpty ? "设置简称…" : "修改简称…") { PlanActions.askAlias(plan) }
                    Button("导出打勾记录（Markdown）…") { PlanActions.export(plan) }
                    Toggle("保底 1.5 小时版（打卡按 1.5 小时计）", isOn: Binding(
                        get: { store.book(plan).hoursPerDay < 2 },
                        set: { store.setHoursPerDay(plan, $0 ? 1.5 : 2.5) }))
                    Divider()
                    PauseMenuItems(plan: plan)
                    Divider()
                    Button(plan.archived ? "取消归档" : "归档") { store.setArchived(plan.id, !plan.archived) }
                    Button("删除这本书…", role: .destructive) { PlanActions.confirmDelete(plan) }
                    Divider()
                    AppMenuItems()
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                WindowDots().padding(.leading, 4)
            }
            .buttonStyle(.borderless)

            Text(plan.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Text(title(state)).font(.headline)

            ProgressView(value: Double(done), total: Double(max(plan.days.count, 1)))
            HStack(spacing: 6) {
                Text("已完成 \(done) / \(plan.days.count) 天").foregroundStyle(.secondary)
                Spacer()
                StreakLabel(plan: plan)
                if let date = taskDate {
                    Button { addingTask = true } label: {
                        Image(systemName: "plus.circle.fill").font(.body).foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.borderless)
                    .help(date == store.today ? "加一个今天的任务" : "给 \(DateUtil.short(date)) 加一个任务")
                    .sheet(isPresented: $addingTask) {
                        TaskEditor(plan: plan, date: date, row: nil, scope: .future) { addingTask = false }
                    }
                }
            }
            .font(.subheadline)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func title(_ s: TodayState) -> String {
        let n = plan.days.count
        switch s {
        case .notStarted(let d): return "还没开始，Day \(d.day) 是 \(DateUtil.short(d.date))"
        case .active(let d): return "Day \(d.day) / \(n) · \(DateUtil.display(store.today))"
        case .finished(let d): return "已完成，Day \(d.day) 验收清单"
        case .rest(let d): return "今天休息 · 明天继续 Day \(d.day) / \(n)"
        case .paused(let d): return "已暂停 · 停在 Day \(d.day) / \(n)"
        case .empty: return "这本书里还没有任何一天"
        }
    }
}

// MARK: - 今天页

struct TodayView: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan

    var body: some View {
        let state = store.state(for: plan)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                BookNoteCard(plan: plan)
                MissedPrompt(plan: plan)
                if case .finished = state {
                    Text("计划已结束：一共完成 \(store.completedCount(plan)) / \(plan.days.count) 天")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if case .paused(let d) = state {
                    PausedCard(plan: plan, day: d)
                } else if case .rest(let next) = state {
                    HStack(alignment: .firstTextBaseline) {
                        RestNote(plan: plan, next: next)
                        Spacer()
                        Button("取消休息") { store.cancelRest(plan.id) }.buttonStyle(.borderless).font(.subheadline)
                    }
                    .padding(10)
                    .widgetCard(Color.secondary.opacity(0.1))
                    TimerBanner()
                } else if let day = state.day {
                    DayDetail(plan: plan, day: day)
                    CarriedDays(plan: plan)
                    TimerBanner()
                    DueList(plan: plan, day: day)
                    if case .active = state, let t = store.dayAfter(day, in: plan) {
                        Divider()
                        Text("明天 Day \(t.day)：\(t.learnTopic)")
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(16)
        }
    }
}

/// 书的菜单里：暂停 / 继续学习、没打卡自动顺延
struct PauseMenuItems: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan

    var body: some View {
        if store.isPaused(plan) {
            Button("继续学习（从今天接着学）") { store.resume(plan.id) }
        } else {
            Button("暂停这本书") { store.pause(plan.id) }
        }
        Toggle("没打卡时自动顺延", isOn: Binding(
            get: { store.book(plan).autoPostpone },
            set: { store.setAutoPostpone(plan.id, $0) }))
    }
}

/// 暂停中的书：停在哪天，点“继续学习”从今天接着学
struct PausedCard: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let day: PlanDay

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
                Text("这本书暂停了").font(.callout)
                Spacer()
                Button { store.resume(plan.id) } label: { Label("继续学习", systemImage: "play.fill") }
                    .controlSize(.small)
                    .help("Day \(day.day) 挪到今天，后面每一天跟着往后挪")
            }
            if let on = store.book(plan).pausedOn {
                Text("\(DateUtil.short(on)) 暂停，停在 Day \(day.day)：\(day.learnTopic)")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Text("暂停期间不提醒、不算断签；哪天点“继续学习”，就从那天接着学 Day \(day.day)，后面的往后顺延")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetCard(Color.secondary.opacity(0.1))
    }
}

/// 一次顺延涉及同一本书的整个日程，点圆点才展示具体影响。
struct ShiftDot: View {
    @EnvironmentObject private var store: PlanStore
    let planID: UUID
    let shift: AutoShift
    @State private var showing = false
    @State private var carryFailed = false

    init?(_ plan: Plan, in store: PlanStore, day: PlanDay) {
        guard let pending = store.pendingShift(plan) else { return nil }
        guard day.id == pending.firstID, day.date == pending.date else { return nil }
        planID = plan.id
        shift = pending
    }

    var body: some View {
        Button {
            carryFailed = false
            showing = true
        } label: {
            Circle()
                .fill(Color(hue: shift.dotHue ?? 0.55, saturation: 0.8, brightness: 1))
                .frame(width: 5, height: 5)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("已自动顺延，点一下可改为加到今天")
        .accessibilityLabel("已自动顺延，选择是否加到今天")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 8) {
                Text("要加到今天吗？").font(.headline)
                Text(shift.summary + "。加到今天会恢复原日程，漏做的任务和今天的一起做。")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if carryFailed {
                    Text("原日期有其他记录，请在总览中核对。").font(.caption)
                }
                HStack {
                    Spacer()
                    Button("保留顺延") {
                        showing = false
                        store.dismissShift(planID, token: shift.token)
                    }
                    Button("加到今天") {
                        if store.convertShiftToCarry(planID, token: shift.token) {
                            showing = false
                        } else {
                            carryFailed = true
                        }
                    }
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(width: 232)
        }
    }
}

/// 发现之前有没打卡的天：问一句要顺延，还是加到今天一起做
struct MissedPrompt: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    var compact = false            // “今天要做”页里用小一点的

    var body: some View {
        let ms = store.missedDays(plan)
        if let first = ms.first, let last = ms.last {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(ms.count == 1
                         ? "\(Self.when(first.date, store.today)) Day \(first.day) 没打卡"
                         : "Day \(first.day)–\(last.day) 这 \(ms.count) 天没打卡")
                        .font(compact ? .subheadline : .callout)
                    Spacer()
                    Button { store.dismissMissed(plan.id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).font(.subheadline).foregroundStyle(.secondary)
                        .help("先不管：保持原样，算没打卡（以后还能在总览里补）")
                }
                HStack(spacing: 8) {
                    Button { store.postponeMissed(plan.id) } label: { Label("顺延", systemImage: "calendar.badge.clock") }
                        .help("Day \(first.day) 挪到今天做，后面每一天都往后挪；已经打的勾跟着走")
                    Button { store.carryMissedToToday(plan.id) } label: { Label("加到今天", systemImage: "plus.circle") }
                        .help("计划不动，没做完的事加到今天一起做，做完算补打卡")
                }
                .controlSize(.small)
                Text("没打卡的那天连续打卡会中断；顺延和加到今天都不会丢已经打的勾")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetCard(Color.orange.opacity(0.15))
        }
    }

    static func when(_ date: String, _ today: String) -> String {
        date == DateUtil.adding(days: -1, to: today) ? "昨天" : DateUtil.short(date)
    }
}

/// 加到今天的那几天：在今天下面一起显示，打勾就是补
struct CarriedDays: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan

    var body: some View {
        let days = store.carriedDays(plan)
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(days) { d in CarriedDayRows(plan: plan, day: d) }
            }
        }
    }
}

struct CarriedDayRows: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let day: PlanDay
    @State private var showLearn = false
    @State private var showLeet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("补 Day \(day.day)").font(.subheadline.bold())
                Text("· \(DateUtil.short(day.date)) 的").font(.subheadline).foregroundStyle(.secondary)
                if store.isComplete(plan, day) {
                    Label("已补", systemImage: "checkmark").font(.subheadline).foregroundStyle(.green)
                }
            }
            CheckRow(checked: store.binding(plan, day.date, \.learn),
                     text: "学什么：\(day.learnTopic)", review: !day.needsReview.isEmpty) { showLearn = true }
                .popover(isPresented: $showLearn, arrowEdge: .leading) { NoteCard(plan: plan, day: day) }
            if !day.leetcode.isEmpty {
                CheckRow(checked: store.binding(plan, day.date, \.leetcode),
                         text: "力扣：\(day.leetcode.title)", review: false) { showLeet = true }
                    .popover(isPresented: $showLeet, arrowEdge: .leading) { LeetCard(plan: plan, day: day) }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetCard(Color.orange.opacity(0.07))
    }
}

/// 一天的内容：只有“学什么”和力扣两行，点一下才弹出备注
struct DayDetail: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let day: PlanDay
    @State private var showLearn = false
    @State private var showLeet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CheckRow(checked: store.binding(plan, day.date, \.learn),
                     text: "学什么：\(day.learnTopic)",
                     review: !day.needsReview.isEmpty, shiftDot: ShiftDot(plan, in: store, day: day)) { showLearn = true }
                .popover(isPresented: $showLearn, arrowEdge: .leading) {
                    NoteCard(plan: plan, day: day)
                }

            if !day.leetcode.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    CheckRow(checked: store.binding(plan, day.date, \.leetcode),
                             text: "力扣：\(day.leetcode.title)", review: false) { showLeet = true }
                        .popover(isPresented: $showLeet, arrowEdge: .leading) {
                            LeetCard(plan: plan, day: day)
                        }
                    if !day.leetcode.title.contains("重做") {
                        if store.isWrong(plan, day) {
                            // 点错了可以原地撤回
                            Button {
                                store.removeWrong(plan, PlanStore.leetKey(day.leetcode))
                            } label: {
                                Label("在错题本", systemImage: "xmark.circle.fill")
                                    .labelStyle(.titleAndIcon)
                            }
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .buttonStyle(.borderless)
                            .help("点一下移出错题本（误点了就点这里撤回）。不移出的话，3 天后会出现在今天页底部让你重做")
                        } else {
                            Button("难 / 错了") { store.addWrong(plan, day) }
                                .font(.subheadline)
                                .buttonStyle(.borderless)
                                .help("这道题进错题本，3 天后再重做")
                        }
                    }
                }
            }

            TaskSection(plan: plan, date: day.date)

            VStack(alignment: .leading, spacing: 4) {
                Text("今天最重要的一件事").font(.subheadline).foregroundStyle(.secondary)
                TextField("早上写一句…", text: store.binding(plan, day.date, \.mostImportant), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)
            }
        }
    }
}

struct CheckRow: View {
    @Binding var checked: Bool
    let text: String
    let review: Bool
    var shiftDot: ShiftDot? = nil
    let onTap: () -> Void
    @Environment(\.panelFamily) private var family

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { checked.toggle() } label: {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(checked ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)

            Button(action: onTap) {
                HStack {
                    Text(text)
                        .strikethrough(checked, color: .secondary)
                        .foregroundStyle(checked ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(family.isShort ? 1 : nil)        // 一格高（小 / 中）：只显示一行，点开看全文
                    if review {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                            .help("这天有待确认的地方，去“编辑当前计划”里改")
                    }
                    if shiftDot == nil { Spacer(minLength: 0) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let shiftDot {
                shiftDot.layoutPriority(1)
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 备注卡片

struct NoteCard: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let day: PlanDay

    var body: some View {
        let n = day.notes
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Day \(day.day) · \(DateUtil.display(day.date))").font(.subheadline).foregroundStyle(.secondary)
                Text("学什么：\(day.learnTopic)").font(.headline)
                if !n.learnDetail.isEmpty && n.learnDetail != day.learnTopic {
                    Text(n.learnDetail).font(.callout)
                }

                // 没写的项直接不显示
                if !n.whatToDo.isEmpty { Section2("要做什么") { Body2(n.whatToDo) } }
                if !n.howToDo.isEmpty { Section2("怎么做") { Body2(n.howToDo) } }
                if !n.practice.isEmpty { Section2("练习 / 作业") { Body2(n.practice) } }
                if !n.project.isEmpty { Section2("复刻项目") { Body2(n.project) } }
                if !n.searchPython.isEmpty || !n.searchLogic.isEmpty || !n.passCriteria.isEmpty || !n.extra.isEmpty {
                Section2("其他") {
                    VStack(alignment: .leading, spacing: 6) {
                        if !n.searchPython.isEmpty { CopyList(label: "直接搜什么", terms: n.searchPython) }
                        if !n.searchLogic.isEmpty { CopyList(label: n.logicTitle, terms: n.searchLogic) }
                        if !n.passCriteria.isEmpty {
                            Text("过关标准").font(.subheadline).foregroundStyle(.secondary)
                            Text(n.passCriteria).font(.callout)
                        }
                        if !n.extra.isEmpty { Text(n.extra).font(.callout).foregroundStyle(.secondary) }
                    }
                }
                }
                if !day.needsReview.isEmpty {
                    Section2("待确认") {
                        ForEach(day.needsReview, id: \.self) { Text("· \($0)").font(.subheadline).foregroundStyle(.orange) }
                    }
                }
                Section2("我的备注") {
                    TextEditor(text: store.binding(plan, day.date, \.myNote))
                        .font(.callout)
                        .frame(minHeight: 60)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))   // 输入框：不是装饰，一直显示
                }
            }
            .padding(14)
            .textSelection(.enabled)
        }
        .frame(width: 340, height: 460)
    }
}

struct LeetCard: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    let day: PlanDay

    var body: some View {
        let l = day.leetcode
        VStack(alignment: .leading, spacing: 10) {
            Text("力扣：\(l.title)").font(.headline)
            if !l.difficulty.isEmpty || !l.topic.isEmpty {
                Text([l.difficulty, l.topic.isEmpty ? "" : "对应：\(l.topic)"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !l.note.isEmpty { Section2("怎么做") { Body2(l.note) } }
            CopyList(label: "搜索词", terms: [l.searchTerm])
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .textSelection(.enabled)
    }
}

struct Section2<C: View>: View {
    let title: String
    @ViewBuilder let content: C
    init(_ title: String, @ViewBuilder content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            content
        }
    }
}

struct Body2: View {
    let text: String
    var placeholder = "（待确认）"
    init(_ text: String, placeholder: String = "（待确认）") { self.text = text; self.placeholder = placeholder }
    var body: some View {
        if text.isEmpty {
            Text(placeholder).font(.callout).foregroundStyle(.tertiary)
        } else {
            Text(text).font(.callout)
        }
    }
}

struct CopyList: View {
    let label: String
    let terms: [String]
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            ForEach(terms.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, id: \.self) { t in
                HStack(spacing: 6) {
                    Text(t).font(.callout.monospaced())
                    Spacer(minLength: 4)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(t, forType: .string)
                        copied = t
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copied == t { copied = nil } }
                    } label: {
                        Image(systemName: copied == t ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("复制")
                }
            }
        }
    }
}

// MARK: - 总览

struct OverviewView: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan
    var onOpenWrongBook: () -> Void = {}
    let onOpen: (PlanDay) -> Void

    var body: some View {
        let todayID = store.state(for: plan).day?.id
        let wrong = store.book(plan).wrongLeetcode.count
        ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    CheckinCalendar(plan: plan, onOpen: onOpen)

                    Button(action: onOpenWrongBook) {
                        HStack {
                            Image(systemName: "book.closed")
                            Text("错题本（\(wrong) 道）")
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(8)
                        .contentShape(Rectangle())
                        .widgetCard(Color.primary.opacity(0.04))
                    }
                    .buttonStyle(.plain)

                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(plan.days) { d in
                            Button { onOpen(d) } label: {
                                HStack(spacing: 8) {
                                    Text("Day \(d.day)").font(.subheadline.monospacedDigit()).frame(width: 46, alignment: .leading)
                                    Text(DateUtil.short(d.date)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    Text(d.learnTopic).lineLimit(1)
                                    if !d.needsReview.isEmpty {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).font(.subheadline)
                                    }
                                    Spacer(minLength: 4)
                                    Text(store.isComplete(plan, d) ? "✓" : "○")
                                        .foregroundStyle(store.isComplete(plan, d) ? Color.green : .secondary)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                                .fontWeight(d.id == todayID ? .semibold : .regular)
                            }
                            .buttonStyle(.plain)
                            .id(d.id)
                            Divider()
                        }
                    }
                }
                .padding(16)
        }
    }
}

// MARK: - 菜单动作

enum PlanActions {
    static func openImport() {
        AppDelegate.shared.openWindow(title: "新书：导入计划", size: NSSize(width: 620, height: 560)) { close in
            ImportView(close: close)
        }
    }

    static func openEditor(_ plan: Plan, isNew: Bool = false, warnings: [String] = []) {
        AppDelegate.shared.openWindow(title: isNew ? "检查生成的新书" : "编辑：\(plan.name)",
                                      size: NSSize(width: 760, height: 640)) { close in
            PlanEditor(draft: plan, isNew: isNew, warnings: warnings, close: close)
        }
    }

    static func export(_ plan: Plan) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "\(plan.name)-打勾记录-\(DateUtil.today()).md"
        panel.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            try? PlanStore.shared.exportMarkdown(plan).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 今日休息：今天完成不到 2/5 的直接顺延；已完成 2/5 及以上的先问一句
    /// 设置简称 / 修改简称：“今天要做”里每行前面显示简称，空着就显示“学什么”
    static func askAlias(_ plan: Plan) {
        let a = NSAlert()
        a.messageText = "《\(plan.name)》的简称"
        a.informativeText = "“今天要做”里每行前面显示简称，比如“Py：爬虫入门”。空着就显示“学什么”。"
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        f.stringValue = plan.alias
        f.placeholderString = "比如 Py、雅思写作"
        a.accessoryView = f
        a.addButton(withTitle: "好")
        a.addButton(withTitle: "取消")
        a.window.initialFirstResponder = f
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        PlanStore.shared.setAlias(plan.id, f.stringValue)
    }

    static func rest(_ plans: [Plan]) {
        let store = PlanStore.shared
        let candidates = plans.filter { store.canRest($0) }
        let ask = candidates.filter { store.shouldAskBeforeRest($0) }
        var go = candidates.filter { !store.shouldAskBeforeRest($0) }
        if !ask.isEmpty {
            let a = NSAlert()
            a.messageText = ask.count == 1 ? "《\(ask[0].name)》今天的任务不多了" : "这几本书今天的任务不多了"
            let lines = ask.compactMap { p in store.todayCompletion(p).map { "《\(p.name)》已完成 \($0.done) / \($0.total)" } }
            a.informativeText = lines.joined(separator: "\n") + "\n\n要不要做完再休息？如果还是要顺延，已经打的勾会保留，跟着这一天挪到明天。"
            a.addButton(withTitle: "做完再休息")
            a.addButton(withTitle: "仍要顺延")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertSecondButtonReturn { go += ask }
        }
        // 次数：最后一次先提醒；用完了警告“会中断连续打卡”
        let last = go.filter { store.restLeft($0) == 1 }
        let over = go.filter { store.restLeft($0) <= 0 }
        if !last.isEmpty || !over.isEmpty {
            let a = NSAlert()
            a.alertStyle = over.isEmpty ? .informational : .warning
            a.messageText = over.isEmpty ? "这是最后一次可以顺延的休息" : "休息次数用完了"
            var lines = last.map { "《\($0.name)》：这是最后一次休息（一共 \(store.restAllowance($0)) 次），之后再休息就会中断连续打卡。" }
            lines += over.map { "《\($0.name)》：\(store.restAllowance($0)) 次休息已经用完，这次休息会中断连续打卡。计划照样往后顺延一天。" }
            a.informativeText = lines.joined(separator: "\n\n")
            a.addButton(withTitle: "仍要休息")
            a.addButton(withTitle: "不休息了")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() != .alertFirstButtonReturn {
                let skip = Set((last + over).map(\.id))
                go.removeAll { skip.contains($0.id) }
            }
        }
        for p in go { store.rest(p.id) }
    }

    static func confirmDelete(_ plan: Plan) {
        let a = NSAlert()
        a.messageText = "删除《\(plan.name)》？"
        a.informativeText = "这本书和它的打勾记录、备注都会删掉，不能恢复。只是暂时不学的话，可以用“归档”。"
        a.addButton(withTitle: "删除")
        a.addButton(withTitle: "取消")
        a.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { PlanStore.shared.deletePlan(plan.id) }
    }
}

// 窗口底色（WindowBackground）在 WidgetLook.swift：计划书和便签各一套
