import SwiftUI
import AppKit

enum NoteColor: String, Codable, CaseIterable {
    case blue, yellow, mint, purple, coral, gray

    var tint: Color {
        switch self {
        case .blue: return .blue
        case .yellow: return .orange
        case .mint: return .teal
        case .purple: return .purple
        case .coral: return .pink
        case .gray: return .gray
        }
    }

    var name: String {
        switch self {
        case .blue: return "天蓝"
        case .yellow: return "麦黄"
        case .mint: return "薄荷"
        case .purple: return "丁香"
        case .coral: return "珊瑚"
        case .gray: return "雾灰"
        }
    }
}

struct RegularNote: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var color: NoteColor
    var text: String

    var frameName: String {
        id == "regular" ? "DailyPlanRegularNote" : "DailyPlanRegularNote-" + id
    }
}

/// 普通便签各自用固定 ID，沿用编辑器的延迟合并保存。旧版仅有 text，首次写入时升级。
final class RegularNoteStore: ObservableObject, NoteBacking {
    static let shared = RegularNoteStore(url: PlanStore.dataDirectory().appendingPathComponent("regularnote.json"))
    private struct Archive: Codable { let notes: [RegularNote] }
    private struct Legacy: Decodable { let text: String }
    let version = 0
    private let url: URL
    @Published private(set) var notes: [RegularNote] = []
    @Published private(set) var removed: (note: RegularNote, index: Int)?
    @Published private(set) var errorMessage: String?
    private(set) var unreadable = false

    init(url: URL) {
        self.url = url
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            if let file = try? decoder.decode(Archive.self, from: data) {
                guard Set(file.notes.map(\.id)).count == file.notes.count,
                      file.notes.allSatisfy({ $0.id == "regular" || UUID(uuidString: $0.id) != nil }) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                notes = file.notes
            } else {
                notes = [Self.original(try decoder.decode(Legacy.self, from: data).text)]
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            notes = [Self.original("")]
        } catch {
            unreadable = true
            errorMessage = "无法读取 regularnote.json，已保留原文件。请检查文件后重新启动。"
        }
    }

    private static func original(_ text: String) -> RegularNote {
        RegularNote(id: "regular", title: "便签", color: .yellow, text: text)
    }

    func find(_ id: String) -> RegularNote? { notes.first { $0.id == id } }
    func note(_ key: String) -> String { find(key)?.text ?? "" }

    // 正文保存失败时仍保留编辑器里的最新文字，其他操作失败则不改变列表。
    @discardableResult
    private func write(_ updated: [RegularNote]) -> Bool {
        guard !unreadable else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Archive(notes: updated)).write(to: url, options: .atomic)
            if notes != updated { notes = updated }
            errorMessage = nil
            return true
        } catch {
            errorMessage = "便签未保存，请检查磁盘空间和文件权限。"
            return false
        }
    }

    func set(_ key: String, _ text: String) {
        guard let i = notes.firstIndex(where: { $0.id == key }), notes[i].text != text else { return }
        var updated = notes
        updated[i].text = text
        if !write(updated) { notes = updated }
    }

    func retrySave() {
        if errorMessage != nil && !unreadable { write(notes) }
    }

    func create() -> RegularNote? {
        var number = notes.count + 1
        let titles = Set(notes.map(\.title))
        while titles.contains("便签 \(number)") { number += 1 }
        let colors = NoteColor.allCases
        let color = colors.first { c in !notes.contains { $0.color == c } } ?? colors[notes.count % colors.count]
        let note = RegularNote(id: UUID().uuidString, title: "便签 \(number)", color: color, text: "")
        return write([note] + notes) ? note : nil
    }

    func rename(_ id: String, title: String, color: NoteColor) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = notes.firstIndex(where: { $0.id == id }) else { return false }
        var updated = notes
        updated[i].title = name
        updated[i].color = color
        return updated == notes || write(updated)
    }

    func delete(_ id: String) -> Bool {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        var updated = notes
        let note = updated.remove(at: index)
        guard write(updated) else { return false }
        removed = (note, index)
        return true
    }

    func setColor(_ ids: Set<String>, color: NoteColor) -> [RegularNote] {
        guard !ids.isEmpty else { return [] }
        var updated = notes
        var changed: [RegularNote] = []
        for i in updated.indices where ids.contains(updated[i].id) {
            if updated[i].color != color {
                updated[i].color = color
                changed.append(updated[i])
            }
        }
        guard !changed.isEmpty, write(updated) else { return [] }
        return changed
    }

    func delete(_ ids: Set<String>) -> [String] {
        guard !ids.isEmpty else { return [] }
        if ids.count == 1, let only = ids.first {
            return delete(only) ? [only] : []
        }
        let targets = notes.filter { ids.contains($0.id) }.map(\.id)
        guard !targets.isEmpty else { return [] }
        let updated = notes.filter { !ids.contains($0.id) }
        guard write(updated) else { return [] }
        removed = nil
        return targets
    }

    func undoDelete() -> RegularNote? {
        guard let removed else { return nil }
        var updated = notes
        updated.insert(removed.note, at: min(removed.index, notes.count))
        guard write(updated) else { return nil }
        self.removed = nil
        return removed.note
    }
}
