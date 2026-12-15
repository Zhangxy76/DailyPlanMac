import Foundation
import Network

/// 本机入口：只监听 127.0.0.1，别的电脑连不上；每次请求要带口令。
/// 端口和口令写在 数据文件夹/api.json，MCP 模式（DailyPlan --mcp）读它来转发 AI 的指令。
/// 所有改动都在 App 里执行，界面立刻刷新，也不会和外部程序抢着写文件。
final class LocalAPI {
    static let shared = LocalAPI()

    private var listener: NWListener?
    private let token = UUID().uuidString
    private let queue = DispatchQueue(label: "DailyPlan.LocalAPI")

    static var infoURL: URL { PlanStore.dataDirectory().appendingPathComponent("api.json") }

    func start() {
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.handle(c) }
            l.stateUpdateHandler = { [weak self] state in
                guard let self, case .ready = state, let port = l.port?.rawValue else { return }
                let info: [String: Any] = ["port": Int(port), "token": self.token, "pid": Int(getpid())]
                if let d = try? JSONSerialization.data(withJSONObject: info) {
                    try? d.write(to: Self.infoURL, options: .atomic)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.infoURL.path)
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            NSLog("DailyPlan 本机入口启动失败：\(error)")
        }
    }

    // MARK: - 极简 HTTP：POST /call，头里带 X-Token，正文 {"tool": "...", "args": {...}}

    private func handle(_ c: NWConnection) {
        c.start(queue: queue)
        receive(c, buffer: Data())
    }

    private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let req = Self.parse(buf) {
                self.respond(c, req)
            } else if done || err != nil || buf.count > 4 << 20 {
                c.cancel()
            } else {
                self.receive(c, buffer: buf)
            }
        }
    }

    private struct Request { var headers: [String: String]; var body: Data }

    private static func parse(_ buf: Data) -> Request? {
        guard let sep = buf.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: buf[..<sep.lowerBound], encoding: .utf8) else { return nil }
        var headers: [String: String] = [:]
        for line in head.components(separatedBy: "\r\n").dropFirst() {
            guard let i = line.firstIndex(of: ":") else { continue }
            headers[line[..<i].lowercased()] = line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
        }
        let len = Int(headers["content-length"] ?? "0") ?? 0
        let body = buf[sep.upperBound...]
        guard body.count >= len else { return nil }
        return Request(headers: headers, body: Data(body.prefix(len)))
    }

    private func respond(_ c: NWConnection, _ req: Request) {
        var status = 200
        var result: [String: Any]
        if req.headers["x-token"] != token {
            status = 401; result = ["error": "口令不对"]
        } else if !UserDefaults.standard.bool(forKey: "allowAPI") {
            status = 403; result = ["error": "用户在 DailyPlan 设置里关闭了“允许 AI / 外部程序操控”"]
        } else if let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
                  let tool = obj["tool"] as? String {
            let args = obj["args"] as? [String: Any] ?? [:]
            let r = DispatchQueue.main.sync { AppTools.call(tool, args) }
            result = r.isError ? ["error": r.text] : ["result": r.text]
        } else {
            status = 400; result = ["error": "请求格式不对"]
        }
        let body = (try? JSONSerialization.data(withJSONObject: result)) ?? Data()
        var head = "HTTP/1.1 \(status) OK\r\nContent-Type: application/json; charset=utf-8\r\n"
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
    }
}

// MARK: - 开放给 AI 的动作（不开放删除）

enum AppTools {
    struct Result { var text: String; var isError: Bool }

    /// 给 MCP 的工具清单
    static let schemas: [[String: Any]] = [
        tool("list_books", "列出书架上所有的书：名字、状态、天数、完成情况、连续打卡、今天是第几天。", [:], []),
        tool("get_today", "查今天要做什么：每本在学的书今天的学什么、力扣、临时任务（含是否打勾）、今天最重要的一件事、书的备注、今天要复习/重做的。不填 book 就返回所有在学的书。",
             ["book": str("书名或 id，可只写一部分")], []),
        tool("get_day", "查某本书某一天的完整内容（学什么、要做什么、搜索词、过关标准、力扣、任务、打勾情况）。用 day（第几天）或 date（YYYY-MM-DD），都不填就是今天。",
             ["book": str("书名或 id"), "day": int("第几天，比如 3"), "date": str("日期 YYYY-MM-DD")], ["book"]),
        tool("set_check", "给某一项打勾或取消。item 是 learn（学什么）、leetcode（力扣）或 task（临时任务，要给 task 的 id 或名字）。不填日期就是今天。",
             ["book": str("书名或 id"), "item": ["type": "string", "enum": ["learn", "leetcode", "task"]],
              "task": str("任务的 id 或名字（item=task 时用）"), "done": ["type": "boolean", "description": "true 打勾，false 取消；默认 true"],
              "day": int("第几天"), "date": str("日期 YYYY-MM-DD")], ["book", "item"]),
        tool("add_task", "给某本书加一个任务，默认只在今天。可以设重复：daily 每天、weekly 每周几天（weekdays 用 1=周一…7=周日）、everyNDays 每隔几天、weekdays 工作日、weekends 周末；可设 end_date 结束日期。",
             ["book": str("书名或 id"), "title": str("任务名"), "duration": str("时长，比如 半小时（可不填）"),
              "frequency": ["type": "string", "enum": ["once", "daily", "weekly", "everyNDays", "weekdays", "weekends"]],
              "weekdays": ["type": "array", "items": ["type": "integer"], "description": "frequency=weekly 时用，1=周一…7=周日"],
              "every_n": int("frequency=everyNDays 时用，每隔几天"), "end_date": str("重复到哪天结束 YYYY-MM-DD（可不填）"),
              "date": str("从哪天开始 YYYY-MM-DD，默认今天")], ["book", "title"]),
        tool("set_most_important", "写某本书某天的“今天最重要的一件事”。不填日期就是今天。",
             ["book": str("书名或 id"), "text": str("内容"), "date": str("日期 YYYY-MM-DD")], ["book", "text"]),
        tool("set_book_note", "写书的备注（学习网站、资料、注意事项）。mode=append 加在后面，mode=replace 整个替换；默认 append。",
             ["book": str("书名或 id"), "note": str("备注内容"), "mode": ["type": "string", "enum": ["append", "replace"]]], ["book", "note"]),
        tool("import_book", "导入一本新书：把计划全文给它（推荐格式：开头“书名：…”，每天“Day 1 · YYYY-MM-DD（周X）：学什么”，下面“学什么：/直接搜什么：/背景原理搜什么：/动手做什么：/过关标准：”）。返回生成了几天、哪些地方待确认。",
             ["text": str("计划全文"), "name": str("书名（不填就用文字里的“书名：”）"), "start_date": str("开始日期 YYYY-MM-DD（不填就用文字里的日期）")], ["text"]),
        tool("timer", "计时器：start 开始（要给 minutes）、pause 暂停、resume 继续、stop 结束、status 查看。",
             ["action": ["type": "string", "enum": ["start", "pause", "resume", "stop", "status"]], "minutes": int("分钟数（start 时用）")], ["action"]),
    ]

    private static func tool(_ name: String, _ desc: String, _ props: [String: Any], _ required: [String]) -> [String: Any] {
        ["name": name, "description": desc,
         "inputSchema": ["type": "object", "properties": props, "required": required] as [String: Any]]
    }
    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func int(_ d: String) -> [String: Any] { ["type": "integer", "description": d] }

    // MARK: 执行

    static func call(_ name: String, _ a: [String: Any]) -> Result {
        let store = PlanStore.shared
        store.refreshToday()
        do {
            switch name {
            case "list_books": return ok(store.plans.map { bookSummary($0) })
            case "get_today": return ok(try getToday(a))
            case "get_day": return ok(try getDay(a))
            case "set_check": return ok(try setCheck(a))
            case "add_task": return ok(try addTask(a))
            case "set_most_important":
                let p = try book(a), date = try date(a, p)
                store.binding(p, date, \.mostImportant).wrappedValue = string(a["text"])
                return ok(["ok": true, "book": p.name, "date": date])
            case "set_book_note":
                let p = try book(a)
                let note = string(a["note"])
                let new = (a["mode"] as? String) == "replace" || p.bookNote.isEmpty ? note : p.bookNote + "\n" + note
                store.setBookNote(p.id, new)
                return ok(["ok": true, "book": p.name, "bookNote": new])
            case "import_book": return ok(try importBook(a))
            case "timer": return ok(try timer(a))
            default: throw ToolError("没有这个动作：\(name)")
            }
        } catch let e as ToolError {
            return Result(text: e.message, isError: true)
        } catch {
            return Result(text: "\(error)", isError: true)
        }
    }

    struct ToolError: Error { let message: String; init(_ m: String) { message = m } }

    private static func ok(_ v: Any) -> Result {
        let d = (try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return Result(text: String(data: d, encoding: .utf8) ?? "", isError: false)
    }

    private static func string(_ v: Any?) -> String { (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    /// 按 id、完整名字、名字的一部分找书
    private static func book(_ a: [String: Any]) throws -> Plan {
        let plans = PlanStore.shared.plans
        let q = string(a["book"])
        guard !q.isEmpty else { throw ToolError("要告诉我是哪本书。书架上有：\(plans.map(\.name).joined(separator: "、"))") }
        if let p = plans.first(where: { $0.id.uuidString.caseInsensitiveCompare(q) == .orderedSame || $0.name == q }) { return p }
        let hits = plans.filter { $0.name.localizedCaseInsensitiveContains(q) }
        if hits.count == 1 { return hits[0] }
        if hits.isEmpty { throw ToolError("找不到“\(q)”。书架上有：\(plans.map(\.name).joined(separator: "、"))") }
        throw ToolError("“\(q)”对上了好几本：\(hits.map(\.name).joined(separator: "、"))，说清楚一点")
    }

    /// 日期：date > day > 今天这一天
    private static func date(_ a: [String: Any], _ p: Plan) throws -> String {
        if let d = a["date"] as? String, !d.isEmpty {
            guard DateUtil.date(d) != nil else { throw ToolError("日期格式要是 YYYY-MM-DD：\(d)") }
            return d
        }
        if let n = (a["day"] as? Int) ?? Int(string(a["day"])) {
            guard let d = p.days.first(where: { $0.day == n }) else { throw ToolError("《\(p.name)》没有 Day \(n)（一共 \(p.days.count) 天）") }
            return d.date
        }
        guard let d = PlanStore.shared.state(for: p).day else { throw ToolError("《\(p.name)》里还没有任何一天") }
        return d.date
    }

    private static func bookSummary(_ p: Plan) -> [String: Any] {
        let s = PlanStore.shared
        var r: [String: Any] = ["id": p.id.uuidString, "name": p.name, "status": s.status(p).rawValue,
                                "days": p.days.count, "completedDays": s.completedCount(p),
                                "streak": s.streak(p), "totalCheckins": s.totalCheckins(p),
                                "startDate": p.days.first?.date ?? p.startDate, "endDate": p.endDate]
        if case .active(let d) = s.state(for: p) { r["todayDay"] = d.day }
        if !p.bookNote.isEmpty { r["bookNote"] = p.bookNote }
        return r
    }

    private static func dayInfo(_ p: Plan, _ d: PlanDay, full: Bool) -> [String: Any] {
        let s = PlanStore.shared
        let pr = s.progress(p, d.date)
        var r: [String: Any] = ["day": d.day, "date": d.date, "learn": ["topic": d.learnTopic, "done": pr.learn]]
        if !d.leetcode.isEmpty { r["leetcode"] = ["title": d.leetcode.title, "done": pr.leetcode] }
        let tasks = s.tasks(p, d.date).map { t -> [String: Any] in
            var x: [String: Any] = ["id": t.id, "title": t.title, "done": t.done]
            if !t.duration.isEmpty { x["duration"] = t.duration }
            if let rule = t.rule { x["repeat"] = rule.frequency.summary }
            return x
        }
        if !tasks.isEmpty { r["tasks"] = tasks }
        if !pr.mostImportant.isEmpty { r["mostImportant"] = pr.mostImportant }
        r["complete"] = s.isComplete(p, d)
        if full {
            let n = d.notes
            var notes: [String: Any] = [:]
            if !n.learnDetail.isEmpty { notes["learnDetail"] = n.learnDetail }
            if !n.whatToDo.isEmpty { notes["whatToDo"] = n.whatToDo }
            if !n.howToDo.isEmpty { notes["howToDo"] = n.howToDo }
            if !n.searchPython.isEmpty { notes["search"] = n.searchPython }
            if !n.searchLogic.isEmpty { notes[n.logicTitle] = n.searchLogic }
            if !n.passCriteria.isEmpty { notes["passCriteria"] = n.passCriteria }
            if !n.practice.isEmpty { notes["practice"] = n.practice }
            if !n.project.isEmpty { notes["project"] = n.project }
            if !pr.myNote.isEmpty { notes["myNote"] = pr.myNote }
            r["notes"] = notes
        }
        return r
    }

    private static func getToday(_ a: [String: Any]) throws -> [String: Any] {
        let s = PlanStore.shared
        let books: [Plan] = string(a["book"]).isEmpty ? s.plans.filter { !$0.archived } : [try book(a)]
        var out: [[String: Any]] = []
        for p in books {
            let st = s.state(for: p)
            guard let d = st.day else { continue }
            if string(a["book"]).isEmpty {          // 没指定书：只要“在学中”的
                guard case .active = st else { continue }
            }
            var r = dayInfo(p, d, full: false)
            r["book"] = p.name
            r["streak"] = s.streak(p)
            if !p.bookNote.isEmpty { r["bookNote"] = p.bookNote }
            let reviews = s.dueReviews(p).map { "Day \($0.day.day) \($0.day.learnTopic)" }
            if !reviews.isEmpty { r["reviewToday"] = reviews }
            let redos = s.dueRedos(p, on: d).map(\.title)
            if !redos.isEmpty { r["redoLeetcodeToday"] = redos }
            switch st {
            case .notStarted: r["note"] = "还没开始，这是第一天的内容"
            case .finished: r["note"] = "计划已结束，这是最后一天的内容"
            case .paused: r["note"] = "这本书暂停了，这是停住的那一天"
            default: break
            }
            out.append(r)
        }
        return ["today": s.today, "books": out]
    }

    private static func getDay(_ a: [String: Any]) throws -> [String: Any] {
        let p = try book(a)
        let dt = try date(a, p)
        guard let d = p.days.first(where: { $0.date == dt }) else { throw ToolError("《\(p.name)》在 \(dt) 没有安排") }
        var r = dayInfo(p, d, full: true)
        r["book"] = p.name
        return r
    }

    private static func setCheck(_ a: [String: Any]) throws -> [String: Any] {
        let s = PlanStore.shared
        let p = try book(a)
        let dt = try date(a, p)
        guard let d = p.days.first(where: { $0.date == dt }) else { throw ToolError("《\(p.name)》在 \(dt) 没有安排") }
        let done = (a["done"] as? Bool) ?? true
        switch string(a["item"]) {
        case "learn": s.binding(p, dt, \.learn).wrappedValue = done
        case "leetcode":
            guard !d.leetcode.isEmpty else { throw ToolError("这天没有力扣题") }
            s.binding(p, dt, \.leetcode).wrappedValue = done
        case "task":
            let q = string(a["task"])
            let rows = s.tasks(p, dt)
            guard let row = rows.first(where: { $0.id == q }) ?? rows.first(where: { $0.title == q })
                    ?? rows.first(where: { !q.isEmpty && $0.title.localizedCaseInsensitiveContains(q) }) else {
                throw ToolError("这天没有叫“\(q)”的任务。这天的任务：\(rows.map(\.title).joined(separator: "、"))")
            }
            if row.done != done { s.toggleTask(p, dt, row) }
        default: throw ToolError("item 只能是 learn、leetcode 或 task")
        }
        let fresh = s.plans.first { $0.id == p.id } ?? p
        var r = dayInfo(fresh, d, full: false)
        r["book"] = p.name
        r["checkedIn"] = s.book(fresh).checkins[dt] == true || s.book(fresh).makeups[dt] == true
        r["streak"] = s.streak(fresh)
        return r
    }

    private static func addTask(_ a: [String: Any]) throws -> [String: Any] {
        let s = PlanStore.shared
        let p = try book(a)
        let title = string(a["title"])
        guard !title.isEmpty else { throw ToolError("任务名不能是空的") }
        var f = Frequency()
        let kind = string(a["frequency"])
        if !kind.isEmpty {
            guard let k = Frequency.Kind(rawValue: kind) else { throw ToolError("frequency 只能是 once、daily、weekly、everyNDays、weekdays、weekends") }
            f.type = k
        }
        if f.type == .weekly {
            let w = (a["weekdays"] as? [Any] ?? []).compactMap { ($0 as? Int) ?? Int("\($0)") }.filter { (1...7).contains($0) }
            guard !w.isEmpty else { throw ToolError("每周几天要给 weekdays，比如 [1,3,5] 表示周一三五") }
            f.weekdays = Array(Set(w)).sorted()
        }
        if f.type == .everyNDays { f.everyN = max(2, min(30, (a["every_n"] as? Int) ?? 2)) }
        if f.type != .once, let e = a["end_date"] as? String, !e.isEmpty {
            guard DateUtil.date(e) != nil else { throw ToolError("end_date 格式要是 YYYY-MM-DD") }
            f.endDate = e
        }
        let dt = (a["date"] as? String).flatMap { DateUtil.date($0) != nil ? $0 : nil } ?? s.today
        s.addTask(p, dt, title: title, duration: string(a["duration"]), frequency: f)
        return ["ok": true, "book": p.name, "date": dt, "title": title, "repeat": f.summary]
    }

    private static func importBook(_ a: [String: Any]) throws -> [String: Any] {
        let text = (a["text"] as? String) ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolError("计划全文是空的") }
        let start = (a["start_date"] as? String).flatMap { DateUtil.date($0) != nil ? $0 : nil }
        let name = string(a["name"])
        var r = PlanParser.parse(text, name: name.isEmpty ? "新计划" : name, startDate: start)
        if name.isEmpty, let d = r.detectedName, !d.isEmpty { r.plan.name = d }
        guard !r.plan.days.isEmpty else { throw ToolError("没解析出任何一天，检查一下格式") }
        PlanStore.shared.addPlan(r.plan)
        let review = r.plan.days.filter { !$0.needsReview.isEmpty }
        return ["ok": true, "book": r.plan.name, "days": r.plan.days.count,
                "startDate": r.plan.days.first?.date ?? "", "endDate": r.plan.endDate,
                "warnings": r.warnings,
                "needsReview": review.prefix(10).map { "Day \($0.day)：\($0.needsReview.joined(separator: "；"))" }]
    }

    private static func timer(_ a: [String: Any]) throws -> [String: Any] {
        let t = StudyTimer.shared
        switch string(a["action"]) {
        case "start":
            guard let m = a["minutes"] as? Int, (1...600).contains(m) else { throw ToolError("start 要给 minutes，1 到 600") }
            t.start(minutes: m)
        case "pause": t.pause()
        case "resume": t.resume()
        case "stop": t.stop()
        case "status": break
        default: throw ToolError("action 只能是 start、pause、resume、stop、status")
        }
        return ["running": t.running, "active": t.active, "finished": t.finished,
                "totalMinutes": Int(t.total / 60), "remainingSeconds": Int(t.remaining.rounded())]
    }
}
