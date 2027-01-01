import AppKit
import SwiftUI
import ServiceManagement
import Combine

enum NoteStyle: String, CaseIterable {
    case darkTop   // 深顶白纸：直角 + 深炭灰窄顶条 + 浅灰白纸面
    case sticky    // 彩色便利贴：直角 + 暖彩纸面 + 顶条
    case widget    // 桌面小组件：28pt 大圆角 + 毛玻璃风格

    var name: String {
        switch self {
        case .darkTop: return "深顶白纸"
        case .sticky: return "彩色便利贴"
        case .widget: return "桌面小组件"
        }
    }
}

/// 窗口模式
enum WindowMode: String, CaseIterable {
    case desktop   // 桌面：贴在桌面背景上，被别的窗口盖住
    case pinned    // 置顶：一直在最前面（.floating）
    case normal    // 普通：普通窗口，点别的 App 会藏到后面

    /// 设置里显示的名字
    var name: String {
        switch self {
        case .desktop: return "桌面"
        case .pinned: return "置顶"
        case .normal: return "普通"
        }
    }
}

final class WindowSettings: ObservableObject {
    static let shared = WindowSettings()

    @Published var pinned: Bool {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned"); changed.send() }
    }
    @Published var desktopMode: Bool {
        didSet { UserDefaults.standard.set(desktopMode, forKey: "desktopMode"); changed.send() }
    }
    /// 在程序坞显示图标（默认显示；关掉就只在菜单栏，像小组件一样）
    /// 半透明背景：像 Mac 桌面小组件一样能透出后面的桌面（关掉就是原来不透明的样子）
    @Published var translucent: Bool {
        didSet { UserDefaults.standard.set(translucent, forKey: "translucent"); changed.send() }
    }
    /// 小组件样式固定“跟随系统”（系统设置 → 桌面与程序坞 → 小组件样式）：实际用 1 自动 / 2 单色 / 3 全彩。
    /// 系统存的是 0 自动、1 单色、2 全彩；读不到当自动
    var resolvedWidgetColorStyle: Int {
        let sys = UserDefaults(suiteName: "com.apple.widgets")?.object(forKey: "widgetAppearance") as? Int ?? 0
        return [0: 1, 1: 2, 2: 3][sys] ?? 1
    }
    /// 允许 AI / 外部程序通过本机入口操控（MCP 等）
    @Published var allowAPI: Bool {
        didSet { UserDefaults.standard.set(allowAPI, forKey: "allowAPI") }
    }
    @Published var showInDock: Bool {
        didSet { UserDefaults.standard.set(showInDock, forKey: "showInDock"); dockChanged.send() }
    }
    /// Today窗口自己的固定方式（和计划窗口分开选）
    @Published var noteMode: WindowMode {
        didSet { UserDefaults.standard.set(noteMode.rawValue, forKey: "noteWindowMode"); changed.send() }
    }
    /// 缩小成什么样：一条标签栏，或一个小圆（所有窗口一起）
    @Published var collapseStyle: CollapseStyle {
        didSet { UserDefaults.standard.set(collapseStyle.rawValue, forKey: "collapseStyle"); changed.send() }
    }
    /// 便签窗口的缩小样式：和计划窗口分开选
    @Published var noteCollapseStyle: CollapseStyle {
        didSet { UserDefaults.standard.set(noteCollapseStyle.rawValue, forKey: "noteCollapseStyle"); changed.send() }
    }
    /// 勾选完成任务时的彩花/五彩纸屑特效（默认开启，可在设置里关闭）
    @Published var confettiEnabled: Bool {
        didSet { UserDefaults.standard.set(confettiEnabled, forKey: "confettiEnabled") }
    }
    /// 便签样式：深顶白纸 / 彩色便利贴 / 桌面小组件
    @Published var noteStyle: NoteStyle {
        didSet { UserDefaults.standard.set(noteStyle.rawValue, forKey: "noteStyle"); changed.send() }
    }
    let changed = PassthroughSubject<Void, Never>()
    let dockChanged = PassthroughSubject<Void, Never>()

    var mode: WindowMode { desktopMode ? .desktop : (pinned ? .pinned : .normal) }
    /// 计划窗口的显示方式（桌面 / 置顶 / 普通），设置里一个选项管三种
    var planMode: WindowMode {
        get { mode }
        set {
            desktopMode = newValue == .desktop
            if newValue != .desktop { pinned = newValue == .pinned }
        }
    }

    private init() {
        UserDefaults.standard.register(defaults: ["pinned": true, "desktopMode": false, "showInDock": true,
                                                  "allowAPI": true, "confettiEnabled": true])
        allowAPI = UserDefaults.standard.bool(forKey: "allowAPI")
        confettiEnabled = UserDefaults.standard.bool(forKey: "confettiEnabled")
        translucent = UserDefaults.standard.bool(forKey: "translucent")
        pinned = UserDefaults.standard.bool(forKey: "pinned")
        showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        desktopMode = UserDefaults.standard.bool(forKey: "desktopMode")
        let planStyle = CollapseStyle(rawValue: UserDefaults.standard.string(forKey: "collapseStyle") ?? "") ?? .circle
        collapseStyle = planStyle
        // 以前只有一个设置：便签先沿用它
        noteCollapseStyle = CollapseStyle(rawValue: UserDefaults.standard.string(forKey: "noteCollapseStyle") ?? "") ?? planStyle
        let rawStyle = UserDefaults.standard.string(forKey: "noteStyle") ?? ""
        noteStyle = NoteStyle(rawValue: rawStyle) ?? (rawStyle == "classic" ? .sticky : .darkTop)
        // 第一次用便签：跟计划窗口当时的固定方式一样，之后各管各的
        let pinnedNow = UserDefaults.standard.bool(forKey: "pinned"), deskNow = UserDefaults.standard.bool(forKey: "desktopMode")
        noteMode = WindowMode(rawValue: UserDefaults.standard.string(forKey: "noteWindowMode") ?? "")
            ?? (deskNow ? .desktop : (pinnedNow ? .pinned : .normal))
    }
}

/// 开机启动（macOS 13+ 的 SMAppService）
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("DailyPlan 开机启动设置失败：\(error.localizedDescription)")
        }
        // 只有系统真的允许了才记下位置：在系统设置里关着时，系统不让改登记，等打开后下次启动再按新位置登记
        let ok = on && SMAppService.mainApp.status == .enabled
        UserDefaults.standard.set(ok ? Bundle.main.bundlePath : nil, forKey: pathKey)
    }

    private static let pathKey = "loginItemPath"

    /// 启动时登记开机启动。App 挪了位置（比如从项目文件夹挪到“应用程序”）：
    /// 系统还记着旧位置，光再登记一次不会改，所以先取消再按现在的位置重新登记。
    /// 在系统设置的“登录项”里被关掉时系统不让改，只照常登记一次（不反复取消再登记，免得一直弹通知）
    static func registerAtCurrentLocation() {
        let here = Bundle.main.bundlePath
        if SMAppService.mainApp.status == .enabled, UserDefaults.standard.string(forKey: pathKey) != here {
            try? SMAppService.mainApp.unregister()
        }
        set(true)
    }
}

/// 能接收键盘输入的浮动面板
final class PlanPanel: NSPanel {
    /// 这个窗口用哪套底色（计划书 / 便签，见 WidgetLook.swift）
    var backdrop = Backdrop.plan
    var isNote = false
    /// 收起/展开动画期间窗口临时扩大为透明舞台，隐藏 AppKit 底层玻璃交由 SwiftUI 单一视图做 120Hz 弹簧形变
    var isMorphing = false
    weak var glassView: NSView?
    weak var tintView: NSView?
    override var canBecomeKey: Bool { true }
    /// 半透明（小组件样式）时不当“主窗口”：一变成当前窗口，系统就把玻璃切成全透的样子
    override var canBecomeMain: Bool { !WindowSettings.shared.translucent }

    /// 缩小成一条的状态
    var collapseState: PanelState?

    /// 便签窗口：点到文字以外的地方（空白、边框、按钮）就结束打字，光标不再闪
    var endsTypingOnOtherClick = false

    // 仅今天组件提供这个区域，按实际排版计算，避开右侧控制点。
    weak var todayHandle: NSView?
    private struct WeakView { weak var view: NSView? }
    private var dragHandles: [WeakView] = []

    func addDragHandle(_ view: NSView) {
        dragHandles.removeAll { $0.view == nil || $0.view === view }
        dragHandles.append(WeakView(view: view))
    }

    func isTodayHandle(_ point: NSPoint) -> Bool {
        guard let handle = todayHandle, handle.window === self,
              collapseState?.collapsed != true, !handle.isHiddenOrHasHiddenAncestor else { return false }
        let rect = handle.convert(handle.bounds, to: nil)
        return point.x >= 0 && point.x < rect.maxX && point.y >= rect.minY && point.y <= frame.height
    }

    private func isDragHandle(_ point: NSPoint) -> Bool {
        guard collapseState?.collapsed != true else { return false }
        if isTodayHandle(point) { return true }
        dragHandles.removeAll { $0.view == nil }
        return dragHandles.contains { entry in
            guard let v = entry.view, v.window === self, !v.isHiddenOrHasHiddenAncestor else { return false }
            return v.convert(v.bounds, to: nil).contains(point)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        // 按在边上的调大小细条：直接交给细条。不然贴着最边上那 3 点会先被系统拿走，
        // 系统在 App 不是当前在用的时候不调大小，结果要么没反应、要么挪了窗口
        if event.type == .leftMouseDown, let cv = contentView, let sv = cv.superview,
           let h = cv.hitTest(sv.convert(event.locationInWindow, from: nil)) as? ResizeHandle {
            h.mouseDown(with: event)
            return
        }
        // 缩小成一条时：按住这一条就能拖着走；双击放大；右边的放大按钮照常能点
        // 小圆：按住拖着走，点一下（没拖动）就放大
        if event.type == .leftMouseDown, let st = collapseState, st.isCircle {
            trackPanelDrag(from: event) { st.expand() }
            return
        }
        if event.type == .leftMouseDown, let st = collapseState, st.collapsed {
            let x = event.locationInWindow.x
            if x < frame.width - 44 {
                if event.clickCount >= 2 { st.expand() } else { performDrag(with: event) }
                return
            }
        }
        // Control 点按和右键留给标题的快捷菜单。单击标题不激活应用。
        if event.type == .leftMouseDown, !event.modifierFlags.contains(.control),
           isDragHandle(event.locationInWindow) {
            trackPanelDrag(from: event)
            return
        }
        if endsTypingOnOtherClick, event.type == .leftMouseDown,
           let tv = firstResponder as? NSTextView, let cv = contentView {
            let p = cv.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
            let hit = cv.hitTest(p)
            let area: NSView = tv.enclosingScrollView ?? tv
            if hit == nil || !(hit!.isDescendant(of: area)) {
                makeFirstResponder(nil)
            }
        }
        super.sendEvent(event)
    }

    /// 自己跟着鼠标挪窗口：这样能分清“拖动”和“点一下”
    private func trackPanelDrag(from down: NSEvent, click: (() -> Void)? = nil) {
        let start = convertPoint(toScreen: down.locationInWindow)
        let origin = frame.origin
        var moved = false
        while let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = convertPoint(toScreen: e.locationInWindow)
            let dx = now.x - start.x, dy = now.y - start.y
            if !moved && hypot(dx, dy) > 3 { moved = true }
            if moved { setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy)) }
            if e.type == .leftMouseUp {
                if !moved { click?() }
                return
            }
        }
    }

    // 半透明时：不管点没点中，玻璃都按“没被点中”的磨砂样子画。
    // 系统会在窗口被点中（变成当前窗口）时把玻璃切成清透的样子，这几个是系统问“要不要画成点中样子”的地方。
    // 不透明模式照原样交给系统。这些是系统内部的问法，以后系统不再问了也只是不起作用，不会出错。
    @objc func _hasActiveAppearance() -> Bool { lookAnswer("_hasActiveAppearance") }

    /// 没窗框时窗口外形的圆角（0 = 系统默认）。系统按这个外形画阴影、做背后的模糊，
    /// 便签直角模式：不用系统或小组件的圆角遮罩
    var squareCorners = false {
        didSet {
            guard squareCorners != oldValue else { return }
            refreshShape()
        }
    }

    /// 不设的话系统用自己的小圆角，和玻璃的大圆角对不上，四角会多出一圈深色的边
    var shapeRadius: CGFloat = 0 {
        didSet {
            guard shapeRadius != oldValue else { return }
            let sel = NSSelectorFromString("_cornerMaskChanged")
            if responds(to: sel) { perform(sel) }
            invalidateShadow()
        }
    }
    func refreshShape() {
        let sel = NSSelectorFromString("_cornerMaskChanged")
        if responds(to: sel) { perform(sel) }
        invalidateShadow()
    }

    func enterMorphStage(union: NSRect) {
        isMorphing = true
        setResizeHandlesHidden(true)
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        squareCorners = true
        hasShadow = false
        glassView?.isHidden = true
        tintView?.isHidden = true
        contentView?.layer?.cornerRadius = 0
        contentView?.layer?.masksToBounds = false
        WindowBlur.set(self, radius: 0)
        setFrame(union, display: true)
    }

    func setResizeHandlesHidden(_ hidden: Bool) {
        for v in contentView?.subviews ?? [] where v is ResizeHandle {
            v.isHidden = hidden
        }
    }
    @objc func _cornerMask() -> NSImage? {
        if squareCorners && collapseState?.collapsed != true && collapseState?.isCircle != true {
            let img = NSImage(size: NSSize(width: 3, height: 3), flipped: false) { rect in
                NSColor.black.setFill()
                rect.fill()
                return true
            }
            img.capInsets = NSEdgeInsets(top: 1, left: 1, bottom: 1, right: 1)
            img.resizingMode = .stretch
            return img
        }
        guard shapeRadius > 0 else {
            let sel = NSSelectorFromString("_cornerMask")
            guard let m = class_getInstanceMethod(NSPanel.self, sel) else { return nil }
            typealias Original = @convention(c) (AnyObject, Selector) -> NSImage?
            return unsafeBitCast(method_getImplementation(m), to: Original.self)(self, sel)
        }
        // 连续圆角比同样半径的圆弧拐得更长（约 1.53 倍），四角留够；缩成小圆时就是正圆
        let round = collapseState?.isCircle != true
        let r = shapeRadius, cap = round ? ceil(r * 1.6) : r, side = cap * 2 + 1
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let l = CALayer()
            l.bounds = rect; l.cornerRadius = r; l.cornerCurve = round ? .continuous : .circular
            l.backgroundColor = NSColor.black.cgColor; l.masksToBounds = true
            l.render(in: ctx)
            return true
        }
        img.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        img.resizingMode = .stretch
        return img
    }
    @objc func _hasKeyAppearance() -> Bool { lookAnswer("_hasKeyAppearance") }
    @objc func _hasMainAppearance() -> Bool { lookAnswer("_hasMainAppearance") }

    /// 没有窗框时，系统只在 App 是当前在用的、或窗口钉在最前面时，才让贴边那 3 点调大小（还会告诉系统那里“按住能挪窗口”）。
    /// 这里告诉系统：能调大小就一直让调（缩小成一条 / 小圆时不让）。同样是系统内部的问法，以后不问了也不会出错
    @objc func _shouldShowResizeCursor() -> Bool {
        if !styleMask.contains(.titled), styleMask.contains(.resizable), collapseState?.collapsed != true { return true }
        let sel = NSSelectorFromString("_shouldShowResizeCursor")
        guard let m = class_getInstanceMethod(NSPanel.self, sel) else { return false }
        typealias Original = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method_getImplementation(m), to: Original.self)(self, sel)
    }

    private func lookAnswer(_ name: String) -> Bool {
        if WindowSettings.shared.translucent { return false }
        // 不透明：调用系统原本的做法
        let sel = NSSelectorFromString(name)
        guard let m = class_getInstanceMethod(NSPanel.self, sel) else { return isKeyWindow }
        typealias Original = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method_getImplementation(m), to: Original.self)(self, sel)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) var shared: AppDelegate!

    var panel: PlanPanel!
    private(set) var libraryWindow: NSWindow?
    private let libraryVisibleKey = "libraryVisible"
    private let widgetHiddenKey = "todayWidgetHidden"

    @objc func showLibrary() { presentLibrary(activate: true) }

    private func presentLibrary(activate: Bool) {
        PlanStore.shared.refreshToday()
        if libraryWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 890, height: 610),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "每日计划 · 书架"
            window.isReleasedWhenClosed = false
            window.isMovableByWindowBackground = true
            window.delegate = self
            window.minSize = NSSize(width: 710, height: 490)
            let host = NSHostingView(rootView: BookshelfWindow()
                .environmentObject(PlanStore.shared)
                .environmentObject(WindowSettings.shared))
            host.sizingOptions = []
            window.contentView = host
            if !window.setFrameUsingName("DailyPlanLibrary") { window.center() }
            window.setFrameAutosaveName("DailyPlanLibrary")
            libraryWindow = window
        }
        if UserDefaults.standard.object(forKey: libraryVisibleKey) as? Bool != true {
            UserDefaults.standard.set(true, forKey: libraryVisibleKey)
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            if libraryWindow?.isMiniaturized == true { libraryWindow?.deminiaturize(nil) }
            libraryWindow?.makeKeyAndOrderFront(nil)
        } else {
            libraryWindow?.orderFront(nil)
        }
        if panel.isVisible && modeOf(panel) == .normal && panel.frame.intersects(libraryWindow?.frame ?? .zero) {
            panel.orderFrontRegardless()
        }
    }

    func openInLibrary(_ plan: Plan) {
        let store = PlanStore.shared
        if store.currentPlanID != plan.id { store.currentPlanID = plan.id }
        showLibrary()
        NotificationCenter.default.post(name: .showPlanToday, object: plan.id)
    }

    func hideWidget() {
        hiddenForFullScreen.remove(ObjectIdentifier(panel))
        panel.orderOut(nil)
        UserDefaults.standard.set(true, forKey: widgetHiddenKey)
    }
    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()
    private var extraWindows: [NSWindow] = []
    /// 单独弹出的书窗口：书 id → 窗口
    private var bookPanels: [UUID: PlanPanel] = [:]
    /// Today的窗口（和主窗口一样能钉住、贴桌面、半透明）
    private(set) var notePanel: PlanPanel?
    private(set) var regularPanels: [String: PlanPanel] = [:]
    let noteWindowsChanged = PassthroughSubject<Void, Never>()
    private var allPanels: [PlanPanel] {
        [panel, notePanel].compactMap { $0 } + Array(regularPanels.values) + Array(bookPanels.values)
    }
    func isNotePanel(_ p: NSWindow) -> Bool { (p as? PlanPanel)?.isNote == true || p === notePanel || regularPanels.values.contains { $0 === p } }
    func applicationWillTerminate(_ notification: Notification) {
        NoteTextView.flushAll()
        PlanStore.shared.flushProgress()
        let store = RegularNoteStore.shared
        store.retrySave()
    }
    /// 因为别的 App 全屏而临时藏起来的窗口（退出全屏后再放回来；你自己关掉的不在这里，不会被放回来）
    private var hiddenForFullScreen = Set<ObjectIdentifier>()
    private func applyBehavior(to p: PlanPanel) {
        // .fullScreenNone：别的 App 全屏时不进全屏画面，免得闪一帧才被 spaceChanged 藏掉
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenNone]
        b.insert(.stationary) // 显示桌面时保持原位
        if modeOf(p) == .desktop { b.insert(.ignoresCycle) }
        if p.collectionBehavior != b { p.collectionBehavior = b }
    }
    private func modeOf(_ p: PlanPanel) -> WindowMode {
        isNotePanel(p) ? WindowSettings.shared.noteMode : WindowSettings.shared.mode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        BackgroundCursor.enable()
        applyDock(show: false)
        makePanel()
        if UserDefaults.standard.object(forKey: libraryVisibleKey) as? Bool ?? true {
            presentLibrary(activate: false)
        }
        makeStatusItem()
        restoreBookWindows()
        if UserDefaults.standard.bool(forKey: Self.noteOpenKey) { openNoteWindow() }   // 上次开着便签，接着开
        restoreRegularNotes()
        LocalAPI.shared.start()

        // 书被删了 → 关掉它的单独窗口
        PlanStore.shared.$plans
            .receive(on: RunLoop.main)
            .sink { [weak self] plans in
                let ids = Set(plans.map(\.id))
                for id in self?.bookPanels.keys.filter({ !ids.contains($0) }) ?? [] { self?.closeBookWindow(id) }
            }
            .store(in: &bag)

        WindowSettings.shared.changed
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.applyMode() }
            .store(in: &bag)

        // 点具体事项弹出的详情框：窗口贴在桌面（或是普通窗口）时，弹框跟着窗口在很低的一层，会被桌面小组件、别的窗口挡住。
        // 弹出来时把整个窗口临时提到最前面（弹框还连着窗口，跟着走）；关掉后窗口回原来那层。
        // 小组件样式下 App 一直在后台，系统不会因为点了外面就关掉弹框，所以自己听鼠标：点到弹框外面就关
        NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: .main) { [weak self] n in
            guard let pop = n.object as? NSPopover else { return }
            DispatchQueue.main.async {
                guard let self, let w = pop.contentViewController?.view.window, let parent = w.parent,
                      parent.level < .floating else { return }
                parent.level = .floating
                let closeIfOutside: (NSEvent) -> Void = { [weak pop, weak w] e in
                    guard let pop, let w, pop.isShown else { return }
                    let pt = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? NSEvent.mouseLocation
                    if !w.frame.contains(pt) { pop.performClose(nil) }
                }
                self.popoverMonitors[ObjectIdentifier(pop)] = [
                    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { closeIfOutside($0) } as Any,
                    NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { closeIfOutside($0); return $0 } as Any]
            }
        }
        NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let pop = n.object as? NSPopover,
                  let ms = self.popoverMonitors.removeValue(forKey: ObjectIdentifier(pop)) else { return }
            ms.forEach(NSEvent.removeMonitor)
            self.applyMode()          // 窗口回到原来那层（贴在桌面 / 普通）
        }

        // 系统换浅色 / 深色（早上 / 晚上自动换）：玻璃的底色跟着换
        appearanceObs = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.applyMode() }
        }
        WindowSettings.shared.dockChanged
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.applyDock(show: true) }
            .store(in: &bag)

        // 默认开机启动；每次启动都按当前 App 位置重新登记（挪到“应用程序”后也能跟着走）
        if !UserDefaults.standard.bool(forKey: "loginItemUserDisabled") {
            LoginItem.registerAtCurrentLocation()
        }

        // 别的 App 全屏（比如看视频）时把窗口藏起来，退出全屏再放回来
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)

        // 日期、时钟或时区改变才校正。睡醒时也校正，避免错过午夜。
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { _ in PlanStore.shared.refreshToday() }
                .store(in: &bag)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .sink { _ in
                NoteTextView.flushAll()
                PlanStore.shared.flushProgress()
            }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { _ in PlanStore.shared.flushProgress() }
            .store(in: &bag)
        PlanStore.shared.refreshToday()
        // 等同一轮计划与进度修改完成后，再检查顺延和提醒。
        PlanStore.shared.$plans.dropFirst().map { _ in () }
            .merge(with: PlanStore.shared.$progress.dropFirst().map { _ in () })
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { _ in PlanStore.shared.refreshToday() }
            .store(in: &bag)
        #if DEBUG
        // 调试：-collapseTest collapse（启动后都缩小）/ cycle（缩小再放大）
        if let ct = UserDefaults.standard.string(forKey: "collapseTest") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                for p in self?.allPanels ?? [] { p.collapseState?.collapse() }
                if ct == "cycle" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        for p in self?.allPanels ?? [] { p.collapseState?.expand() }
                    }
                }
            }
        }
        // 调试用：-snapshot /path.png [-snapshotTab 1] 把窗口存成图片后退出
        let tm = UserDefaults.standard.integer(forKey: "timerStart")
        if tm > 0 { StudyTimer.shared.start(minutes: tm) }   // 调试：-timerStart 25
        if let path = UserDefaults.standard.string(forKey: "snapshot") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let v = self?.panel.contentView,
                      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                // 单独的书窗口存成 path-book1.png …
                for (i, p) in (self?.bookPanels.values.map { $0 } ?? []).enumerated() {
                    guard let bv = p.contentView, let r = bv.bitmapImageRepForCachingDisplay(in: bv.bounds) else { continue }
                    bv.cacheDisplay(in: bv.bounds, to: r)
                    try? r.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-book\(i + 1).png")))
                }
                NSApp.terminate(nil)
            }
        }
        #endif
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            PlanStore.shared.refreshToday()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibrary()
        return true
    }

    // MARK: - 浮动窗口

    private func makePanel() {
        panel = makeFloatingPanel(title: "每日计划", autosave: "DailyPlanPanel", offset: 0,
                                  root: TodayWidget())
        applyMode()
        if !UserDefaults.standard.bool(forKey: widgetHiddenKey) { panel.orderFrontRegardless() }
    }

    /// 浮动窗口的公共做法：主窗口和每本书的单独窗口都用它
    private func makeFloatingPanel<V: View>(title: String, autosave: String, offset: CGFloat, root: V,
                                            size: NSSize = WidgetSize.large,
                                            icon: String = "calendar",
                                            minSize: NSSize = WidgetSize.small,
                                            backdrop: Backdrop = .plan,
                                            isNote: Bool = false) -> PlanPanel {
        let p = PlanPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: Self.panelMask,
            backing: .buffered, defer: false)
        p.title = title
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false          // 切到别的 App 时不藏起来
        p.isReleasedWhenClosed = false
        p.minSize = minSize
        p.backdrop = backdrop            // 最底层的玻璃底色也用这个窗口自己的那套（计划书 / 便签分开）
        p.isNote = isNote
        p.delegate = self
        // 能缩小成一条（钉在最前面时不挡东西）
        let state = PanelState(title: title, icon: icon, autosave: autosave, normalMinSize: minSize)
        state.panel = p
        p.collapseState = state
        state.onShapeChange = { [weak self, weak p] in if let p { self?.applyLook(to: p) } }
        // 最底下一层是玻璃（半透明时显示，像桌面小组件），上面放 SwiftUI 界面
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        // 玻璃下面一层底色：自己定模糊程度时，系统只模糊有颜色的地方，所以这层一直有一点点颜色
        let tintView = NSView(frame: container.bounds)
        tintView.autoresizingMask = [.width, .height]
        tintView.identifier = Self.tintID
        tintView.wantsLayer = true
        tintView.layer?.masksToBounds = true
        container.addSubview(tintView)
        let glass = Self.makeGlass()
        glass.frame = container.bounds
        glass.autoresizingMask = [.width, .height]
        glass.identifier = Self.glassID
        container.addSubview(glass)
        let host = NSHostingView(
            rootView: CollapsibleRoot(state: state, content: root)
                .environment(\.backdrop, backdrop)
                .environment(\.isNotePanel, isNote)
                .environmentObject(PlanStore.shared)
                .environmentObject(WindowSettings.shared))
        host.sizingOptions = []          // 窗口大小自己管（缩小成一条时不被里面内容的最小高度撑开）
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        p.tintView = tintView
        p.glassView = glass
        p.contentView = container
        // 没有窗框（半透明）时四边四角加上调大小的细条（见 ResizeHandle）
        ResizeHandle.install(in: container)
        applyLook(to: p)

        // 位置：记住用户拖到的位置；第一次默认放右上角（单独窗口往左错开，不叠在主窗口上）
        if !p.setFrameUsingName(autosave) {
            if let screen = NSScreen.main {
                let v = screen.visibleFrame
                p.setFrameOrigin(NSPoint(x: v.maxX - size.width - 16 - offset, y: v.maxY - size.height - 16))
            }
        }
        p.setFrameAutosaveName(autosave)
        // 以前存下的大小不是小组件尺寸的话，打开时吸到最近的一种（缩着的窗口放大时再说）
        if UserDefaults.standard.string(forKey: "collapsedFrame-\(autosave)") == nil {
            // 上一版用的是 iPhone 的尺寸，换成对应的 Mac 小组件尺寸
            let old: [NSSize: NSSize] = [NSSize(width: 170, height: 170): WidgetSize.small, NSSize(width: 364, height: 170): WidgetSize.medium,
                                         NSSize(width: 364, height: 382): WidgetSize.large, NSSize(width: 772, height: 382): WidgetSize.extraLarge]
            var f = p.frame
            if let n = old[f.size] { f.origin.y = f.maxY - n.height; f.size = n }
            p.setFrame(WidgetSize.snap(f, keepRight: false, keepTop: true), display: false)
        }
        state.restore()                  // 上次退出时是缩小的，接着缩小
        return p
    }

    // MARK: - 每本书单独一个窗口

    private static let openBooksKey = "openBookWindows"

    func openBookWindow(_ id: UUID) {
        if let p = bookPanels[id] {
            NSApp.activate(ignoringOtherApps: true)
            p.makeKeyAndOrderFront(nil)
            return
        }
        guard let plan = PlanStore.shared.plans.first(where: { $0.id == id }) else { return }
        let p = makeFloatingPanel(title: plan.name, autosave: "DailyPlanBook-\(id.uuidString)",
                                  offset: CGFloat(bookPanels.count + 1) * 376,
                                  root: BookWindowView(planID: id), icon: "book.closed")
        bookPanels[id] = p
        applyMode(to: p)
        p.orderFrontRegardless()
        saveOpenBooks()
    }

    // MARK: - Today窗口

    private static let noteOpenKey = "noteWindowOpen"

    /// 打开Today窗口（已经开着就拿到前面来）
    func openNoteWindow() {
        if let p = notePanel {
            if p.collapseState?.collapsed == true { p.collapseState?.expand() }
            hiddenForFullScreen.remove(ObjectIdentifier(p))
            p.orderFrontRegardless()
            return
        }
        let p = makeFloatingPanel(title: "Today", autosave: "DailyPlanNote", offset: 376,
                                  root: DailyNoteWindowView(), size: WidgetSize.large,
                                  icon: "note.text", backdrop: .note, isNote: true)
        p.endsTypingOnOtherClick = true
        notePanel = p
        noteWindowsChanged.send()
        applyMode(to: p)
        p.orderFrontRegardless()
        UserDefaults.standard.set(true, forKey: Self.noteOpenKey)
        rebuildMenu()
    }

    private func disposePanel(_ p: PlanPanel) {
        hiddenForFullScreen.remove(ObjectIdentifier(p))
        p.makeFirstResponder(nil)
        NoteTextView.flushAll(in: p)
        p.delegate = nil
        p.close()
        p.contentView = nil
        p.collapseState = nil
    }

    func closeNoteWindow() {
        guard let p = notePanel else { return }
        notePanel = nil
        noteWindowsChanged.send()
        disposePanel(p)
        UserDefaults.standard.set(false, forKey: Self.noteOpenKey)
        rebuildMenu()
    }

    // MARK: - 普通便签。窗口的开关和位置不写进正文文件。
    private static let openNotesKey = "openRegularNoteIDs"
    private weak var managerWindow: NSWindow?

    private func restoreRegularNotes() {
        let defaults = UserDefaults.standard
        let ids = defaults.stringArray(forKey: Self.openNotesKey)
            ?? (defaults.bool(forKey: "regularNoteWindowOpen") ? ["regular"] : [])
        for id in ids where RegularNoteStore.shared.find(id) != nil {
            openRegularNoteWindow(id, restoring: true)
        }
    }

    private func syncNoteWindows() {
        UserDefaults.standard.set(regularPanels.keys.sorted(), forKey: Self.openNotesKey)
        noteWindowsChanged.send()
        rebuildMenu()
    }

    func newRegularNote() {
        guard let note = RegularNoteStore.shared.create() else { showNoteManager(); return }
        openRegularNoteWindow(note.id)
        editNote(note)
    }

    func openRegularNoteWindow(_ id: String, restoring: Bool = false) {
        guard let note = RegularNoteStore.shared.find(id) else { return }
        if let p = regularPanels[id] {
            hiddenForFullScreen.remove(ObjectIdentifier(p))
            if !restoring, p.collapseState?.collapsed == true { p.collapseState?.expand() }
            p.orderFrontRegardless()
            return
        }
        let size = WidgetSize.large
        let p = makeFloatingPanel(title: note.title, autosave: note.frameName, offset: 0,
                                  root: RegularNoteWindowView(id: id), size: size,
                                  icon: "note", backdrop: .note, isNote: true)
        if UserDefaults.standard.string(forKey: "NSWindow Frame " + note.frameName) == nil,
           let area = NSScreen.main?.visibleFrame {
            // 只给新窗口选位置，不移动已经摆好的窗口。
            let cols = max(1, Int(area.width / (size.width + 16)))
            let rows = max(1, Int(area.height / (size.height + 16)))
            let used = allPanels.map(\.frame)
            let slots = cols * rows
            var origin = area.origin
            for index in 0..<slots {
                let slot = (index + 2) % slots
                origin = NSPoint(x: area.maxX - CGFloat(slot % cols + 1) * (size.width + 16),
                                 y: area.maxY - CGFloat(slot / cols + 1) * (size.height + 16))
                if !used.contains(where: { $0.intersects(NSRect(origin: origin, size: size)) }) { break }
                if index == slots - 1 {
                    let shift = CGFloat((regularPanels.count + 1) % 8) * 22
                    origin = NSPoint(x: max(area.minX, area.maxX - size.width - 16 - shift),
                                     y: max(area.minY, area.maxY - size.height - 16 - shift))
                }
            }
            p.setFrameOrigin(origin)
        }
        p.endsTypingOnOtherClick = true
        regularPanels[id] = p
        updateNoteTitle(note)
        applyMode(to: p)
        if !restoring, p.collapseState?.collapsed == true { p.collapseState?.expand() }
        p.orderFrontRegardless()
        if !restoring { syncNoteWindows() }
    }

    func updateNoteTitle(_ note: RegularNote) {
        guard let p = regularPanels[note.id] else { return }
        p.title = note.title
        p.collapseState?.title = note.title
        p.collapseState?.noteColor = note.color.tint
    }

    func closeRegularNoteWindow(_ id: String) {
        guard let p = regularPanels.removeValue(forKey: id) else { return }
        disposePanel(p)
        syncNoteWindows()
    }

    func closeRegularNotes() {
        for id in Array(regularPanels.keys) { closeRegularNoteWindow(id) }
    }

    func showNoteManager() {
        NoteTextView.flushAll()
        if let w = managerWindow {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            return
        }
        openWindow(title: "便签管理", size: NSSize(width: 410, height: 470)) { _ in NoteManager() }
        managerWindow = extraWindows.last
        managerWindow?.minSize = NSSize(width: 350, height: 330)
    }

    func editNote(_ note: RegularNote) {
        openWindow(title: "便签标题与颜色", size: NSSize(width: 320, height: 164)) { close in
            NoteProperties(note: note, close: close)
        }
    }

    func closeBookWindow(_ id: UUID) {
        guard let p = bookPanels.removeValue(forKey: id) else { return }
        disposePanel(p)
        saveOpenBooks()
    }

    private func saveOpenBooks() {
        UserDefaults.standard.set(bookPanels.keys.map(\.uuidString), forKey: Self.openBooksKey)
    }

    /// 上次开着的单独窗口，重启后接着开
    private func restoreBookWindows() {
        let ids = (UserDefaults.standard.stringArray(forKey: Self.openBooksKey) ?? []).compactMap(UUID.init)
        for id in ids { openBookWindow(id) }
    }

    func applyMode() {
        for p in allPanels { p.collapseState?.restyle(); applyMode(to: p) }
        rebuildMenu()
    }

    private var appearanceObs: NSKeyValueObservation?
    private var popoverMonitors: [ObjectIdentifier: [Any]] = [:]

    private static let glassID = NSUserInterfaceItemIdentifier("DailyPlanGlass")
    private static let tintID = NSUserInterfaceItemIdentifier("DailyPlanGlassTint")

    /// 玻璃：macOS 26 起用系统的“清透玻璃”（和桌面小组件一样），更早的系统退回深色毛玻璃
    private static func makeGlass() -> NSView {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.style = .clear
            g.cornerRadius = WidgetSize.cornerRadius
            // 点住、拖动窗口时不要切成“按下去”的玻璃效果，保持和平时一样
            // effectIsInteractive 是 macOS 27 才有的属性，旧版 Xcode 的 SDK 里没有；用运行时判断的写法，新旧 Xcode 都能编译
            let setter = NSSelectorFromString("setEffectIsInteractive:")
            if g.responds(to: setter) { g.setValue(false, forKey: "effectIsInteractive") }
            // 系统玻璃背后太糊（和桌面小组件不一样）：能自己定模糊程度时，玻璃只留亮边，模糊交给 WindowBlur
            if WindowBlur.available, g.responds(to: NSSelectorFromString("set_variant:")) { g.setValue(15, forKey: "_variant") }
            return g
        }
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.wantsLayer = true
        v.layer?.cornerRadius = WidgetSize.cornerRadius
        v.layer?.cornerCurve = .continuous
        v.layer?.masksToBounds = true
        return v
    }

    /// 带 nonactivatingPanel：点窗口不会抢走正在用的 App（这个只能在创建窗口时设）。
    /// 不要系统窗框（半透明、不透明都一样，不出现系统的红黄绿按钮）：带标题栏的窗口被点中时，系统会在外面加一层自己的玻璃窗框，看起来整个变成玻璃。
    /// 小组件没有窗框，所以这里也去掉（照样能拖动、调大小、打字）
    private static let panelMask: NSWindow.StyleMask = [.borderless, .resizable, .nonactivatingPanel]

    private func applyLook(to p: PlanPanel) {
        guard !p.isMorphing else { return }
        let on = WindowSettings.shared.translucent
        /// 系统现在是不是深色外观
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let circle = p.collapseState?.isCircle == true
        p.isMovableByWindowBackground = true
        // 缩小时把调大小的细条藏起来：藏 / 显示会让系统重新算“哪里按住能挪窗口”。
        // 不然缩小时边上被算成“能挪窗口”，放大后系统还按旧的算，按在边上就去挪窗口了，调不了大小
        let collapsedNow = p.collapseState?.collapsed == true
        for v in p.contentView?.subviews ?? [] where v is ResizeHandle { v.isHidden = collapsedNow }
        let squareNote = isNotePanel(p) && WindowSettings.shared.noteStyle != .widget
        let isSquarePaper = squareNote && !collapsedNow && !circle
        // 缩成小圆圈时直接由 SwiftUI 渲染与形变动画完全一致的毛玻璃圆球，避免末帧切换 NSGlassEffectView 闪屏
        let useGlass = on && !isSquarePaper && !circle
        p.squareCorners = isSquarePaper
        let normalRadius: CGFloat = isSquarePaper ? 0 : WidgetSize.cornerRadius
        // 缩成一条时圆角不能超过一半高度，不然两头会变尖
        let radius: CGFloat = circle ? PanelState.circleSize / 2 : collapsedNow ? PanelState.barHeight / 2 : normalRadius
        // 贴在桌面的半透明窗口不要投影：系统桌面小组件没有投影，有投影会沿着圆角画出一圈硬的深色细边
        p.hasShadow = !on || isSquarePaper
        // 小组件样式：只有点到输入框才接收键盘；点按钮、打勾、拖动都不会变成当前窗口，玻璃保持小组件的样子
        p.becomesKeyOnlyIfNeeded = on
        if on, p.isKeyWindow { p.resignKey() }
        // 不透明也没有窗框，和半透明外形一样，只差底色（见 WindowBackground）；圆角在这里切
        p.isOpaque = false
        p.backgroundColor = .clear
        p.contentView?.wantsLayer = true
        p.contentView?.layer?.cornerCurve = circle ? .circular : .continuous
        p.contentView?.layer?.cornerRadius = !useGlass && !circle ? radius : 0
        p.contentView?.layer?.masksToBounds = !useGlass && !circle
        // 纸面便签（深顶白纸 / 彩色便利贴）固定浅色外观配深色字；半透明窗口（含小圆球）统一浅色字
        p.appearance = isSquarePaper ? NSAppearance(named: .aqua) : ((useGlass || (on && circle)) && !dark ? NSAppearance(named: .darkAqua) : nil)
        if let glass = p.glassView {
            glass.isHidden = !useGlass
            let tint = p.backdrop.tint(dark: dark)
            p.shapeRadius = radius
            p.refreshShape()
            let ownBlur: Bool = {
                guard #available(macOS 26.0, *), let g = glass as? NSGlassEffectView, WindowBlur.available,
                      g.responds(to: NSSelectorFromString("_variant")) else { return false }
                return (g.value(forKey: "_variant") as? Int) == 15
            }()
            let tintView = p.tintView
            tintView?.isHidden = !(useGlass && ownBlur)
            if useGlass && ownBlur {
                // 亮边用系统玻璃，底色和模糊自己来（模糊轻一点，跟桌面小组件一样能看出后面的东西）
                if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView {
                    g.tintColor = nil
                    g.cornerRadius = radius
                }
                tintView?.layer?.cornerRadius = radius
                tintView?.layer?.cornerCurve = circle ? .circular : .continuous
                tintView?.layer?.backgroundColor = p.backdrop.blurBase(tint).cgColor
                WindowBlur.set(p, radius: p.backdrop.blurRadius(dark: dark))
            } else if useGlass {
                if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView {
                    g.tintColor = tint
                    g.cornerRadius = radius
                } else {
                    glass.wantsLayer = true
                    glass.layer?.backgroundColor = tint.cgColor
                    glass.layer?.cornerRadius = radius
                    glass.layer?.cornerCurve = circle ? .circular : .continuous
                }
            }
        }
        if !useGlass { WindowBlur.set(p, radius: 0) }
        p.invalidateShadow()
    }

    /// 钉住 / 普通 / 桌面模式对所有窗口（主窗口 + 单独的书窗口）一起生效
    private func applyMode(to panel: PlanPanel) {
        // 便签窗口用自己的固定方式，其他窗口跟计划的设置
        switch modeOf(panel) {
        case .pinned:
            panel.level = .floating
        case .normal:
            panel.level = .normal
        case .desktop:
            // 贴在桌面上：放在 Finder 桌面图标那层的上面一层（还能点、能打字），
            // 但仍低于所有普通窗口，打开别的窗口会盖住它。
            // 不能用 desktopWindow + 1：那一层在桌面图标下面，点击会被 Finder 的图标层接走，窗口就点不动了。
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        }
        // 不带 fullScreenAuxiliary。光这样还不够：在每个桌面都显示的窗口仍会出现在全屏画面上，所以另外在 spaceChanged 里全屏时藏起来
        applyBehavior(to: panel)
        applyLook(to: panel)
        if panel.isVisible { panel.orderFrontRegardless() }
    }


    /// 程序坞图标：.regular = 程序坞 + ⌘Tab 里都有；.accessory = 只在菜单栏
    func applyDock(show: Bool) {
        let policy: NSApplication.ActivationPolicy = WindowSettings.shared.showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        if show, panel != nil {
            // 切换后系统可能把 App 挪到后台，把窗口叫回来
            DispatchQueue.main.async { self.showLibrary() }
        }
        rebuildMenu()
    }

    func togglePanel() {
        if panel.isVisible && panel.collapseState?.collapsed != true {
            hideWidget()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        if UserDefaults.standard.bool(forKey: widgetHiddenKey) {
            UserDefaults.standard.set(false, forKey: widgetHiddenKey)
        }
        if panel.collapseState?.collapsed == true { panel.collapseState?.expand() }
        hiddenForFullScreen.remove(ObjectIdentifier(panel))   // 全屏时你主动叫出来，就让它显示
        PlanStore.shared.refreshToday()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    // 点关闭按钮只是藏起来，菜单栏图标能再叫出来
    /// 有窗框时（不透明）系统自己调大小：松手后也吸到最近的小组件尺寸（左上角不动）
    func windowDidEndLiveResize(_ n: Notification) {
        guard let p = n.object as? PlanPanel, p.collapseState?.collapsed != true else { return }
        let snapped = WidgetSize.snap(p.frame, keepRight: false, keepTop: true)
        if snapped != p.frame { p.setFrame(snapped, display: true, animate: true) }
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === libraryWindow { libraryWindow = nil }
        if w === managerWindow { managerWindow = nil }
        extraWindows.removeAll { $0 === w }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === libraryWindow {
            UserDefaults.standard.set(false, forKey: libraryVisibleKey)
            return true
        }
        if sender === panel { hideWidget(); return false }
        if sender === notePanel { closeNoteWindow(); return false }
        if let id = regularPanels.first(where: { $0.value === sender })?.key {
            closeRegularNoteWindow(id)
            return false
        }
        // 单独的书窗口：真关掉，下次启动不再自动打开
        if let id = bookPanels.first(where: { $0.value === sender })?.key {
            closeBookWindow(id)
            return false
        }
        return true
    }

    // MARK: - 全屏时藏起来

    @objc private func spaceChanged() {
        let windows: [NSWindow] = allPanels.map { $0 as NSWindow }
        for p in windows {
            let id = ObjectIdentifier(p)
            if FullScreenSpace.isActive(on: p.screen) {
                if p.isVisible { p.orderOut(nil); hiddenForFullScreen.insert(id) }
            } else if hiddenForFullScreen.contains(id) {
                hiddenForFullScreen.remove(id)
                p.orderFrontRegardless()
            }
        }
    }

    // MARK: - 菜单栏图标

    private func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "每日计划")
            b.target = self
            b.action = #selector(statusClicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    private var menu = NSMenu()

    private func rebuildMenu() {
        menu = NSMenu()
        guard panel != nil else { return }
        menu.addItem(NSMenuItem(title: "打开书架", action: #selector(showLibrary), keyEquivalent: ""))
        let show = NSMenuItem(title: panel.isVisible ? "隐藏今天组件" : "显示今天组件",
                              action: #selector(menuToggle), keyEquivalent: "")
        menu.addItem(show)
        menu.addItem(NSMenuItem(title: "自定义组件标题…", action: #selector(editWidgetTitle), keyEquivalent: ""))
        let note = NSMenuItem(title: "Today", action: #selector(menuNote), keyEquivalent: "")
        note.state = notePanel != nil ? .on : .off
        menu.addItem(note)
        menu.addItem(NSMenuItem(title: "新建普通便签", action: #selector(menuNewNote), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "便签管理…", action: #selector(menuRegularNote), keyEquivalent: ""))
        menu.addItem(.separator())

        // 显示：计划、便签分开选（桌面 / 置顶 / 普通）
        for (title, forNote) in [("计划显示", false), ("便签显示", true)] {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu()
            let now = forNote ? WindowSettings.shared.noteMode : WindowSettings.shared.planMode
            for m in WindowMode.allCases {
                let it = NSMenuItem(title: m.name, action: #selector(menuWindowMode(_:)), keyEquivalent: "")
                it.representedObject = (forNote ? "note:" : "") + m.rawValue
                it.state = now == m ? .on : .off
                it.target = self
                sub.addItem(it)
            }
            item.submenu = sub
            menu.addItem(item)
        }

        for (title, forNote) in [("计划的缩小样式", false), ("便签的缩小样式", true)] {
            let styleItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let styleMenu = NSMenu()
            let now = forNote ? WindowSettings.shared.noteCollapseStyle : WindowSettings.shared.collapseStyle
            for st in CollapseStyle.allCases {
                let it = NSMenuItem(title: st.name, action: #selector(menuCollapseStyle(_:)), keyEquivalent: "")
                it.representedObject = (forNote ? "note:" : "") + st.rawValue
                it.state = now == st ? .on : .off
                it.target = self
                styleMenu.addItem(it)
            }
            styleItem.submenu = styleMenu
            menu.addItem(styleItem)
        }

        let glassItem = NSMenuItem(title: "半透明（像桌面小组件）", action: #selector(menuGlass), keyEquivalent: "")
        glassItem.state = WindowSettings.shared.translucent ? .on : .off
        menu.addItem(glassItem)
        menu.addItem(.separator())

        let postpone = NSMenuItem(title: "自动顺延（全部计划及新书）", action: #selector(menuPostpone), keyEquivalent: "")
        postpone.state = PlanStore.shared.autoPostponeDefault ? .on : .off
        menu.addItem(postpone)
        let login = NSMenuItem(title: "开机启动", action: #selector(menuLogin), keyEquivalent: "")
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)
        let dock = NSMenuItem(title: "在程序坞显示", action: #selector(menuDock), keyEquivalent: "")
        dock.state = WindowSettings.shared.showInDock ? .on : .off
        menu.addItem(dock)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let isRight = NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        if isRight {
            rebuildMenu()
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil      // 用完拿掉，左键还是显示 / 隐藏
        } else {
            togglePanel()
        }
    }

    @MainActor @objc private func editWidgetTitle() { WidgetTitle.edit() }
    @objc private func menuToggle() { togglePanel() }
    @objc private func menuNote() { notePanel != nil ? closeNoteWindow() : openNoteWindow() }
    @objc private func menuPostpone() {
        let store = PlanStore.shared
        store.setAutoPostponeForAll(!store.autoPostponeDefault)
    }
    @objc private func menuLogin() {
        let on = !LoginItem.isEnabled
        UserDefaults.standard.set(!on, forKey: "loginItemUserDisabled")
        LoginItem.set(on)
        rebuildMenu()
    }
    @objc private func menuDock() { WindowSettings.shared.showInDock.toggle() }
    @objc private func menuGlass() { WindowSettings.shared.translucent.toggle() }
    @objc private func menuWindowMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        if raw.hasPrefix("note:") {
            if let m = WindowMode(rawValue: String(raw.dropFirst(5))) { WindowSettings.shared.noteMode = m }
        } else if let m = WindowMode(rawValue: raw) {
            WindowSettings.shared.planMode = m
        }
    }
    @objc private func menuRegularNote() { showNoteManager() }
    @objc private func menuNewNote() { newRegularNote() }
    @objc private func menuCollapseStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        if raw.hasPrefix("note:") {
            if let st = CollapseStyle(rawValue: String(raw.dropFirst(5))) { WindowSettings.shared.noteCollapseStyle = st }
        } else if let st = CollapseStyle(rawValue: raw) {
            WindowSettings.shared.collapseStyle = st
        }
    }

    // MARK: - 导入 / 编辑用的独立窗口

    func openWindow<V: View>(title: String, size: NSSize, @ViewBuilder content: (_ close: @escaping () -> Void) -> V) {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.level = .floating      // 不被常驻窗口挡住
        // 红色关闭按钮、⌘W 和编辑器内的关闭操作统一走 windowWillClose。
        w.delegate = self
        let close: () -> Void = { [weak w] in w?.close() }
        w.contentView = NSHostingView(rootView: content(close)
            .environmentObject(PlanStore.shared)
            .environmentObject(WindowSettings.shared))
        w.center()
        extraWindows.append(w)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}

/// 没有窗框（半透明）的窗口边上那一圈调大小的细条。
/// 系统给没窗框的窗口留的调大小边只有 3 点宽，而且 App 不是当前在用的、窗口又没钉住时不显示箭头，
/// 一拖就被当成挪窗口。这些细条不算“按住能挪窗口”的地方，鼠标放上去先变箭头，按住拖就改大小。
final class ResizeHandle: NSView {
    let ex: Int, ey: Int                  // 哪条边：ex -1 左 / 1 右 / 0，ey -1 下 / 1 上 / 0
    static let thickness: CGFloat = 6, corner: CGFloat = 16

    init(ex: Int, ey: Int) { self.ex = ex; self.ey = ey; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    /// 四边四角各放一条，跟着窗口大小走
    static func install(in container: NSView) {
        let b = container.bounds, t = thickness, c = corner
        let restorer = ArrowRestorer(frame: b)
        restorer.autoresizingMask = [.width, .height]
        container.addSubview(restorer)
        func add(_ ex: Int, _ ey: Int, _ f: NSRect, _ mask: NSView.AutoresizingMask) {
            let h = ResizeHandle(ex: ex, ey: ey)
            h.frame = f; h.autoresizingMask = mask
            container.addSubview(h)
        }
        add(-1, 0, NSRect(x: 0, y: c, width: t, height: b.height - 2 * c), [.height, .maxXMargin])
        add(1, 0, NSRect(x: b.width - t, y: c, width: t, height: b.height - 2 * c), [.height, .minXMargin])
        add(0, -1, NSRect(x: c, y: 0, width: b.width - 2 * c, height: t), [.width, .maxYMargin])
        add(0, 1, NSRect(x: c, y: b.height - t, width: b.width - 2 * c, height: t), [.width, .minYMargin])
        add(-1, -1, NSRect(x: 0, y: 0, width: c, height: c), [.maxXMargin, .maxYMargin])
        add(1, -1, NSRect(x: b.width - c, y: 0, width: c, height: c), [.minXMargin, .maxYMargin])
        add(-1, 1, NSRect(x: 0, y: b.height - c, width: c, height: c), [.maxXMargin, .minYMargin])
        add(1, 1, NSRect(x: b.width - c, y: b.height - c, width: c, height: c), [.minXMargin, .minYMargin])
    }

    /// 角上那块只有贴着两条边的 L 形算数，里面的地方照样点得到按钮
    private func inZone(_ p: NSPoint) -> Bool {
        guard ex != 0 && ey != 0 else { return true }
        let t = Self.thickness
        let nearX = ex < 0 ? p.x < t : p.x > bounds.width - t
        let nearY = ey < 0 ? p.y < t : p.y > bounds.height - t
        return nearX || nearY
    }

    private var active: Bool {
        guard let w = window as? PlanPanel, !isHidden else { return false }
        return w.collapseState?.collapsed != true && w.styleMask.contains(.resizable)
    }

    override var mouseDownCanMoveWindow: Bool { false }       // 关键：这里按下不挪窗口
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard active, let sv = superview else { return nil }
        let p = convert(point, from: sv)
        return bounds.contains(p) && inZone(p) ? self : nil
    }

    var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition
            switch (ex, ey) {
            case (-1, 1): pos = .topLeft
            case (1, 1): pos = .topRight
            case (-1, -1): pos = .bottomLeft
            case (1, -1): pos = .bottomRight
            case (-1, 0): pos = .left
            case (1, 0): pos = .right
            case (0, 1): pos = .top
            default: pos = .bottom
            }
            return NSCursor.frameResize(position: pos, directions: .all)
        }
        return ey == 0 ? .resizeLeftRight : .resizeUpDown
    }

    // 鼠标放上去就变箭头（App 在后台也要变：见 BackgroundCursor）
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func resetCursorRects() { if active { addCursorRect(bounds, cursor: cursor) } }
    private func updateCursor(_ e: NSEvent) {
        guard active else { return }
        let p = convert(e.locationInWindow, from: nil)
        if bounds.contains(p) && inZone(p) { cursor.set(); showing = true }
        else if showing { NSCursor.arrow.set(); showing = false }
    }
    private var showing = false
    override func cursorUpdate(with e: NSEvent) { updateCursor(e) }
    override func mouseEntered(with e: NSEvent) { updateCursor(e) }
    override func mouseMoved(with e: NSEvent) { updateCursor(e) }
    override func mouseExited(with e: NSEvent) { NSCursor.arrow.set(); showing = false }

    /// 窗口里这个点是不是落在这个细条要调大小的地方
    func wants(windowPoint: NSPoint) -> Bool {
        guard active, !isHidden else { return false }
        let p = convert(windowPoint, from: nil)
        return bounds.contains(p) && inZone(p)
    }

    /// 鼠标在屏幕上的位置（测试时换成假的）
    static var mouseLocation: () -> NSPoint = { NSEvent.mouseLocation }

    /// 按住拖：跟着鼠标改窗口大小，对边不动，不小于最小尺寸
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        let start = Self.mouseLocation(), f0 = w.frame
        let minS = w.minSize, maxS = w.maxSize
        cursor.push()
        defer { NSCursor.pop() }
        while let ev = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = Self.mouseLocation()
            let dx = now.x - start.x, dy = now.y - start.y
            var f = f0
            if ex != 0 {
                f.size.width = max(minS.width, min(maxS.width, f0.width + (ex > 0 ? dx : -dx)))
                if ex < 0 { f.origin.x = f0.maxX - f.width }
            }
            if ey != 0 {
                f.size.height = max(minS.height, min(maxS.height, f0.height + (ey > 0 ? dy : -dy)))
                if ey < 0 { f.origin.y = f0.maxY - f.height }
            }
            if f != w.frame { w.setFrame(f, display: true) }
            if ev.type == .leftMouseUp { break }
        }
        // 松手后吸到最近的小组件尺寸；拖的那条边动，对边不动
        let snapped = WidgetSize.snap(w.frame, keepRight: ex < 0, keepTop: ey <= 0)
        if snapped != w.frame { w.setFrame(snapped, display: true, animate: true) }
    }
}

/// 默认只有当前在用的 App 能改鼠标样子；窗口不钉住、App 在后台时，放到边上箭头也不变。
/// 打开系统的“在后台也能改鼠标”开关（系统内部的接口，以后没有了也只是不起作用，不会出错）
enum BackgroundCursor {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    static func enable() {
        let h = dlopen(nil, RTLD_NOW)
        guard let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSSetConnectionProperty") else { return }
        let cid = unsafeBitCast(a, to: MainConnection.self)()
        _ = unsafeBitCast(b, to: SetProperty.self)(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

/// 判断某块屏幕现在是不是别的 App 的全屏画面。
/// 窗口设成“在每个桌面都显示”，系统也把全屏画面当成一个桌面，所以要自己判断。
/// 用的是系统内部记录的“当前桌面类型”（4 = 全屏）；以后系统不提供了，就当作不是全屏，窗口照常显示。
enum FullScreenSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?

    static func isActive(on screen: NSScreen?) -> Bool {
        let h = dlopen(nil, RTLD_NOW)
        guard let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSCopyManagedDisplaySpaces"),
              let displays = unsafeBitCast(b, to: CopySpaces.self)(unsafeBitCast(a, to: MainConnection.self)())?
                .takeRetainedValue() as? [[String: Any]] else { return false }
        func isFull(_ d: [String: Any]) -> Bool {
            ((d["Current Space"] as? [String: Any])?["type"] as? Int) == 4
        }
        // 找窗口所在那块屏幕；找不到（或所有屏幕共用桌面）就看任意一块
        if let screen, let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
           let cf = CGDisplayCreateUUIDFromDisplayID(num)?.takeRetainedValue(),
           let uuid = CFUUIDCreateString(nil, cf) as String?,
           let d = displays.first(where: { ($0["Display Identifier"] as? String)?.caseInsensitiveCompare(uuid) == .orderedSame }) {
            return isFull(d)
        }
        return displays.contains(where: isFull)
    }
}


/// 鼠标从边上（双箭头）移进内容时变回普通箭头。
/// 窗口不是当前窗口时，系统和里面的内容都不管鼠标样子，双箭头会一直留着，所以这里自己改回来。
/// 不接收点击（hitTest 返回 nil），只跟踪鼠标移动
final class ArrowRestorer: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    private func restore(_ e: NSEvent) {
        guard let w = window, !w.isKeyWindow else { return }      // 当前窗口：系统自己会管（输入框里是 I 形光标）
        let handles = superview?.subviews.compactMap { $0 as? ResizeHandle } ?? []
        if !handles.contains(where: { $0.wants(windowPoint: e.locationInWindow) }) { NSCursor.arrow.set() }
    }
    override func mouseMoved(with e: NSEvent) { restore(e) }
    override func mouseEntered(with e: NSEvent) { restore(e) }
}


/// 窗口背后的模糊程度（系统私有接口；没有这个接口的系统就用系统玻璃原来的模糊）
enum WindowBlur {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetRadius = @convention(c) (Int32, Int32, Int32) -> Int32
    private static let fns: (MainConnection, SetRadius)? = {
        let h = dlopen(nil, RTLD_NOW)
        guard let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSSetWindowBackgroundBlurRadius") else { return nil }
        return (unsafeBitCast(a, to: MainConnection.self), unsafeBitCast(b, to: SetRadius.self))
    }()
    static var available: Bool { fns != nil }
    static func set(_ w: NSWindow, radius: Int32) {
        guard let (cid, setR) = fns, w.windowNumber > 0 else { return }
        _ = setR(cid(), Int32(w.windowNumber), radius)
    }
}


/// Mac 桌面小组件的尺寸（pt，按桌面上系统小组件量出来的：每格 180，小组件之间空 16）。
/// 调大小松手后，离哪个尺寸近（宽、高各自差不到 24 点）就吸过去，离得远就停在松手的地方
enum WidgetSize {
    static let gap: CGFloat = 16
    /// 圆角：量了桌面上的系统小组件，是 28 点的“连续圆角”（苹果那种越到边越缓的圆角，不是一段圆弧）
    static let cornerRadius: CGFloat = 28
    static let cell: CGFloat = 180
    private static func span(_ n: CGFloat) -> CGFloat { n * cell - gap }
    static let small = NSSize(width: span(1), height: span(1))          // 164×164
    static let medium = NSSize(width: span(2), height: span(1))         // 344×164
    static let large = NSSize(width: span(2), height: span(2))          // 344×344
    static let extraLarge = NSSize(width: span(4), height: span(2))     // 704×344
    static let widths: [CGFloat] = [span(1), span(2), span(4)]
    static let heights: [CGFloat] = [span(1), span(2)]
    static let reach: CGFloat = 24

    private static func pull(_ v: CGFloat, _ to: [CGFloat]) -> CGFloat {
        guard let t = to.min(by: { abs($0 - v) < abs($1 - v) }), abs(t - v) <= reach else { return v }
        return t
    }

    /// keepRight / keepTop：哪条边不动
    static func snap(_ f: NSRect, keepRight: Bool, keepTop: Bool) -> NSRect {
        let s = NSSize(width: pull(f.width, widths), height: pull(f.height, heights))
        var r = f
        r.size = s
        r.origin.x = keepRight ? f.maxX - s.width : f.minX
        r.origin.y = keepTop ? f.maxY - s.height : f.minY
        return r.integral
    }
}
