import SwiftUI

/// 把文字里的网址变成可以点的链接（https://…、www.…、docs.python.org 这种都认）
struct LinkedText: View {
    let text: String

    var body: some View {
        Text(Self.attributed(text))
            .tint(.accentColor)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func attributed(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return out }
        let ns = text as NSString
        for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = m.url, let r = Range(m.range, in: text),
                  let lo = AttributedString.Index(r.lowerBound, within: out),
                  let hi = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[lo..<hi].link = url
            out[lo..<hi].underlineStyle = .single
        }
        return out
    }
}

/// 今天页顶部：书的备注（可收起、就地编辑、网址能点）
struct BookNoteCard: View {
    @EnvironmentObject var store: PlanStore
    let plan: Plan

    @State private var collapsed = false
    @State private var editing = false
    @State private var draft = ""

    private var collapseKey: String { "bookNoteCollapsed-\(plan.id.uuidString)" }

    var body: some View {
        let note = plan.bookNote.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 6) {
            if editing {
                HStack {
                    Label("书的备注", systemImage: "note.text").font(.subheadline.bold())
                    Spacer()
                    Button("取消") { editing = false }
                    Button("完成") {
                        store.setBookNote(plan.id, draft.trimmingCharacters(in: .whitespacesAndNewlines))
                        editing = false
                        setCollapsed(false)
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .buttonStyle(.borderless)
                TextEditor(text: $draft)
                    .font(.callout)
                    .frame(minHeight: 70, maxHeight: 160)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                Text("写学习网站、资料、注意事项都行；网址会自动变成能点的链接")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if note.isEmpty {
                Button { startEditing() } label: {
                    Label("添加书的备注（学习网站、资料…）", systemImage: "note.text.badge.plus")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Button { setCollapsed(!collapsed) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: collapsed ? "chevron.right" : "chevron.down").font(.subheadline)
                            Label("书的备注", systemImage: "note.text").font(.subheadline.bold())
                            if collapsed {
                                Text(note.components(separatedBy: .newlines).first ?? "")
                                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(collapsed ? "展开" : "收起")
                    Spacer()
                    Button("编辑") { startEditing() }.buttonStyle(.borderless).font(.subheadline)
                }
                if !collapsed {
                    LinkedText(text: note).font(.callout)
                }
            }
        }
        .padding(editing || !note.isEmpty ? 10 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((editing || !note.isEmpty) ? Color.yellow.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .onAppear { collapsed = UserDefaults.standard.bool(forKey: collapseKey) }
        .onChange(of: plan.id) { _, _ in
            editing = false
            collapsed = UserDefaults.standard.bool(forKey: collapseKey)
        }
    }

    private func startEditing() {
        draft = plan.bookNote
        editing = true
    }

    private func setCollapsed(_ v: Bool) {
        collapsed = v
        UserDefaults.standard.set(v, forKey: collapseKey)
    }
}

/// “今天要做”页书名右边的备注圆点：有备注才显示，点开看备注
struct BookNoteDot: View {
    let plan: Plan
    @State private var show = false

    var body: some View {
        let note = plan.bookNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            Button { show = true } label: {
                Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(.yellow)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("书的备注")
            .popover(isPresented: $show, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(plan.name) · 书的备注", systemImage: "note.text").font(.headline)
                    ScrollView { LinkedText(text: note).font(.callout).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 240)
                }
                .padding(14)
                .frame(width: 300)
            }
        }
    }
}
