import Foundation
import Combine

/// 便签的内容存在哪：编辑器只管按 key 读写
protocol NoteBacking {
    func note(_ key: String) -> String
    func set(_ key: String, _ text: String)
    var version: Int { get }
}

/// 便签：只有一张，不分天，不会被清掉，存在 regularnote.json  { "text": "..." }
final class RegularNoteStore: ObservableObject, NoteBacking {
    static let shared = RegularNoteStore()
    static let key = "regular"
    private struct FileData: Codable { var text = "" }

    @Published private(set) var text = ""
    let version = 0
    private var url: URL { PlanStore.dataDirectory().appendingPathComponent("regularnote.json") }

    private init() {
        if let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(FileData.self, from: data) { text = f.text }
    }

    func note(_ key: String) -> String { text }

    func set(_ key: String, _ newText: String) {
        guard newText != text else { return }
        text = newText
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(FileData(text: newText)) { try? data.write(to: url, options: .atomic) }
    }
}

/// Today：每天一张，只留今天和前一天（前一天的等问完“要继续吗”就删掉），存在 dailynotes.json
///   { "notes": { "2026-12-08": "- [ ] 买菜\n# 想法\n- 早点睡" }, "asked": ["2026-12-08"] }
/// 内容用 GitHub 一样的写法（Markdown）存：
///   - [ ] 待办     - [x] 做完的待办     - 圆点     1. 编号     # 标题     其他就是正文
final class DailyNoteStore: ObservableObject, NoteBacking {
    static let shared = DailyNoteStore()

    private struct FileData: Codable {
        var notes: [String: String] = [:]
        var asked: [String] = []          // 这些日期已经问过“昨天没完成的要继续吗”
    }

    @Published private(set) var notes: [String: String] = [:]
    @Published private(set) var asked: Set<String> = []
    /// 不是在编辑器里打字、而是别处改了便签（比如“带到今天”）时 +1，编辑器看到就重新载入
    @Published private(set) var version = 0

    private var url: URL { PlanStore.dataDirectory().appendingPathComponent("dailynotes.json") }

    private init() {
        if let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(FileData.self, from: data) {
            notes = f.notes
            asked = Set(f.asked)
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let f = FileData(notes: notes, asked: asked.sorted())
        if let data = try? enc.encode(f) { try? data.write(to: url, options: .atomic) }
    }

    func note(_ date: String) -> String { notes[date] ?? "" }

    func set(_ date: String, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        guard notes[date] != t else { return }
        notes[date] = t
        save()
    }

    /// 写过东西的日期（从新到旧）
    var datesWithNotes: [String] { notes.keys.sorted(by: >) }

    // MARK: - 第二天询问：上一张便签里没打勾的待办

    /// 今天之前最近一张便签里还没打勾的待办；今天已经问过就不再问
    func pendingCarryOver(today: String) -> (date: String, items: [String])? {
        guard !asked.contains(today),
              let prev = notes.keys.filter({ $0 < today }).max() else { return nil }
        let items = NoteFormat.openTodos(in: note(prev))
        return items.isEmpty ? nil : (prev, items)
    }

    /// 继续：选中的几条带到今天（加在今天便签的最后，还是待办）；不管了：什么都不带。
    /// 两种都把以前的便签删掉，今天不再问
    func carryOver(_ items: [String], to today: String) {
        if !items.isEmpty {
            var t = note(today)
            if !t.isEmpty && !t.hasSuffix("\n") { t += "\n" }
            t += items.map { "- [ ] \($0)" }.joined(separator: "\n")
            notes[today] = t
            version += 1
        }
        notes = notes.filter { $0.key >= today }
        asked = [today]
        save()
    }

    /// 不留太多：今天之前的只留最近一张（还没问过、里面有没完成的待办时才留，等着问）；其余都删
    func prune(today: String) {
        var keep = notes.filter { $0.key >= today }
        if !asked.contains(today), let prev = notes.keys.filter({ $0 < today }).max(),
           !NoteFormat.openTodos(in: note(prev)).isEmpty {
            keep[prev] = notes[prev]
        }
        let newAsked = asked.filter { $0 >= today }
        guard keep != notes || newAsked != asked else { return }
        notes = keep
        asked = newAsked
        save()
    }
}

/// 便签每一行的格式
enum NoteLineKind: Equatable {
    case body
    case title
    case todo(done: Bool)
    case bullet
    case number(Int)
}

/// Markdown 写法和每一行格式之间的转换（编辑器显示用 ☐ ☑ • 1. 这样的符号）
enum NoteFormat {
    struct Line: Equatable {
        var kind: NoteLineKind
        var text: String
    }

    static let todoMark = "☐ ", doneMark = "☑ ", bulletMark = "• "

    /// 一行 Markdown → 格式 + 文字
    static func parse(markdownLine l: String) -> Line {
        if let m = l.firstMatch(of: #/^- \[( |x|X)\](?: (.*))?$/#) {
            return Line(kind: .todo(done: m.1 != " "), text: String(m.2 ?? ""))
        }
        if let m = l.firstMatch(of: #/^[-*] (.*)$/#) { return Line(kind: .bullet, text: String(m.1)) }
        if let m = l.firstMatch(of: #/^(\d+)\. (.*)$/#) { return Line(kind: .number(Int(m.1) ?? 1), text: String(m.2)) }
        if let m = l.firstMatch(of: #/^#{1,6} (.*)$/#) { return Line(kind: .title, text: String(m.1)) }
        return Line(kind: .body, text: l)
    }

    static func markdown(_ line: Line) -> String {
        switch line.kind {
        case .body: return line.text
        case .title: return line.text.isEmpty ? "" : "# \(line.text)"
        case .todo(let done): return "- [\(done ? "x" : " ")] \(line.text)"
        case .bullet: return "- \(line.text)"
        case .number(let n): return "\(n). \(line.text)"
        }
    }

    static func lines(_ md: String) -> [Line] {
        md.isEmpty ? [] : md.components(separatedBy: "\n").map { parse(markdownLine: $0) }
    }

    static func markdown(_ lines: [Line]) -> String {
        lines.map(markdown).joined(separator: "\n")
    }

    /// 编辑器里一行显示成的文字（标题没有符号，靠字体区分）
    static func displayPrefix(_ k: NoteLineKind) -> String {
        switch k {
        case .body, .title: return ""
        case .todo(let done): return done ? doneMark : todoMark
        case .bullet: return bulletMark
        case .number(let n): return "\(n). "
        }
    }

    /// 编辑器里的一行文字 → 格式（标题由编辑器自己记，这里传 isTitle）
    static func parse(displayLine l: String, isTitle: Bool) -> Line {
        if l.hasPrefix(todoMark) { return Line(kind: .todo(done: false), text: String(l.dropFirst(2))) }
        if l == "☐" { return Line(kind: .todo(done: false), text: "") }
        if l.hasPrefix(doneMark) { return Line(kind: .todo(done: true), text: String(l.dropFirst(2))) }
        if l == "☑" { return Line(kind: .todo(done: true), text: "") }
        if l.hasPrefix(bulletMark) { return Line(kind: .bullet, text: String(l.dropFirst(2))) }
        if let m = l.firstMatch(of: #/^(\d+)\. (.*)$/#) { return Line(kind: .number(Int(m.1) ?? 1), text: String(m.2)) }
        return Line(kind: isTitle && !l.isEmpty ? .title : .body, text: l)
    }

    /// 没打勾的待办（文字不为空的）
    static func openTodos(in md: String) -> [String] {
        lines(md).compactMap { l in
            if case .todo(false) = l.kind, !l.text.trimmingCharacters(in: .whitespaces).isEmpty { return l.text }
            return nil
        }
    }

    /// 连着的编号行重新编成 1. 2. 3.（中间隔了别的行就重新从 1 开始）
    static func renumbered(_ lines: [Line]) -> [Line] {
        var out = lines
        var n = 0
        for i in out.indices {
            if case .number = out[i].kind { n += 1; out[i].kind = .number(n) } else { n = 0 }
        }
        return out
    }
}
