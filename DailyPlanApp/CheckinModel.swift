import Foundation

/// 错题本里的一道题
struct WrongItem: Codable, Hashable {
    var title: String          // 例如 "1. Two Sum 两数之和"
    var day: Int               // 哪一天的题
    var firstDate: String      // 第一次做（点“难 / 错了”）的日期
    var nextReview: String     // 下次重做的日期
}

/// 仅保留最近一次自动移动的起点。改回补做时反向移动日程，保留用户刚刚编辑的内容。
struct AutoShift: Codable {
    var token = UUID()
    var dotHue: Double?    // 旧记录缺少色相时，界面使用固定的蓝色
    let date: String
    let firstID: UUID
    let originalDate: String
    let count: Int

    var summary: String {
        if count > 1 { return "已有 \(count) 天的任务自动顺延" }
        let yesterday = DateUtil.adding(days: -1, to: date)
        let label = originalDate == yesterday ? "昨天" : DateUtil.short(originalDate)
        return "\(label)的任务已自动顺延到今天"
    }
}

/// 一本书的全部进度，progress.json 里按书 id 存：
/// {
///   "<planId>": {
///     "days":          { "2026-11-21": { learn, leetcode, mostImportant, myNote, skipped, redone } },
///     "checkins":      { "2026-11-21": true },        当天按时打卡（算连续）
///     "makeups":       { "2026-11-22": true },        第二天补打的卡（只算累计，不算连续）
///     "hours":         { "2026-11-21": 2.5 },         每次打卡记的学习时长
///     "totalHours":    5.0,
///     "hoursPerDay":   2.5,                           保底版改成 1.5
///     "reviews":       { "2026-11-28": ["day1"] },    哪天要复习哪几个 Day
///     "reviewsDone":   { "2026-11-28": ["day1"] },
///     "wrongLeetcode": { "1": { title, day, firstDate, nextReview } }
///   }
/// }
struct BookProgress: Codable {
    var days: [String: DayProgress] = [:]
    var checkins: [String: Bool] = [:]
    var makeups: [String: Bool] = [:]
    var hours: [String: Double] = [:]
    var totalHours: Double = 0
    var hoursPerDay: Double = 2.5
    var reviews: [String: [String]] = [:]
    var reviewsDone: [String: [String]] = [:]
    var wrongLeetcode: [String: WrongItem] = [:]
    var recurringTasks: [RecurringTask] = []   // 重复任务的规则（每天按规则生成那天的行）
    var restDays: [String] = []                // 点了“今日休息”的日期（那天之后的计划整体顺延一天）
    var overLimitRests: [String] = []          // 其中超出休息次数的日期：照样顺延，但算断签
    var pausedOn: String? = nil                // 暂停这本书的那天（暂停中才有）：计划定格在那天，点“继续学习”才从那天起顺延
    var pausedFrom: String? = nil              // 停在哪天：暂停时还没做完的最早那天（之前有没打卡的就是那天）
    var pauseDays: [String] = []               // 以前暂停过的日子：不算断签
    var autoPostpone = false
    var autoShift: AutoShift?

    init() {}

    enum CodingKeys: String, CodingKey, CaseIterable {
        case days, checkins, makeups, hours, totalHours, hoursPerDay, reviews, reviewsDone, wrongLeetcode, recurringTasks, restDays, overLimitRests, pausedOn, pausedFrom, pauseDays, autoPostpone, autoShift
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let any = try decoder.container(keyedBy: AnyKey.self)
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        if any.allKeys.contains(where: { known.contains($0.stringValue) }) {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            days = try c.decodeIfPresent([String: DayProgress].self, forKey: .days) ?? [:]
            checkins = try c.decodeIfPresent([String: Bool].self, forKey: .checkins) ?? [:]
            makeups = try c.decodeIfPresent([String: Bool].self, forKey: .makeups) ?? [:]
            hours = try c.decodeIfPresent([String: Double].self, forKey: .hours) ?? [:]
            totalHours = try c.decodeIfPresent(Double.self, forKey: .totalHours) ?? 0
            hoursPerDay = try c.decodeIfPresent(Double.self, forKey: .hoursPerDay) ?? 2.5
            reviews = try c.decodeIfPresent([String: [String]].self, forKey: .reviews) ?? [:]
            reviewsDone = try c.decodeIfPresent([String: [String]].self, forKey: .reviewsDone) ?? [:]
            wrongLeetcode = try c.decodeIfPresent([String: WrongItem].self, forKey: .wrongLeetcode) ?? [:]
            recurringTasks = try c.decodeIfPresent([RecurringTask].self, forKey: .recurringTasks) ?? []
            restDays = try c.decodeIfPresent([String].self, forKey: .restDays) ?? []
            overLimitRests = try c.decodeIfPresent([String].self, forKey: .overLimitRests) ?? []
            pausedOn = try c.decodeIfPresent(String.self, forKey: .pausedOn)
            pausedFrom = try c.decodeIfPresent(String.self, forKey: .pausedFrom)
            pauseDays = try c.decodeIfPresent([String].self, forKey: .pauseDays) ?? []
            autoShift = try c.decodeIfPresent(AutoShift.self, forKey: .autoShift)
            autoPostpone = try c.decodeIfPresent(Bool.self, forKey: .autoPostpone) ?? false
        } else {
            // 旧格式：{ "2026-11-21": {...}, ... } 直接按日期存
            for k in any.allKeys where DateUtil.date(k.stringValue) != nil {
                days[k.stringValue] = try any.decode(DayProgress.self, forKey: k)
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(days, forKey: .days)
        try c.encode(checkins, forKey: .checkins)
        try c.encode(makeups, forKey: .makeups)
        try c.encode(hours, forKey: .hours)
        try c.encode(totalHours, forKey: .totalHours)
        try c.encode(hoursPerDay, forKey: .hoursPerDay)
        try c.encode(reviews, forKey: .reviews)
        try c.encode(reviewsDone, forKey: .reviewsDone)
        try c.encode(wrongLeetcode, forKey: .wrongLeetcode)
        try c.encode(recurringTasks, forKey: .recurringTasks)
        try c.encode(restDays, forKey: .restDays)
        try c.encode(overLimitRests, forKey: .overLimitRests)
        try c.encodeIfPresent(pausedOn, forKey: .pausedOn)
        try c.encodeIfPresent(pausedFrom, forKey: .pausedFrom)
        if !pauseDays.isEmpty { try c.encode(pauseDays, forKey: .pauseDays) }
        try c.encodeIfPresent(autoShift, forKey: .autoShift)
        if autoPostpone { try c.encode(autoPostpone, forKey: .autoPostpone) }
    }

    /// 累计打卡天数（按时 + 补打）
    var totalCheckins: Int { Set(checkins.filter(\.value).keys).union(makeups.filter(\.value).keys).count }

    mutating func recomputeHours() {
        totalHours = hours.values.reduce(0, +)
    }
}

/// 今天页底部“要复习”的一条
struct DueReview: Identifiable, Hashable {
    var date: String       // 排在哪天
    var key: String        // "day1"
    var day: PlanDay
    var id: String { date + "|" + key }
}

/// 今天页底部“要重做力扣”的一条
struct DueRedo: Identifiable, Hashable {
    enum Source: Hashable { case wrongBook, planRedo }
    var key: String        // 题号
    var title: String
    var source: Source
    var id: String { key + "|" + (source == .wrongBook ? "w" : "p") }
}
