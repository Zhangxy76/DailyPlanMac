import SwiftUI
import AppKit

/// 便签的单独窗口
struct DailyNoteWindowView: View {
    @EnvironmentObject var settings: WindowSettings
    var body: some View {
        DailyNoteView(onClose: { AppDelegate.shared.closeNoteWindow() })
            .frame(minWidth: WidgetSize.small.width, minHeight: WidgetSize.small.height)   // 不写死：最小就是小号小组件
            .background {
                if settings.noteStyle == .widget { WindowBackground() }
            }
    }
}

struct DailyNoteView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject private var settings: WindowSettings
    @State private var today = PlanStore.shared.today
    @State private var hovering = false
    @ObservedObject private var notes = DailyNoteStore.shared
    @StateObject private var editor = NoteEditorController()

    private var style: NoteStyle { settings.noteStyle }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(headerLine).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                if let c = notes.pendingCarryOver(today: today) {
                    CarryOverCard(from: c.date, items: c.items, today: today)
                }
                NoteEditor(controller: editor, date: today)
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, style == .widget ? 14 : 12)
            .padding(.top, 8)
            .padding(.bottom, 4)
            if style != .darkTop || hovering {
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                FormatBar(editor: editor)
                    .padding(.horizontal, style == .widget ? 14 : 12)
                    .padding(.vertical, 5)
                    .padding(.bottom, style == .widget ? 4 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(paperBg, in: Rectangle())
        .overlay {
            if style == .darkTop && !settings.translucent {
                Rectangle().strokeBorder(Color.black.opacity(0.22), lineWidth: 1)
            }
        }
        .onHover { hovering = $0 }
        .onReceive(PlanStore.shared.$today.removeDuplicates()) { date in
            if today != date { today = date }
        }
        .onAppear { notes.prune(today: today) }
        .onChange(of: today) { _, t in notes.prune(today: t) }      // 过了零点换成新的一张
    }

    private var paperBg: Color {
        let alpha: Double = settings.translucent ? 0.90 : 1.0
        switch style {
        case .darkTop:
            return Color(white: 0.93).opacity(alpha)
        case .sticky:
            return Color(red: 0.99, green: 0.94, blue: 0.62).opacity(alpha)
        case .widget:
            return .clear
        }
    }

    private var headerBg: Color {
        let alpha: Double = settings.translucent ? 0.92 : 1.0
        switch style {
        case .darkTop:
            return Color(white: 0.22).opacity(alpha)
        case .sticky:
            return Color(red: 0.97, green: 0.90, blue: 0.48).opacity(alpha)
        case .widget:
            return Color.primary.opacity(0.05)
        }
    }

    private var headerLine: Color {
        switch style {
        case .darkTop: return Color.black.opacity(0.28)
        case .sticky: return Color.black.opacity(0.10)
        case .widget: return Color.primary.opacity(0.10)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Today").font(.system(size: 12.5, weight: .bold))
                Text(DateUtil.short(today)).font(.caption.monospacedDigit()).opacity(0.75)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 24)
            .contentShape(Rectangle())
            .background(PanelDragHandle())
            Button { AppDelegate.shared.newRegularNote() } label: { Image(systemName: "plus") }
                .help("新建普通便签")
            Button { AppDelegate.shared.showNoteManager() } label: { Image(systemName: "list.bullet") }
                .help("便签管理")
            if onClose != nil {
                CollapseButton()
                NoteModeMenu(tint: style == .darkTop ? .white : .primary).padding(.leading, 2)
            }
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark") }
                    .padding(.leading, 2)
                    .help("关掉便签（写的内容都在，设置 → 便签 → Today再打开）")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(style == .darkTop ? Color.white : Color.primary)
        .tint(style == .darkTop ? Color.white : Color.primary)
        .buttonStyle(.borderless)
        .padding(.horizontal, style == .widget ? 16 : 12)
        .padding(.top, style == .widget ? 10 : 5)
        .padding(.bottom, 5)
        .background(headerBg, in: Rectangle())
    }
}

/// 便签的显示方式（桌面 / 置顶 / 普通）：和计划窗口分开选，Today和便签一起
struct NoteModeMenu: View {
    @EnvironmentObject var settings: WindowSettings
    var tint: Color = .primary

    var body: some View {
        Menu {
            Picker("便签显示", selection: $settings.noteMode) { WindowModePickerItems() }
                .pickerStyle(.inline)
            Divider()
            Picker("便签样式", selection: $settings.noteStyle) {
                ForEach(NoteStyle.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            WidgetSizeMenu()
        } label: {
            Image(systemName: icon)
                .foregroundStyle(tint)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("组件大小和便签显示（和计划窗口分开）：\(settings.noteMode.name)")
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
                    NoteTextView.flushAll(); DailyNoteStore.shared.carryOver(items.indices.filter { picked.contains($0) }.map { items[$0] }, to: today)
                }
                .disabled(picked.isEmpty)
                Button("不管了") { NoteTextView.flushAll(); DailyNoteStore.shared.carryOver([], to: today) }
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
            Image(systemName: icon)
                .font(.system(size: 12, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.accentColor : .secondary)
                .frame(width: 26, height: 22)
                .background(on ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 4))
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
    // 仅工具栏订阅格式变化，编辑器只使用控制器引用。
    let controller: NoteEditorController
    let date: String
    /// 内容存在哪：Today（按日期），普通便签（按 ID）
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
        tv.persist = { [weak tv, backing] in
            guard let tv, let d = tv.date else { return }
            backing.set(d, tv.markdown())
        }
        tv.onKindChange = { [weak controller] k in
            DispatchQueue.main.async { if let controller, controller.currentKind != k { controller.currentKind = k } }
        }
        scroll.documentView = tv
        controller.textView = tv
        tv.load(backing.note(date), date: date, version: backing.version)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        guard let tv = scroll.documentView as? NoteTextView else { return }
        tv.stopTracking()
        tv.flush()
        tv.delegate = nil
        tv.textStorage?.delegate = nil
        tv.onKindChange = nil
        tv.persist = nil
        scroll.documentView = nil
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
    var persist: (() -> Void)?
    // 仅活跃编辑器有一次性保存任务。所有访问都在 AppKit 主线程。
    private static let editors = NSHashTable<NoteTextView>.weakObjects()
    private var saveTimer: Timer?
    private var deadline: TimeInterval = 0

    static func flushAll(in window: NSWindow? = nil) {
        for editor in editors.allObjects where window == nil || editor.window === window {
            editor.flush()
        }
    }

    func scheduleSave() {
        let now = ProcessInfo.processInfo.systemUptime
        if let timer = saveTimer {
            timer.fireDate = Date(timeIntervalSinceNow: max(0, min(0.5, deadline - now)))
            return
        }
        deadline = now + 3
        let timer = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in self?.flush() }
        timer.fireDate = Date(timeIntervalSinceNow: 0.5)
        saveTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func flush() {
        guard let timer = saveTimer else { return }
        timer.invalidate()
        saveTimer = nil
        persist?()
    }

    func textDidEndEditing(_ notification: Notification) { flush() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { flush() }
        super.viewWillMove(toWindow: newWindow)
    }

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
        Self.editors.add(self)
        textStorage?.delegate = self
        delegate = self
        typingAttributes = Self.attrs(for: .body, prefix: false)
    }

    // MARK: 载入 / 导出

    func load(_ md: String, date: String, version: Int) {
        flush()
        dirty = nil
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

    func paragraphs(in range: NSRange? = nil) -> [Para] {
        let ns = string as NSString
        var out: [Para] = []
        var loc = range?.location ?? 0
        let end = range.map(NSMaxRange) ?? ns.length
        repeat {
            let full = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            var r = full
            if r.length > 0, ns.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
            let text = ns.substring(with: r)
            let isTitle = r.length > 0 && (textStorage?.attribute(Self.titleKey, at: r.location, effectiveRange: nil) as? Bool) == true
            out.append(Para(range: r, line: NoteFormat.parse(displayLine: text, isTitle: isTitle)))
            loc = NSMaxRange(full)
        } while loc < end
        // 最后是换行结尾的话，后面还有一个空行
        if end == ns.length, ns.length > 0, ns.character(at: ns.length - 1) == 10 {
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

    private var dirty: NSRange?

    private func paragraph(at offset: Int) -> Para {
        let ns = string as NSString
        let location = min(offset, ns.length)
        return paragraphs(in: ns.paragraphRange(for: NSRange(location: location, length: 0)))[0]
    }

    // 修改可能拆开或合并编号列表，向两端只扩到连续编号的边界。
    private func affectedRange(_ change: NSRange) -> NSRange {
        let ns = string as NSString
        var start = paragraph(at: change.location).range.location
        var end = NSMaxRange(paragraph(at: NSMaxRange(change)).range)
        while start > 0 {
            let prior = paragraph(at: start - 1)
            guard case .number = prior.line.kind, prior.range.location < start else { break }
            start = prior.range.location
        }
        while end + 1 < ns.length {
            let next = paragraph(at: end + 1)
            guard case .number = next.line.kind, NSMaxRange(next.range) > end else { break }
            end = NSMaxRange(next.range)
        }
        return NSRange(location: start, length: end - start)
    }

    func restyle() {
        guard let ts = textStorage, !restyling else { return }
        restyling = true
        defer { restyling = false }
        var range = dirty.map(affectedRange)
        dirty = nil
        var rows = paragraphs(in: range)
        let before = ts.length
        if renumber(rows) {
            if range != nil { range!.length += ts.length - before }
            rows = paragraphs(in: range)
        }
        ts.beginEditing()
        for p in rows {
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
    private func renumber(_ ps: [Para]) -> Bool {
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
        return !edits.isEmpty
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
        let p = paragraph(at: selectedRange().location)
        var a = Self.attrs(for: p.line.kind, prefix: false)
        if p.line.kind == .title || (p.range.length == 0 && typingAttributes[Self.titleKey] as? Bool == true) {
            a = Self.attrs(for: .title, prefix: false); a[Self.titleKey] = true
        }
        typingAttributes = a
        reportKind()
    }

    private func reportKind() {
        let p = paragraph(at: selectedRange().location)
        var k = p.line.kind
        if p.range.length == 0, typingAttributes[Self.titleKey] as? Bool == true { k = .title }
        publishKind(k)
    }

    private var lastKind: NoteLineKind?
    private func publishKind(_ kind: NoteLineKind) {
        guard lastKind != kind else { return }
        lastKind = kind
        onKindChange?(kind)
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
            publishKind(.title)
        }
        scheduleSave()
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
                    scheduleSave()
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
        guard lm.numberOfGlyphs > 0 else { return false }
        let glyph = lm.glyphIndex(for: p, in: tc)
        guard glyph < lm.numberOfGlyphs else { return false }
        let row = paragraph(at: lm.characterIndexForGlyph(at: glyph))
        guard case .todo = row.line.kind else { return false }
        let g = lm.glyphIndexForCharacter(at: row.range.location)
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        return rect.insetBy(dx: -4, dy: -2).contains(p)
    }

    // 自己加一个跟踪区域：窗口不是当前窗口时也能收到鼠标移动
    private var hoverArea: NSTrackingArea?
    func stopTracking() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        hoverArea = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        stopTracking()
        guard window != nil else { return }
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
        let rect = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        guard !rect.isEmpty else { return }
        let glyphs = lm.glyphRange(forBoundingRect: rect, in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let visible = (string as NSString).paragraphRange(for: chars)
        for para in paragraphs(in: visible) where para.range.length > 0 {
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

extension NoteTextView: NSTextStorageDelegate {
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range: NSRange, changeInLength delta: Int) {
        guard !restyling, mask.contains(.editedCharacters) else { return }
        // 多段粘贴、批量改格式时，旧范围尾部随字符增减移动。
        guard let old = dirty else { dirty = range; return }
        let lo = min(old.location, range.location)
        let oldEnd = NSMaxRange(old)
        let hi = max(NSMaxRange(range), oldEnd + (range.location < oldEnd ? delta : 0))
        dirty = NSRange(location: lo, length: hi - lo)
    }
}

extension NoteTextView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard !restyling, !internalEdit, !hasMarkedText() else { return }
        restyle()
        window?.invalidateCursorRects(for: self)      // ☐ 的位置变了，箭头区域跟着更新
        scheduleSave()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !restyling, !internalEdit, !hasMarkedText() else { return }
        updateTypingAttributes()
    }

    func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
        let cur = selectedRange()
        guard cur.length == 0 else { return false }
        let p = paragraph(at: cur.location)
        let pre = (NoteFormat.displayPrefix(p.line.kind) as NSString).length

        if sel == #selector(insertNewline(_:)) {
            switch p.line.kind {
            case .todo, .bullet, .number:
                // 空的列表行再按回车 → 变回正文
                if p.line.text.isEmpty {
                    replace(p.range, with: "")
                    restyle(); scheduleSave()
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
                restyle(); scheduleSave()
                return true
            case .title:
                // 标题后面回车 → 下一行是正文
                replace(NSRange(location: cur.location, length: 0), with: "\n")
                let r = NSRange(location: cur.location, length: 1)
                textStorage?.removeAttribute(Self.titleKey, range: r)
                typingAttributes = Self.attrs(for: .body, prefix: false)
                restyle(); scheduleSave()
                return true
            case .body:
                return false
            }
        }
        if sel == #selector(deleteBackward(_:)), pre > 0, cur.location == p.range.location + pre {
            // 紧跟在 ☐ • 1. 后面按删除 → 去掉格式，变回正文
            replace(NSRange(location: p.range.location, length: pre), with: "")
            restyle(); scheduleSave()
            return true
        }
        return false
    }
}
