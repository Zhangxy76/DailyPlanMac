import Foundation
import SwiftUI

/// 今天对应计划里的哪一天
enum TodayState {
    case notStarted(PlanDay)      // 今天 < 开始日
    case active(PlanDay)          // 正在进行
    case finished(PlanDay)        // 今天 > 结束日
    case rest(PlanDay)            // 今天点了“今日休息”；带的是明天要学的那天
    case paused(PlanDay)          // 这本书暂停了；带的是定格的那天（继续学习时从这天接着学）
    case empty

    var day: PlanDay? {
        switch self {
        case .notStarted(let d), .active(let d), .finished(let d), .rest(let d), .paused(let d): return d
        case .empty: return nil
        }
    }
}

/// 所有本地数据：~/Library/Application Support/DailyPlan/
///   plans.json     所有计划（含导入原文）
///   progress.json  打勾、打卡、复习、错题本，按书 id 分开存（结构见 CheckinModel.swift）
final class PlanStore: ObservableObject {
    static let shared = PlanStore()

    @Published private(set) var plans: [Plan] = []
    @Published var currentPlanID: UUID? { didSet { saveSettings() } }
    @Published private(set) var progress: [String: BookProgress] = [:]
    @Published var today: String = DateUtil.today()

    let dir: URL
    private var plansURL: URL { dir.appendingPathComponent("plans.json") }
    private var progressURL: URL { dir.appendingPathComponent("progress.json") }

    /// 数据文件夹（MCP 模式也用它找 api.json，所以单独拿出来）
    static func dataDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var d = base.appendingPathComponent("DailyPlan", isDirectory: true)
        #if DEBUG
        // 测试用：-dataDir /some/path，不碰真实数据
        if let o = UserDefaults.standard.string(forKey: "dataDir") { d = URL(fileURLWithPath: o, isDirectory: true) }
        #endif
        return d
    }

    private init() {
        dir = Self.dataDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    // MARK: - 读写

    private func load() {
        let dec = JSONDecoder()
        if let data = try? Data(contentsOf: plansURL), let p = try? dec.decode([Plan].self, from: data) {
            plans = p
        }
        if let data = try? Data(contentsOf: progressURL),
           let p = try? dec.decode([String: BookProgress].self, from: data) {
            progress = p
        }
        // 旧版本导入的书没记第二个搜索词的标签：按导入原文补上，原来叫“计算机逻辑搜什么”的继续这么叫
        for i in plans.indices {
            let label = plans[i].rawText.contains("计算机逻辑搜什么") ? "计算机逻辑搜什么"
                : plans[i].rawText.contains("背景原理搜什么") ? "背景原理搜什么" : nil
            guard let label else { continue }
            for j in plans[i].days.indices where plans[i].days[j].notes.logicLabel == nil
                && !plans[i].days[j].notes.searchLogic.isEmpty {
                plans[i].days[j].notes.logicLabel = label
            }
        }
        if let s = UserDefaults.standard.string(forKey: "currentPlanID"), let id = UUID(uuidString: s),
           plans.contains(where: { $0.id == id }) {
            currentPlanID = id
        } else {
            currentPlanID = plans.first?.id
        }
        syncAllToday()
    }


    private var saveProgressWorkItem: DispatchWorkItem?

    private func savePlans() { write(plans, to: plansURL) }
    private func saveProgress() {
        saveProgressWorkItem?.cancel()
        saveProgressWorkItem = nil
        write(progress, to: progressURL)
    }

    private func scheduleSaveProgress() {
        saveProgressWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveProgress()
        }
        saveProgressWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    func flushProgress() {
        guard saveProgressWorkItem != nil else { return }
        saveProgress()
    }
    private func saveSettings() { UserDefaults.standard.set(currentPlanID?.uuidString, forKey: "currentPlanID") }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? enc.encode(value) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: - 计划

    var currentPlan: Plan? { plans.first { $0.id == currentPlanID } ?? plans.first }

    func addPlan(_ plan: Plan) {
        plans.append(plan)
        if autoPostponeDefault { mutate(plan) { $0.autoPostpone = true } }
        currentPlanID = plan.id
        savePlans()
    }

    func updatePlan(_ plan: Plan) {
        guard let i = plans.firstIndex(where: { $0.id == plan.id }) else { addPlan(plan); return }
        let old = plans[i]
        if book(old).autoShift != nil, old.archived != plan.archived ||
            !old.days.elementsEqual(plan.days, by: { $0.id == $1.id && $0.date == $1.date }) {
            dismissShift(plan.id)
        }
        plans[i] = plan
        savePlans()
        moveDayProgress(from: old, to: plan)
    }

    /// 某一天的日期改了：那天的打勾、备注、今天最重要的一件事、临时任务跟着搬到新日期。
    /// （打卡、补打、复习安排是按真实日历记的历史，不动）
    private func moveDayProgress(from old: Plan, to new: Plan) {
        let oldDate = Dictionary(old.days.map { ($0.id, $0.date) }, uniquingKeysWith: { a, _ in a })
        let moves: [(from: String, to: String)] = new.days.compactMap { d in
            guard let o = oldDate[d.id], o != d.date else { return nil }
            return (o, d.date)
        }
        guard !moves.isEmpty, progress[new.id.uuidString] != nil else { return }
        mutate(new) { b in
            // 先全部取出来再放回去，避免挪动时互相覆盖（比如整体往后挪 2 天）
            let saved = moves.map { b.days.removeValue(forKey: $0.from) }
            for (k, m) in moves.enumerated() {
                guard let p = saved[k] else { continue }
                if b.days[m.to] == nil { b.days[m.to] = p } else { b.days[m.from] = p }   // 新日期上已经有别的记录就不覆盖
            }
        }
    }

    func deletePlan(_ id: UUID) {
        plans.removeAll { $0.id == id }
        progress[id.uuidString] = nil
        if currentPlanID == id { currentPlanID = plans.first?.id }
        savePlans(); saveProgress()
    }

    /// 恢复到导入时的版本：把导入原文重新解析一遍，计划 id / 名字不变，打勾记录保留
    func importedVersion(of plan: Plan) -> Plan {
        var fresh = PlanParser.parse(plan.rawText, name: plan.name, startDate: plan.importStartDate).plan
        fresh.id = plan.id
        fresh.bookNote = plan.bookNote      // 书的备注是自己写的，恢复导入版本时保留
        return fresh
    }

    func setBookNote(_ id: UUID, _ note: String) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].bookNote = note
        savePlans()
    }

    func setAlias(_ id: UUID, _ alias: String) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        savePlans()
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].archived = archived
        savePlans()
    }

    // MARK: - 书架

    enum BookStatus: String { case notStarted = "待开始", studying = "在学中", finished = "已完成", ended = "已结束", archived = "已归档", paused = "已暂停" }

    func status(_ plan: Plan) -> BookStatus {
        if plan.archived { return .archived }
        if !plan.days.isEmpty && completedCount(plan) == plan.days.count { return .finished }
        switch state(for: plan) {
        case .paused: return .paused
        case .notStarted, .empty: return .notStarted
        case .active, .rest: return .studying
        case .finished: return .ended     // 日期过了但没全部打完勾
        }
    }

    /// 上次学到哪天：最后一个有打勾 / 写过东西的那天
    func lastStudied(_ plan: Plan) -> PlanDay? {
        let p = book(plan).days
        return plan.days.last { d in
            guard let x = p[d.date] else { return false }
            return x.learn || x.leetcode || !x.mostImportant.isEmpty || !x.myNote.isEmpty
        }
    }

    // MARK: - 今天

    func refreshToday() {
        let t = DateUtil.today()
        if t != today {
            NoteTextView.flushAll()
            flushProgress()
            today = t
            syncAllToday()
        }
        autoPostponeAll()
        ReviewNotifier.notifyIfNeeded(self)
    }

    func state(for plan: Plan?) -> TodayState {
        guard let plan, let first = plan.days.first, let last = plan.days.last else { return .empty }
        if let d = pausedDay(plan) { return .paused(d) }
        // 第一天休息也会把开学日挪到明天，先识别休息，保留取消入口。
        if book(plan).restDays.contains(today), let next = plan.days.first(where: { $0.date > today }) { return .rest(next) }
        if today < first.date { return .notStarted(first) }
        if today > last.date { return .finished(last) }
        if let d = plan.days.first(where: { $0.date == today }) { return .active(d) }
        // 日期中间有空档（用户改过日期）：显示今天之前最近的一天
        let prev = plan.days.last(where: { $0.date < today }) ?? first
        return .active(prev)
    }

    func dayAfter(_ day: PlanDay, in plan: Plan) -> PlanDay? {
        guard let i = plan.days.firstIndex(where: { $0.id == day.id }), i + 1 < plan.days.count else { return nil }
        return plan.days[i + 1]
    }

    func dayBefore(_ day: PlanDay, in plan: Plan) -> PlanDay? {
        guard let i = plan.days.firstIndex(where: { $0.id == day.id }), i > 0 else { return nil }
        return plan.days[i - 1]
    }

    // MARK: - 打勾

    func book(_ plan: Plan) -> BookProgress { progress[plan.id.uuidString] ?? BookProgress() }

    func mutate(_ plan: Plan, saveImmediately: Bool = true, _ f: (inout BookProgress) -> Void) {
        var b = book(plan)
        f(&b)
        progress[plan.id.uuidString] = b
        if saveImmediately {
            saveProgress()
        } else {
            scheduleSaveProgress()
        }
    }

    func progress(_ plan: Plan, _ date: String) -> DayProgress {
        book(plan).days[date] ?? DayProgress()
    }

    func setProgress(_ plan: Plan, _ date: String, _ p: DayProgress, saveImmediately: Bool = true) {
        mutate(plan, saveImmediately: saveImmediately) { $0.days[date] = p }
        if saveImmediately { syncCheckin(plan, date) }
    }

    func binding<T>(_ plan: Plan, _ date: String, _ kp: WritableKeyPath<DayProgress, T>, debounced: Bool = false) -> Binding<T> {
        Binding(
            get: { self.progress(plan, date)[keyPath: kp] },
            set: { v in
                var p = self.progress(plan, date)
                p[keyPath: kp] = v
                self.setProgress(plan, date, p, saveImmediately: !debounced)
            })
    }

    /// 当天都打勾 = 完成（没有力扣的那天只看“学什么”）
    func isComplete(_ plan: Plan, _ day: PlanDay) -> Bool {
        let p = progress(plan, day.date)
        return p.learn && (day.leetcode.isEmpty || p.leetcode)
    }

    func completedCount(_ plan: Plan) -> Int {
        plan.days.filter { isComplete(plan, $0) }.count
    }

    // MARK: - 今日休息

    func isResting(_ plan: Plan) -> Bool { book(plan).restDays.contains(today) }

    /// 每本书能休息几次：天数的 1/10（30 天 → 3 次），至少 1 次
    func restAllowance(_ plan: Plan) -> Int { max(1, plan.days.count / 10) }
    func restUsed(_ plan: Plan) -> Int { book(plan).restDays.count }
    func restLeft(_ plan: Plan) -> Int { restAllowance(plan) - restUsed(plan) }
    /// 今天的休息是不是超出了次数（照样顺延，但算断签）
    func isOverLimitRest(_ plan: Plan) -> Bool { book(plan).overLimitRests.contains(today) }

    /// 今天这本书的完成情况（学什么 + 力扣 + 今天的任务）；今天没安排就是 nil
    func todayCompletion(_ plan: Plan) -> (done: Int, total: Int)? {
        guard case .active(let d) = state(for: plan), d.date == today else { return nil }
        let p = progress(plan, today), ts = tasks(plan, today)
        let total = 1 + (d.leetcode.isEmpty ? 0 : 1) + ts.count
        let done = (p.learn ? 1 : 0) + (!d.leetcode.isEmpty && p.leetcode ? 1 : 0) + ts.filter(\.done).count
        return (done, total)
    }

    /// 今天已经完成 2/5 及以上 → 休息前先问一句；不到 2/5 直接顺延
    static let askBeforeRestRatio = (num: 2, den: 5)

    func shouldAskBeforeRest(_ plan: Plan) -> Bool {
        guard let c = todayCompletion(plan), c.done > 0 else { return false }
        return c.done * Self.askBeforeRestRatio.den >= c.total * Self.askBeforeRestRatio.num
    }

    /// 能不能休息：今天正好排了这本书的一天，而且还没休息
    func canRest(_ plan: Plan) -> Bool {
        guard !isResting(plan), case .active(let d) = state(for: plan) else { return false }
        return d.date == today
    }

    /// 今日休息：今天这一天和后面每一天都往后挪一天；那天的打勾、备注、任务跟着挪；休息日不算断签
    @discardableResult
    func rest(_ planID: UUID) -> Bool {
        guard let p = plans.first(where: { $0.id == planID }), canRest(p),
              case .active(let d) = state(for: p) else { return false }
        var np = p
        guard np.changeDate(of: d.id, to: DateUtil.adding(days: 1, to: today), shiftFollowing: true) else { return false }
        updatePlan(np)
        let t = today
        let over = restLeft(p) <= 0
        mutate(np) { b in
            if !b.restDays.contains(t) { b.restDays.append(t) }
            if over, !b.overLimitRests.contains(t) { b.overLimitRests.append(t) }
            // 这一天挪到明天了，今天的打卡撤掉（到了明天做完会重新算）
            b.checkins[t] = nil; b.makeups[t] = nil; b.hours[t] = nil
            b.recomputeHours()
        }
        return true
    }

    /// 取消休息：从明天起的每一天挪回来一天，恢复原计划
    @discardableResult
    func cancelRest(_ planID: UUID) -> Bool {
        guard let p = plans.first(where: { $0.id == planID }), isResting(p),
              let next = p.days.first(where: { $0.date > today }) else { return false }
        var np = p
        guard np.changeDate(of: next.id, to: today, shiftFollowing: true) else { return false }
        updatePlan(np)
        let t = today
        mutate(np) { b in
            b.restDays.removeAll { $0 == t }          // 次数还回去
            b.overLimitRests.removeAll { $0 == t }
        }
        syncCheckin(np, t)      // 挪回来的这天如果已经都打勾了，恢复今天的打卡
        return true
    }

    // MARK: - 暂停这本书

    func isPaused(_ plan: Plan) -> Bool { book(plan).pausedOn != nil }

    /// 暂停中定格的那天：暂停时还没做完的最早那天起，第一个没做完的（都做完了就是最后一天）
    func pausedDay(_ plan: Plan) -> PlanDay? {
        let b = book(plan)
        guard let on = b.pausedOn, !plan.days.isEmpty else { return nil }
        let from = b.pausedFrom ?? on
        return plan.days.first { $0.date >= from && !isComplete(plan, $0) } ?? plan.days.last
    }

    /// 暂停：计划定格在今天，不再往下走；暂停期间不问没打卡、不自动顺延、不算断签
    func pause(_ planID: UUID) {
        guard let p = plans.first(where: { $0.id == planID }), !isPaused(p) else { return }
        let t = today
        let from = missedDays(p).first?.date ?? t       // 之前有没打卡的：停在最早没做的那天
        mutate(p) { $0.pausedOn = t; $0.pausedFrom = from }
    }

    /// 继续学习：定格的那天挪到今天，后面每一天跟着往后挪；暂停的这些天不算断签
    @discardableResult
    func resume(_ planID: UUID) -> Bool {
        guard let p = plans.first(where: { $0.id == planID }), let on = book(p).pausedOn else { return false }
        let target = pausedDay(p)
        var np = p
        if let target, target.date < today, !isComplete(p, target) {
            guard np.changeDate(of: target.id, to: today, shiftFollowing: true) else { return false }
            updatePlan(np)
        }
        let t = today
        mutate(np) { b in
            var d = on
            while d < t {
                if b.checkins[d] != true, !b.pauseDays.contains(d) { b.pauseDays.append(d) }
                d = DateUtil.adding(days: 1, to: d)
            }
            b.pausedOn = nil
            b.pausedFrom = nil
        }
        syncCheckin(np, t)
        return true
    }

    /// 这天是暂停着的（正在暂停，或以前暂停过）：不算断签
    private func isPauseDay(_ b: BookProgress, _ d: String) -> Bool {
        if let on = b.pausedOn, d >= on { return true }
        return b.pauseDays.contains(d)
    }

    // MARK: - 自动顺延

    var autoPostponeDefault: Bool {
        UserDefaults.standard.bool(forKey: "autoPostponeDefault")
    }

    func setAutoPostponeForAll(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "autoPostponeDefault")
        var updated = progress
        for p in plans where book(p).autoPostpone != on {
            updated[p.id.uuidString, default: BookProgress()].autoPostpone = on
        }
        progress = updated
        saveProgress()
        if on {
            autoPostponeAll()
        }
    }

    func setAutoPostpone(_ planID: UUID, _ on: Bool) {
        guard let p = plans.first(where: { $0.id == planID }) else { return }
        mutate(p) { $0.autoPostpone = on }
        if on {
            autoPostponeAll()
        }
    }

    func autoPostponeAll() {
        for p in plans {
            if let shift = book(p).autoShift, shift.date != today { dismissShift(p.id) }
            guard !p.archived, book(p).autoPostpone, !isPaused(p) else { continue }
            _ = postpone(p, automatic: true)
        }
    }

    func pendingShift(_ plan: Plan) -> AutoShift? {
        guard let shift = book(plan).autoShift, shift.date == today,
              !plan.archived, !isPaused(plan) else { return nil }
        return shift
    }

    func dismissShift(_ id: UUID, token: UUID? = nil) {
        guard let p = plans.first(where: { $0.id == id }),
              let shift = book(p).autoShift, token == nil || token == shift.token else { return }
        mutate(p) { $0.autoShift = nil }
    }

    // 只撤回当天这一次顺延。用当天最新的计划和进度，避免覆盖顺延后新增的勾选和备注。
    @discardableResult
    func convertShiftToCarry(_ id: UUID, token: UUID) -> Bool {
        guard today == DateUtil.today(), let original = plans.first(where: { $0.id == id }),
              let shift = pendingShift(original), shift.token == token,
              original.days.contains(where: { $0.id == shift.firstID && $0.date == today }) else { return false }
        var p = original
        guard p.changeDate(of: shift.firstID, to: shift.originalDate, shiftFollowing: true),
              let start = p.days.firstIndex(where: { $0.id == shift.firstID }) else { return false }
        let missed = p.days[start...].prefix { $0.date < today }
        guard missed.count == shift.count else { return false }
        // 用户在顺延后手动补写了原日期的记录时，避免把两份记录挤到同一天。
        let movedDates = Set(p.days[start...].map(\.date))
        let shiftedDates = Set(original.days.map(\.date))
        guard movedDates.subtracting(shiftedDates).allSatisfy({ book(p).days[$0] == nil }) else { return false }
        updatePlan(p)
        let t = today
        mutate(p) { b in
            for day in missed { b.days[day.date, default: DayProgress()].carriedTo = t }
            b.checkins[t] = nil
            b.hours[t] = nil
            b.recomputeHours()
        }
        for day in missed where isComplete(p, day) { syncCheckin(p, day.date) }
        syncCheckin(p, t)
        return true
    }

    // MARK: - 没打卡的那天：顺延 / 加到今天

    /// 今天这一天之前、连着没完成的几天（按日期从早到晚）。
    /// 从今天往前数，碰到做完的、选过“跳过”或“加到今天”的就停。今天不是正常学习日（休息、空档）就不问。
    /// 计划的日期已经全过了、最后几天还没做：这几天也算没打卡（不然很久没学就再也接不上了）
    func missedDays(_ plan: Plan) -> [PlanDay] {
        var out: [PlanDay] = []
        var cur: PlanDay
        switch state(for: plan) {
        case .active(let d) where d.date == today:
            cur = d
        case .finished(let last) where !isComplete(plan, last):
            let p = progress(plan, last.date)
            if p.skipped || !p.carriedTo.isEmpty { return [] }
            out = [last]
            cur = last
        default:
            return []
        }
        while let y = dayBefore(cur, in: plan), y.date < today, !isComplete(plan, y) {
            let p = progress(plan, y.date)
            if p.skipped || !p.carriedTo.isEmpty { break }
            out.insert(y, at: 0)
            cur = y
        }
        return out
    }

    /// 顺延：最早没做完的那天挪到今天，后面每一天跟着往后挪；已经打的勾跟着走。没打卡照样算断签
    @discardableResult
    func postponeMissed(_ planID: UUID) -> Bool {
        guard let p = plans.first(where: { $0.id == planID }) else { return false }
        return postpone(p, automatic: false) != nil
    }

    private func postpone(_ p: Plan, automatic: Bool) -> AutoShift? {
        let missed = missedDays(p)
        guard let first = missed.first else { return nil }
        var np = p
        guard np.changeDate(of: first.id, to: today, shiftFollowing: true) else { return nil }
        var shift = AutoShift(date: today, firstID: first.id, originalDate: first.date, count: missed.count)
        updatePlan(np)
        let t = today
        // 今天原来那天（可能已经打了卡）挪到明天了：今天的打卡按挪过来的这天重新算
        if let d = np.days.first(where: { $0.date == t }), !isComplete(np, d) {
            mutate(np) { b in
                b.checkins[t] = nil; b.hours[t] = nil
                b.recomputeHours()
            }
        }
        syncCheckin(np, t)
        if automatic {
            shift.dotHue = Double.random(in: 0..<1)
            mutate(np) { $0.autoShift = shift }
        }
        return shift
    }

    /// 加到今天：计划不动，这几天没做完的事显示在今天，做完算补打卡
    func carryMissedToToday(_ planID: UUID) {
        guard let p = plans.first(where: { $0.id == planID }) else { return }
        let t = today
        let ms = missedDays(p)
        guard !ms.isEmpty else { return }
        mutate(p) { b in
            for d in ms { b.days[d.date, default: DayProgress()].carriedTo = t }
        }
    }

    /// 今天要一起做的“补”的那几天：今天加进来的（做完了也留着显示到今天结束），以前加进来还没做完的
    func carriedDays(_ plan: Plan) -> [PlanDay] {
        plan.days.filter { d in
            guard d.date < today else { return false }
            let c = progress(plan, d.date).carriedTo
            guard !c.isEmpty else { return false }
            return c == today || !isComplete(plan, d)
        }
    }

    /// 不管它：保持原样（算没打卡，以后还能在总览里补）
    func dismissMissed(_ planID: UUID) {
        guard let p = plans.first(where: { $0.id == planID }) else { return }
        let ms = missedDays(p)
        mutate(p) { b in
            for d in ms { b.days[d.date, default: DayProgress()].skipped = true }
        }
    }

    // MARK: - 打卡

    /// 打勾变了之后同步打卡：
    /// - 当天（23:59 前）完成 → 按时打卡，算连续
    /// - 过了那天才完成（补）→ 补打，只算累计
    /// - 还没到的那天提前打勾 → 先不打卡，到那天打开 App 时自动记为当天打卡
    /// - 取消打勾 → 撤掉这天的打卡和还没做的复习
    func syncCheckin(_ plan: Plan, _ date: String) {
        guard let day = plan.days.first(where: { $0.date == date }) else { return }
        let complete = isComplete(plan, day)
        let key = "day\(day.day)"
        mutate(plan) { b in
            let had = b.checkins[date] == true || b.makeups[date] == true
            if complete {
                guard !had else { return }
                if date == today { b.checkins[date] = true }
                else if date < today { b.makeups[date] = true }
                else { return }
                b.hours[date] = b.hoursPerDay
                // 完成当天起，第 7 天、第 14 天各复习一次
                for n in [7, 14] {
                    let r = DateUtil.adding(days: n, to: today)
                    if !(b.reviews[r] ?? []).contains(key) { b.reviews[r, default: []].append(key) }
                }
            } else {
                guard had else { return }
                b.checkins[date] = nil
                b.makeups[date] = nil
                b.hours[date] = nil
                for (r, keys) in b.reviews {
                    let done = b.reviewsDone[r] ?? []
                    if keys.contains(key) && !done.contains(key) {
                        b.reviews[r] = keys.filter { $0 != key }
                        if b.reviews[r]?.isEmpty == true { b.reviews[r] = nil }
                    }
                }
            }
            b.recomputeHours()
        }
    }

    /// 打开 App / 过零点时：今天这天如果提前就打完勾了，补记成今天的打卡
    func syncAllToday() {
        for p in plans { syncCheckin(p, today) }
    }

    /// 连续打卡：按自然日往回数，只算按时打卡；今天还没打就从昨天数起
    /// 休息日不算断：往回数时跳过休息日（也不 +1）
    func streak(_ plan: Plan) -> Int {
        let b = book(plan), c = b.checkins, restSet = Set(b.restDays).subtracting(b.overLimitRests)   // 超出次数的休息算断
        func rest(_ d: String) -> Bool { restSet.contains(d) || isPauseDay(b, d) }   // 暂停的日子也不算断
        var d = (c[today] == true || rest(today)) ? today : DateUtil.adding(days: -1, to: today)
        var n = 0
        let floor = DateUtil.adding(days: -4000, to: today)
        while d > floor {
            if c[d] == true { n += 1 } else if !rest(d) { break }
            d = DateUtil.adding(days: -1, to: d)
        }
        return n
    }

    func totalCheckins(_ plan: Plan) -> Int { book(plan).totalCheckins }
    func totalHours(_ plan: Plan) -> Double { book(plan).totalHours }

    /// 昨天是这本书里的一天，但没有按时打卡
    func missedYesterday(_ plan: Plan) -> Bool {
        let y = DateUtil.adding(days: -1, to: today)
        let b = book(plan)
        if isPauseDay(b, y) { return false }                                // 暂停着：不算没打卡
        if b.overLimitRests.contains(y) { return b.checkins[y] != true }     // 超出次数的休息：算没打卡
        guard plan.days.contains(where: { $0.date == y }), !b.restDays.contains(y) else { return false }
        return book(plan).checkins[y] != true
    }

    enum CheckinMark { case checked, madeUp, missed, today, future }

    func mark(_ plan: Plan, _ day: PlanDay) -> CheckinMark {
        let b = book(plan)
        if b.checkins[day.date] == true { return .checked }
        if b.makeups[day.date] == true { return .madeUp }
        if day.date == today { return .today }
        return day.date < today ? .missed : .future
    }

    func setHoursPerDay(_ plan: Plan, _ h: Double) { mutate(plan) { $0.hoursPerDay = h } }

    // MARK: - 复习（第 7、14 天）

    func dueReviews(_ plan: Plan) -> [DueReview] {
        let b = book(plan)
        var seen = Set<String>()
        var out: [DueReview] = []
        for date in b.reviews.keys.sorted() where date <= today {
            let done = b.reviewsDone[date] ?? []
            for key in b.reviews[date] ?? [] where !done.contains(key) && !seen.contains(key) {
                guard let n = Int(key.dropFirst(3)), let day = plan.days.first(where: { $0.day == n }) else { continue }
                seen.insert(key)
                out.append(DueReview(date: date, key: key, day: day))
            }
        }
        return out.sorted { ($0.date, $0.day.day) < ($1.date, $1.day.day) }
    }

    /// 复习完了：这一条以及更早欠着的同一个 Day 都算做完
    func markReviewed(_ plan: Plan, _ r: DueReview) {
        mutate(plan) { b in
            for (date, keys) in b.reviews where date <= today && keys.contains(r.key) {
                if !(b.reviewsDone[date] ?? []).contains(r.key) { b.reviewsDone[date, default: []].append(r.key) }
            }
        }
    }

    // MARK: - 错题本（3 天后重做）

    static func leetKey(_ l: LeetCode) -> String { l.number ?? l.title }

    func wrongList(_ plan: Plan) -> [(key: String, item: WrongItem)] {
        book(plan).wrongLeetcode.map { ($0.key, $0.value) }.sorted { $0.item.firstDate < $1.item.firstDate }
    }

    func isWrong(_ plan: Plan, _ day: PlanDay) -> Bool {
        book(plan).wrongLeetcode[Self.leetKey(day.leetcode)] != nil
    }

    func addWrong(_ plan: Plan, _ day: PlanDay) {
        let key = Self.leetKey(day.leetcode)
        mutate(plan) { b in
            guard b.wrongLeetcode[key] == nil else { return }
            b.wrongLeetcode[key] = WrongItem(title: day.leetcode.title, day: day.day,
                                             firstDate: today, nextReview: DateUtil.adding(days: 3, to: today))
        }
    }

    func removeWrong(_ plan: Plan, _ key: String) { mutate(plan) { $0.wrongLeetcode[key] = nil } }

    func redoFailed(_ plan: Plan, _ key: String) {
        mutate(plan) { $0.wrongLeetcode[key]?.nextReview = DateUtil.adding(days: 3, to: today) }
    }

    /// 今天要重做的力扣：错题本里到期的 + 当天计划里写了“重做”的题（如 Day 30 的 1 / 20 / 704）
    func dueRedos(_ plan: Plan, on day: PlanDay?) -> [DueRedo] {
        let b = book(plan)
        var out: [DueRedo] = b.wrongLeetcode
            .filter { $0.value.nextReview <= today }
            .sorted { $0.value.nextReview < $1.value.nextReview }
            .map { DueRedo(key: $0.key, title: $0.value.title, source: .wrongBook) }
        if let day, day.leetcode.title.contains("重做") {
            let done = progress(plan, day.date).redone
            let nums = day.leetcode.title.split(whereSeparator: { !($0.isASCII && $0.isNumber) }).map(String.init)
            for n in nums where !done.contains(n) && !out.contains(where: { $0.key == n }) {
                let title = plan.days.first(where: { $0.leetcode.number == n && !$0.leetcode.title.contains("重做") })?
                    .leetcode.title ?? "第 \(n) 题"
                out.append(DueRedo(key: n, title: title, source: .planRedo))
            }
        }
        return out
    }

    /// 重做做出来了：从错题本移出；如果是当天计划里要重做的题，记在这天
    func redoPassed(_ plan: Plan, _ r: DueRedo, on day: PlanDay?) {
        mutate(plan) { $0.wrongLeetcode[r.key] = nil }
        if let day, day.leetcode.title.contains("重做") {
            var p = progress(plan, day.date)
            if !p.redone.contains(r.key) { p.redone.append(r.key) }
            mutate(plan) { $0.days[day.date] = p }
        }
    }

    // MARK: - 导出

    func exportMarkdown(_ plan: Plan) -> String {
        var s = "# \(plan.name) · 打勾记录\n\n"
        s += "导出时间：\(DateUtil.today())　已完成 \(completedCount(plan)) / \(plan.days.count) 天\n\n"
        s += "连续打卡 \(streak(plan)) 天 · 累计打卡 \(totalCheckins(plan)) 天 · 累计学习 \(String(format: "%g", totalHours(plan))) 小时 · 错题本 \(book(plan).wrongLeetcode.count) 道\n\n"
        s += "| Day | 日期 | 学什么 | 学 | 力扣 | 力 | 今天最重要的一件事 |\n|---|---|---|---|---|---|---|\n"
        for d in plan.days {
            let p = progress(plan, d.date)
            func cell(_ t: String) -> String { t.replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "\n", with: " ") }
            s += "| \(d.day) | \(DateUtil.short(d.date)) | \(cell(d.learnTopic)) | \(p.learn ? "✓" : "○") | \(cell(d.leetcode.title)) | \(d.leetcode.isEmpty ? "-" : (p.leetcode ? "✓" : "○")) | \(cell(p.mostImportant)) |\n"
        }
        let notes = plan.days.compactMap { d -> String? in
            let n = progress(plan, d.date).myNote.trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? nil : "### Day \(d.day) · \(DateUtil.short(d.date))\n\n\(n)\n"
        }
        if !notes.isEmpty { s += "\n## 自己写的备注\n\n" + notes.joined(separator: "\n") }
        return s
    }
}
