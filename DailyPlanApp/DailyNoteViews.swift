import SwiftUI
import AppKit

/// 便签的单独窗口
struct DailyNoteWindowView: View {
    @EnvironmentObject var settings: WindowSettings
    var body: some View {
        DailyNoteView(onClose: { AppDelegate.shared.closeNoteWindow() })
            .padding(.top, settings.translucent ? 12 : 0)     // 无边框时顶部多留点，避开大圆角
            .frame(minWidth: WidgetSize.small.width, minHeight: WidgetSize.small.height)   // 不写死：最小就是小号小组件
            .background(WindowBackground())
    }
}

struct DailyNoteView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject var plans: PlanStore
    @ObservedObject private var notes = DailyNoteStore.shared
    @StateObject private var editor = NoteEditorController()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let c = notes.pendingCarryOver(today: plans.today) {
                CarryOverCard(from: c.date, items: c.items, today: plans.today)
            }
            FormatBar(editor: editor)
            NoteEditor(controller: editor, date: plans.today)
                .frame(maxHeight: .infinity)
                .padding(6)
                .widgetCard(Color.primary.opacity(0.04))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { notes.prune(today: plans.today) }
        .onChange(of: plans.today) { _, t in notes.prune(today: t) }      // 过了零点换成新的一张
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Today").font(.headline)
            Spacer()
            if onClose != nil {
                CollapseButton()
                NoteModeMenu().padding(.leading, 4)
            }
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark") }
                    .padding(.leading, 6)
                    .help("关掉便签（写的内容都在，设置 → 便签 → Today再打开）")
            }
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - 便签：一张，不分天，写什么一直留着

/// 便签的单独窗口
struct RegularNoteWindowView: View {
    @EnvironmentObject var settings: WindowSettings
    var body: some View {
        RegularNoteView(onClose: { AppDelegate.shared.closeRegularNoteWindow() })
            .padding(.top, settings.translucent ? 12 : 0)     // 无边框时顶部多留点，避开大圆角
            .frame(minWidth: WidgetSize.small.width, minHeight: WidgetSize.small.height)
            .background(WindowBackground())
    }
}

struct RegularNoteView: View {
    var onClose: (() -> Void)? = nil
    @StateObject private var editor = NoteEditorController()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("便签").font(.headline)
                Spacer()
                CollapseButton()
                NoteModeMenu().padding(.leading, 4)
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .padding(.leading, 6)
                        .help("关掉便签（写的内容都在，设置 → 便签 → 便签再打开）")
                }
            }
            .buttonStyle(.borderless)
            FormatBar(editor: editor)
            NoteEditor(controller: editor, date: RegularNoteStore.key, backing: RegularNoteStore.shared)
                .frame(maxHeight: .infinity)
                .padding(6)
                .widgetCard(Color.primary.opacity(0.04))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// 便签的显示方式（桌面 / 置顶 / 普通）：和计划窗口分开选，Today和便签一起
struct NoteModeMenu: View {
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        Menu {
            Picker("便签显示", selection: $settings.noteMode) { WindowModePickerItems() }
                .pickerStyle(.inline)
        } label: {
            Image(systemName: icon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("便签显示（和计划窗口分开）：\(settings.noteMode.name)")
    }

    private var icon: String {
        switch settings.noteMode {
        case .pinned: return "pin.fill"
        case .normal: return "pin.slash"
        case .desktop: return "menubar.dock.rectangle"
        }
    }
}

/// 第二天打开：上一张便签里没打勾的待办，要不要继续
struct CarryOverCard: View {
    let from: String
    let items: [String]
    let today: String
    @State private var picked: Set<Int> = []
    @State private var ready = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let when = from == DateUtil.adding(days: -1, to: today) ? "昨天" : DateUtil.display(from)
            Text("\(when)还有 \(items.count) 条没完成，要继续吗？").font(.callout)
            Text("继续：勾选的带到今天；不管了：不带。之后\(when)的便签就删掉").font(.subheadline).foregroundStyle(.secondary)
            ForEach(items.indices, id: \.self) { i in
                Button {
                    if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: picked.contains(i) ? "checkmark.square.fill" : "square")
                            .foregroundStyle(picked.contains(i) ? Color.accentColor : .secondary)
                        Text(items[i]).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.subheadline)
            }
            HStack {
                Button("继续") {
                    DailyNoteStore.shared.carryOver(items.indices.filter { picked.contains($0) }.map { items[$0] }, to: today)
                }
                .disabled(picked.isEmpty)
                Button("不管了") { DailyNoteStore.shared.carryOver([], to: today) }
                Spacer()
            }
            .controlSize(.small)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetCard(Color.orange.opacity(0.15))
        .onAppear { if !ready { picked = Set(items.indices); ready = true } }   // 默认全选
    }
}

/// 格式按钮：作用在光标所在的行，或者选中的几行
struct FormatBar: View {
    @ObservedObject var editor: NoteEditorController

    var body: some View {
        HStack(spacing: 2) {
            item("正文", "text.alignleft", .body)
            item("标题", "textformat.size", .title)
            item("待办", "checklist", .todo(done: false))
            item("圆点", "list.bullet", .bullet)
            item("编号", "list.number", .number(1))
            Spacer()
        }
        .buttonStyle(.borderless)
    }

    private func item(_ name: String, _ icon: String, _ kind: NoteLineKind) -> some View {
        let on = editor.currentKind.sameFormat(as: kind)
        return Button { editor.apply(kind) } label: {
            HStack(spacing: 3) {
                Image(systemName: icon)
                Text(name)
            }
            .font(.subheadline)
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(on ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .help(name + "（作用在光标所在的行，或选中的几行）")
    }
}

extension NoteLineKind {
    /// 只比格式种类（不管打没打勾、编几号）
    func sameFormat(as o: NoteLineKind) -> Bool {
        switch (self, o) {
        case (.body, .body), (.title, .title), (.todo, .todo), (.bullet, .bullet), (.number, .number): return true
        default: return false
        }
    }
}

// MARK: - 编辑器（NSTextView）

final class NoteEditorController: ObservableObject {
    weak var textView: NoteTextView?
    @Published var currentKind: NoteLineKind = .body
    func apply(_ kind: NoteLineKind) { textView?.applyFormat(kind) }
}

struct NoteEditor: NSViewRepresentable {
    @ObservedObject var controller: NoteEditorController
    let date: String
    /// 内容存在哪：Today（按日期），便签（一张）
    var backing: NoteBacking = DailyNoteStore.shared

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let tv = NoteTextView(usingTextLayoutManager: false)
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.setup()
        tv.onChange = { [weak tv] in
            guard let tv, let d = tv.date else { return }
            backing.set(d, tv.markdown())
        }
        tv.onKindChange = { k in
            DispatchQueue.main.async { if controller.currentKind != k { controller.currentKind = k } }
        }
        scroll.documentView = tv
        controller.textView = tv
        tv.load(backing.note(date), date: date, version: backing.version)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NoteTextView else { return }
        controller.textView = tv
        // 换了日期，或者外面改了内容（比如“带到今天”）→ 重新载入
        let store = backing
        if tv.date != date || tv.version != store.version {
            tv.load(store.note(date), date: date, version: store.version)
        }
    }
}

final class NoteTextView: NSTextView {
    static let titleKey = NSAttributedString.Key("dpNoteTitle")
    static let bodyFont = NSFont.systemFont(ofSize: 14)
    static let titleFont = NSFont.systemFont(ofSize: 17, weight: .bold)

    var date: String?
    var version = 0                 // 载入时便签的版本；外面改了（带到今天）就重新载入
    var onChange: (() -> Void)?
    var onKindChange: ((NoteLineKind) -> Void)?
    private var restyling = false
    private var internalEdit = false      // 自己改文字时，不触发“文字变了”的处理

    func setup() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        font = Self.bodyFont
        textContainerInset = NSSize(width: 2, height: 4)
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        delegate = self
        typingAttributes = Self.attrs(for: .body, prefix: false)
    }

    // MARK: 载入 / 导出

    func load(_ md: String, date: String, version: Int) {
        self.date = date
        self.version = version
        let out = NSMutableAttributedString()
        let lines = NoteFormat.renumbered(NoteFormat.lines(md))
        for (i, l) in lines.enumerated() {
            let s = NoteFormat.displayPrefix(l.kind) + l.text
            var a = Self.attrs(for: l.kind, prefix: false)
            if l.kind == .title { a[Self.titleKey] = true }
            out.append(NSAttributedString(string: s, attributes: a))
            if i < lines.count - 1 { out.append(NSAttributedString(string: "\n", attributes: Self.attrs(for: .body, prefix: false))) }
        }
        restyling = true
        textStorage?.setAttributedString(out)
        restyling = false
        undoManager?.removeAllActions()
        restyle()
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        reportKind()
    }

    func markdown() -> String {
        NoteFormat.markdown(paragraphs().map { $0.line })
    }

    // MARK: 每一行

    struct Para { var range: NSRange; var line: NoteFormat.Line }   // range 不含换行

    func paragraphs() -> [Para] {
        let ns = string as NSString
        var out: [Para] = []
        var loc = 0
        repeat {
            let full = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            var r = full
            if r.length > 0, ns.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
            let text = ns.substring(with: r)
            let isTitle = r.length > 0 && (textStorage?.attribute(Self.titleKey, at: r.location, effectiveRange: nil) as? Bool) == true
            out.append(Para(range: r, line: NoteFormat.parse(displayLine: text, isTitle: isTitle)))
            loc = NSMaxRange(full)
        } while loc < ns.length
        // 最后是换行结尾的话，后面还有一个空行
        if ns.length > 0, ns.character(at: ns.length - 1) == 10 {
            out.append(Para(range: NSRange(location: ns.length, length: 0), line: .init(kind: .body, text: "")))
        }
        return out
    }

    private func paraIndex(at loc: Int, in ps: [Para]) -> Int {
        ps.lastIndex(where: { $0.range.location <= loc }) ?? 0
    }

    /// 选中范围（或光标）碰到的那几行
    private func selectedParas(_ ps: [Para]) -> ClosedRange<Int> {
        let sel = selectedRange()
        let a = paraIndex(at: sel.location, in: ps)
        let endLoc = sel.length > 0 ? NSMaxRange(sel) - 1 : sel.location
        let b = max(a, paraIndex(at: endLoc, in: ps))
        return a...b
    }

    // MARK: 样式

    static func attrs(for kind: NoteLineKind, prefix: Bool) -> [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        ps.paragraphSpacing = 3
        var a: [NSAttributedString.Key: Any] = [.font: kind == .title ? titleFont : bodyFont,
                                                 .foregroundColor: NSColor.labelColor]
        switch kind {
        case .todo, .bullet, .number:
            ps.headIndent = 20          // 换行后和文字对齐
        case .title:
            ps.paragraphSpacingBefore = 4
        case .body: break
        }
        a[.paragraphStyle] = ps
        if prefix {
            switch kind {
            case .todo(let done):
                a[.foregroundColor] = done ? NSColor.secondaryLabelColor : NSColor.controlAccentColor
                a[.font] = NSFont.systemFont(ofSize: 17)          // ☐ 和文字一样大
            case .bullet, .number: a[.foregroundColor] = NSColor.secondaryLabelColor
            default: break
            }
        }
        return a
    }

    /// 按每一行的格式重新上样式；编号重新编
    func restyle() {
        guard let ts = textStorage, !restyling else { return }
        restyling = true
        defer { restyling = false }
        renumber()
        ts.beginEditing()
        for p in paragraphs() {
            let k = p.line.kind
            let ns = string as NSString
            var full = p.range
            if NSMaxRange(full) < ns.length { full.length += 1 }       // 连同换行
            guard full.length > 0 else { continue }
            ts.setAttributes(Self.attrs(for: k, prefix: false), range: full)
            // 标题标记只放在这行文字上，不放在换行上（不然下一行空行也会变标题）
            if k == .title, p.range.length > 0 { ts.addAttribute(Self.titleKey, value: true, range: p.range) }
            let pre = (NoteFormat.displayPrefix(k) as NSString).length
            if pre > 0, p.range.length >= min(pre, p.range.length), p.range.length > 0 {
                let pr = NSRange(location: p.range.location, length: min(pre, p.range.length))
                ts.addAttributes(Self.attrs(for: k, prefix: true), range: pr)
            }
            if case .todo(true) = k, p.range.length > pre {
                let body = NSRange(location: p.range.location + pre, length: p.range.length - pre)
                ts.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                  .foregroundColor: NSColor.secondaryLabelColor], range: body)
            }
        }
        ts.endEditing()
        updateTypingAttributes()
    }

    /// 连着的编号行重新编 1. 2. 3.
    private func renumber() {
        let ps = paragraphs()
        var n = 0
        var edits: [(NSRange, String)] = []
        for p in ps {
            if case .number(let cur) = p.line.kind {
                n += 1
                if cur != n {
                    let old = "\(cur)"
                    edits.append((NSRange(location: p.range.location, length: (old as NSString).length), "\(n)"))
                }
            } else { n = 0 }
        }
        for (r, s) in edits.reversed() { replace(r, with: s) }
    }

    /// 改文字（能撤销），光标跟着挪
    private func replace(_ r: NSRange, with s: String) {
        guard shouldChangeText(in: r, replacementString: s) else { return }
        let sel = selectedRange()
        let was = internalEdit
        internalEdit = true
        textStorage?.replaceCharacters(in: r, with: s)
        didChangeText()
        let delta = (s as NSString).length - r.length
        var ns = sel
        if sel.location >= NSMaxRange(r) { ns.location += delta }
        else if sel.location > r.location { ns.location = r.location + (s as NSString).length }
        ns.location = max(0, min(ns.location, (string as NSString).length))
        ns.length = min(ns.length, (string as NSString).length - ns.location)
        setSelectedRange(ns)
        internalEdit = was
    }

    private func updateTypingAttributes() {
        let ps = paragraphs()
        let p = ps[paraIndex(at: selectedRange().location, in: ps)]
        var a = Self.attrs(for: p.line.kind, prefix: false)
        if p.line.kind == .title || (p.range.length == 0 && typingAttributes[Self.titleKey] as? Bool == true) {
            a = Self.attrs(for: .title, prefix: false); a[Self.titleKey] = true
        }
        typingAttributes = a
        reportKind()
    }

    private func reportKind() {
        let ps = paragraphs()
        let p = ps[paraIndex(at: selectedRange().location, in: ps)]
        var k = p.line.kind
        if p.range.length == 0, typingAttributes[Self.titleKey] as? Bool == true { k = .title }
        onKindChange?(k)
    }

    // MARK: 设格式（选中的几行一起改）

    func applyFormat(_ kind: NoteLineKind) {
        window?.makeFirstResponder(self)
        let ps = paragraphs()
        let range = selectedParas(ps)
        // 选中的几行全都已经是这个格式 → 再点一下变回正文（和备忘录一样）
        let allSame = range.allSatisfy { ps[$0].line.kind.sameFormat(as: kind) }
        let target: NoteLineKind = (allSame && kind != .body) ? .body : kind
        let startSel = ps[range.lowerBound].range.location
        undoManager?.beginUndoGrouping()
        for i in range.reversed() {
            let p = ps[i]
            let newKind: NoteLineKind
            switch target {
            case .todo:
                if case .todo(let d) = p.line.kind { newKind = .todo(done: d) } else { newKind = .todo(done: false) }
            case .number: newKind = .number(1)      // 编号最后统一重编
            default: newKind = target
            }
            let newText = NoteFormat.displayPrefix(newKind) + p.line.text
            replace(p.range, with: newText)
            let r = NSRange(location: p.range.location, length: (newText as NSString).length)
            if r.length > 0 {
                if newKind == .title { textStorage?.addAttribute(Self.titleKey, value: true, range: r) }
                else { textStorage?.removeAttribute(Self.titleKey, range: r) }
            }
        }
        undoManager?.endUndoGrouping()
        // 选中的是一行：光标放在这行末尾，接着打字；选了几行：保持选中这几行
        let after = paragraphs()
        if range.count == 1 {
            let p = after[paraIndex(at: startSel, in: after)]
            setSelectedRange(NSRange(location: NSMaxRange(p.range), length: 0))
            if p.range.length == 0 {
                var a = Self.attrs(for: target, prefix: false)
                if target == .title { a[Self.titleKey] = true }
                typingAttributes = a
            }
        } else {
            let last = after[min(range.upperBound, after.count - 1)]
            setSelectedRange(NSRange(location: startSel, length: NSMaxRange(last.range) - startSel))
        }
        restyle()
        if range.count == 1, after[paraIndex(at: startSel, in: after)].range.length == 0, target == .title {
            var a = Self.attrs(for: .title, prefix: false); a[Self.titleKey] = true
            typingAttributes = a
            onKindChange?(.title)
        }
        onChange?()
    }

    // MARK: 点 ☐ 打勾

    override func mouseDown(with event: NSEvent) {
        if let lm = layoutManager, let tc = textContainer {
            var p = convert(event.locationInWindow, from: nil)
            p.x -= textContainerOrigin.x; p.y -= textContainerOrigin.y
            var frac: CGFloat = 0
            let g = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: &frac)
            let ci = lm.characterIndexForGlyph(at: g)
            let ns = string as NSString
            if ci < ns.length {
                let rect = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
                let ch = ns.substring(with: NSRange(location: ci, length: 1))
                let lineStart = ci == 0 || ns.character(at: ci - 1) == 10
                if lineStart, ch == "☐" || ch == "☑", rect.insetBy(dx: -4, dy: -2).contains(p) {
                    replace(NSRange(location: ci, length: 1), with: ch == "☐" ? "☑" : "☐")
                    restyle()
                    onChange?()
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    // 鼠标移到 ☐ 上显示普通箭头（不是打字的竖线），一看就知道能点
    private func isOverCheckbox(_ event: NSEvent) -> Bool {
        guard let lm = layoutManager, let tc = textContainer else { return false }
        var p = convert(event.locationInWindow, from: nil)
        p.x -= textContainerOrigin.x; p.y -= textContainerOrigin.y
        for para in paragraphs() where para.range.length > 0 {
            guard case .todo = para.line.kind else { continue }
            let g = lm.glyphIndexForCharacter(at: para.range.location)
            let r = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
            if r.insetBy(dx: -4, dy: -2).contains(p) { return true }
        }
        return false
    }

    // 自己加一个跟踪区域：窗口不是当前窗口时也能收到鼠标移动
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        hoverArea = a
    }

    override func mouseMoved(with event: NSEvent) {
        // 在 ☐ 上：不交给文字框处理（它会先换成竖线，再被换回箭头，看起来一跳一跳的），直接是箭头
        if isOverCheckbox(event) { NSCursor.arrow.set(); return }
        super.mouseMoved(with: event)
    }

    // 系统按“区域”换鼠标样子：在 ☐ 上再放一块箭头区域（后放的优先），从源头上就是箭头
    override func resetCursorRects() {
        super.resetCursorRects()
        guard let lm = layoutManager, let tc = textContainer else { return }
        for para in paragraphs() where para.range.length > 0 {
            guard case .todo = para.line.kind else { continue }
            let g = lm.glyphIndexForCharacter(at: para.range.location)
            var r = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -4, dy: -2)
            r.origin.x += textContainerOrigin.x; r.origin.y += textContainerOrigin.y
            addCursorRect(r, cursor: .arrow)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        if isOverCheckbox(event) { NSCursor.arrow.set() } else { super.cursorUpdate(with: event) }
    }
}

extension NoteTextView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard !restyling, !internalEdit else { return }
        restyle()
        window?.invalidateCursorRects(for: self)      // ☐ 的位置变了，箭头区域跟着更新
        onChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !restyling, !internalEdit else { return }
        updateTypingAttributes()
    }

    func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
        let ps = paragraphs()
        let cur = selectedRange()
        guard cur.length == 0 else { return false }
        let p = ps[paraIndex(at: cur.location, in: ps)]
        let pre = (NoteFormat.displayPrefix(p.line.kind) as NSString).length

        if sel == #selector(insertNewline(_:)) {
            switch p.line.kind {
            case .todo, .bullet, .number:
                // 空的列表行再按回车 → 变回正文
                if p.line.text.isEmpty {
                    replace(p.range, with: "")
                    restyle(); onChange?()
                    return true
                }
                // 下一行接着同样的格式
                let next: NoteLineKind
                switch p.line.kind {
                case .todo: next = .todo(done: false)
                case .number(let n): next = .number(n + 1)
                default: next = p.line.kind
                }
                let s = "\n" + NoteFormat.displayPrefix(next)
                replace(NSRange(location: cur.location, length: 0), with: s)
                restyle(); onChange?()
                return true
            case .title:
                // 标题后面回车 → 下一行是正文
                replace(NSRange(location: cur.location, length: 0), with: "\n")
                let r = NSRange(location: cur.location, length: 1)
                textStorage?.removeAttribute(Self.titleKey, range: r)
                typingAttributes = Self.attrs(for: .body, prefix: false)
                restyle(); onChange?()
                return true
            case .body:
                return false
            }
        }
        if sel == #selector(deleteBackward(_:)), pre > 0, cur.location == p.range.location + pre {
            // 紧跟在 ☐ • 1. 后面按删除 → 去掉格式，变回正文
            replace(NSRange(location: p.range.location, length: pre), with: "")
            restyle(); onChange?()
            return true
        }
        return false
    }
}
