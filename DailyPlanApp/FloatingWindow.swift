import AppKit
import SwiftUI
import ServiceManagement
import Combine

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
    /// 书架顶部显示“今天要做”汇总（所有在学的书的今天）
    @Published var showTodaySummary: Bool {
        didSet { UserDefaults.standard.set(showTodaySummary, forKey: "showTodaySummary") }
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
                                                  "showTodaySummary": true, "allowAPI": true])
        allowAPI = UserDefaults.standard.bool(forKey: "allowAPI")
        showTodaySummary = UserDefaults.standard.bool(forKey: "showTodaySummary")
        translucent = UserDefaults.standard.bool(forKey: "translucent")
        pinned = UserDefaults.standard.bool(forKey: "pinned")
        showInDock = UserDefaults.standard.bool(forKey: "showInDock")
        desktopMode = UserDefaults.standard.bool(forKey: "desktopMode")
        let planStyle = CollapseStyle(rawValue: UserDefaults.standard.string(forKey: "collapseStyle") ?? "") ?? .bar
        collapseStyle = planStyle
        // 以前只有一个设置：便签先沿用它
        noteCollapseStyle = CollapseStyle(rawValue: UserDefaults.standard.string(forKey: "noteCollapseStyle") ?? "") ?? planStyle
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
    /// 现在正压着别的 App 的窗口（见 AppDelegate.checkOverApps）
    var overApps = false
    /// 这个窗口用哪套底色（计划书 / 便签，见 WidgetLook.swift）
    var backdrop = Backdrop.plan
    override var canBecomeKey: Bool { true }
    /// 半透明（小组件样式）时不当“主窗口”：一变成当前窗口，系统就把玻璃切成全透的样子
    override var canBecomeMain: Bool { !WindowSettings.shared.translucent }

    /// 缩小成一条的状态
    var collapseState: PanelState?

    /// 便签窗口：点到文字以外的地方（空白、边框、按钮）就结束打字，光标不再闪
    var endsTypingOnOtherClick = false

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
            trackCircleDrag(from: event, state: st)
            return
        }
        if event.type == .leftMouseDown, let st = collapseState, st.collapsed {
            let x = event.locationInWindow.x
            if x < frame.width - 44 {
                if event.clickCount >= 2 { st.expand() } else { performDrag(with: event) }
                return
            }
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
    private func trackCircleDrag(from down: NSEvent, state: PanelState) {
        let start = NSEvent.mouseLocation
        let origin = frame.origin
        var moved = false
        while let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let now = NSEvent.mouseLocation
            let dx = now.x - start.x, dy = now.y - start.y
            if !moved, hypot(dx, dy) > 3 { moved = true }
            if moved { setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy)) }
            if e.type == .leftMouseUp { break }
        }
        if !moved { state.expand() }
    }

    // 半透明时：不管点没点中，玻璃都按“没被点中”的磨砂样子画。
    // 系统会在窗口被点中（变成当前窗口）时把玻璃切成清透的样子，这几个是系统问“要不要画成点中样子”的地方。
    // 不透明模式照原样交给系统。这些是系统内部的问法，以后系统不再问了也只是不起作用，不会出错。
    @objc func _hasActiveAppearance() -> Bool { lookAnswer("_hasActiveAppearance") }

    /// 没窗框时窗口外形的圆角（0 = 系统默认）。系统按这个外形画阴影、做背后的模糊，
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
    @objc func _cornerMask() -> NSImage? {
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
    private var statusItem: NSStatusItem!
    private var bag = Set<AnyCancellable>()
    private var extraWindows: [NSWindow] = []
    /// 单独弹出的书窗口：书 id → 窗口
    private var bookPanels: [UUID: PlanPanel] = [:]
    /// Today的窗口（和主窗口一样能钉住、贴桌面、半透明）
    private(set) var notePanel: PlanPanel?
    private(set) var regularNotePanel: PlanPanel?
    private var allPanels: [PlanPanel] { [panel, notePanel, regularNotePanel].compactMap { $0 } + bookPanels.values }
    /// Today、便签：用便签自己的显示方式、缩小样式
    func isNotePanel(_ p: NSWindow) -> Bool { p === notePanel || p === regularNotePanel }
    private var dayTimer: Timer?
    /// 因为别的 App 全屏而临时藏起来的窗口（退出全屏后再放回来；你自己关掉的不在这里，不会被放回来）
    private var hiddenForFullScreen = Set<ObjectIdentifier>()
    /// 所有窗口（桌面 / 置顶 / 普通）平时 .stationary（四指时固定不动）；三指上划时临时交给系统管，跟普通 App 窗口一起动
    private lazy var missionControl = MissionControlWatcher(
        needed: { [weak self] in
            guard let self else { return false }
            return !self.allPanels.isEmpty
        },
        changed: { [weak self] in
            guard let self else { return }
            self.allPanels.forEach(self.applyBehavior)
        })
    private var overAppsTimer: Timer?
    /// 置顶 / 普通的半透明窗口：下面真的压着别的 App 的窗口时底色加深，挪开了就恢复通透。
    /// 系统没有“下面有没有窗口”的通知，所以有这种窗口时每秒看 5 次
    private func watchOverApps() {
        let need = WindowSettings.shared.translucent && allPanels.contains { modeOf($0) != .desktop }
        if need, overAppsTimer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.checkOverApps() }
            RunLoop.main.add(t, forMode: .common)
            overAppsTimer = t
        } else if !need {
            overAppsTimer?.invalidate(); overAppsTimer = nil
        }
        checkOverApps()
    }
    private func checkOverApps() {
        let watched = allPanels.filter { WindowSettings.shared.translucent && modeOf($0) != .desktop && $0.isVisible }
        var found: Set<Int> = []
        if !watched.isEmpty {
            guard let covering = WindowsBelow.panelsOverOtherApps(watched.map(\.windowNumber)) else { return }  // 调度中心里先不变
            found = covering
        }
        for p in allPanels {
            let over = found.contains(p.windowNumber)
            if p.overApps != over { p.overApps = over; applyLook(to: p) }
        }
    }
    /// 三指 / 四指时系统怎么对待这个窗口。
    /// - 四指（显示桌面）：三种显示方式都用 .stationary，固定在原地，App 什么都不做
    /// - 三指（调度中心）：手势期间换成 .managed，由系统像普通 App 窗口一样带着动，App 不加动画
    private func applyBehavior(to p: PlanPanel) {
        // .fullScreenNone：别的 App 全屏时不进全屏画面，免得闪一帧才被 spaceChanged 藏掉
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenNone]
        b.insert(missionControl.active ? .managed : .stationary)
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
        makeStatusItem()
        restoreBookWindows()
        if UserDefaults.standard.bool(forKey: Self.noteOpenKey) { openNoteWindow() }   // 上次开着便签，接着开
        if UserDefaults.standard.bool(forKey: Self.regularNoteOpenKey) { openRegularNoteWindow() }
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

        // 过了零点自动换到新的一天
        dayTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            PlanStore.shared.refreshToday()
        }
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
        showPanel()
        return true
    }

    // MARK: - 浮动窗口

    private func makePanel() {
        panel = makeFloatingPanel(title: "每日计划", autosave: "DailyPlanPanel", offset: 0,
                                  root: ContentView())
        applyMode()
        panel.orderFrontRegardless()
    }

    /// 浮动窗口的公共做法：主窗口和每本书的单独窗口都用它
    private func makeFloatingPanel<V: View>(title: String, autosave: String, offset: CGFloat, root: V,
                                            size: NSSize = WidgetSize.large,
                                            icon: String = "calendar",
                                            minSize: NSSize = WidgetSize.small,
                                            backdrop: Backdrop = .plan) -> PlanPanel {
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
        p.delegate = self
        // 能缩小成一条（钉在最前面时不挡东西）
        let state = PanelState(title: title, icon: icon, autosave: autosave, normalMinSize: minSize)
        state.panel = p
        p.collapseState = state
        state.onShapeChange = { [weak self, weak p] in if let p { self?.applyLook(to: p) } }
        // 最底下一层是玻璃（半透明时显示，像桌面小组件），上面放 SwiftUI 界面
        let container = NSView()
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
                .environmentObject(PlanStore.shared)
                .environmentObject(WindowSettings.shared))
        host.sizingOptions = []          // 窗口大小自己管（缩小成一条时不被里面内容的最小高度撑开）
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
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
            hiddenForFullScreen.remove(ObjectIdentifier(p))
            p.orderFrontRegardless()
            return
        }
        let p = makeFloatingPanel(title: "Today", autosave: "DailyPlanNote", offset: 376,
                                  root: DailyNoteWindowView(), size: WidgetSize.large,
                                  icon: "note.text", backdrop: .note)
        p.endsTypingOnOtherClick = true
        notePanel = p
        applyMode(to: p)
        p.orderFrontRegardless()
        UserDefaults.standard.set(true, forKey: Self.noteOpenKey)
        rebuildMenu()
    }

    func closeNoteWindow() {
        guard let p = notePanel else { return }
        notePanel = nil
        hiddenForFullScreen.remove(ObjectIdentifier(p))
        p.delegate = nil
        p.close()
        UserDefaults.standard.set(false, forKey: Self.noteOpenKey)
        rebuildMenu()
    }

    // MARK: - 便签窗口（一张，内容一直留着）

    private static let regularNoteOpenKey = "regularNoteWindowOpen"

    func openRegularNoteWindow() {
        if let p = regularNotePanel {
            hiddenForFullScreen.remove(ObjectIdentifier(p))
            p.orderFrontRegardless()
            return
        }
        let p = makeFloatingPanel(title: "便签", autosave: "DailyPlanRegularNote", offset: 376 * 2,
                                  root: RegularNoteWindowView(), size: WidgetSize.large,
                                  icon: "note", backdrop: .note)
        p.endsTypingOnOtherClick = true
        regularNotePanel = p
        applyMode(to: p)
        p.orderFrontRegardless()
        UserDefaults.standard.set(true, forKey: Self.regularNoteOpenKey)
        rebuildMenu()
    }

    func closeRegularNoteWindow() {
        guard let p = regularNotePanel else { return }
        regularNotePanel = nil
        hiddenForFullScreen.remove(ObjectIdentifier(p))
        p.delegate = nil
        p.close()
        UserDefaults.standard.set(false, forKey: Self.regularNoteOpenKey)
        rebuildMenu()
    }

    func closeBookWindow(_ id: UUID) {
        guard let p = bookPanels.removeValue(forKey: id) else { return }
        hiddenForFullScreen.remove(ObjectIdentifier(p))
        p.delegate = nil
        p.close()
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
        let on = WindowSettings.shared.translucent
        /// 正压着别的 App 的窗口（置顶 / 普通才会）：半透明时底色加深、加阴影和细边；没压着就是小组件的通透
        let overApps = on && p.overApps
        /// 系统现在是不是深色外观
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let circle = p.collapseState?.isCircle == true
        p.isMovableByWindowBackground = true
        // 缩小时把调大小的细条藏起来：藏 / 显示会让系统重新算“哪里按住能挪窗口”。
        // 不然缩小时边上被算成“能挪窗口”，放大后系统还按旧的算，按在边上就去挪窗口了，调不了大小
        let collapsedNow = p.collapseState?.collapsed == true
        for v in p.contentView?.subviews ?? [] where v is ResizeHandle { v.isHidden = collapsedNow }
        // 缩成一条时圆角不能超过一半高度，不然两头会变尖
        let radius: CGFloat = circle ? PanelState.circleSize / 2 : collapsedNow ? PanelState.barHeight / 2 : WidgetSize.cornerRadius
        // 贴在桌面的半透明窗口不要投影：系统桌面小组件没有投影，有投影会沿着圆角画出一圈硬的深色细边
        p.hasShadow = !on || overApps
        // 小组件样式：只有点到输入框才接收键盘；点按钮、打勾、拖动都不会变成当前窗口，玻璃保持小组件的样子
        p.becomesKeyOnlyIfNeeded = on
        if on, p.isKeyWindow { p.resignKey() }
        // 不透明也没有窗框，和半透明外形一样，只差底色（见 WindowBackground）；圆角在这里切
        p.isOpaque = false
        p.backgroundColor = .clear
        p.contentView?.wantsLayer = true
        p.contentView?.layer?.cornerCurve = circle ? .circular : .continuous
        p.contentView?.layer?.cornerRadius = overApps || (!on && !circle) ? radius : 0
        p.contentView?.layer?.masksToBounds = !on && !circle
        p.contentView?.layer?.borderWidth = overApps ? 0.5 : 0
        p.contentView?.layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.22) : NSColor(white: 0, alpha: 0.16)).cgColor
        // 桌面上的半透明：和 WordNote 一样白天晚上都用浅色字；其他（底色够实）：跟着系统浅色 / 深色
        p.appearance = on && !overApps ? NSAppearance(named: .darkAqua) : nil
        if let glass = p.contentView?.subviews.first(where: { $0.identifier == Self.glassID }) {
            glass.isHidden = !on
            // 桌面模式：白天几乎不加底色、透亮，晚上加一层深色变暗透；盖在别的 App 上时加深
            // 底色按这个窗口自己的那套（计划书 / 便签分开，见 WidgetLook.swift）；
            // 不用时“退后”（见 RecedeEffect）：底色照样留着
            let tint = p.backdrop.tint(dark: dark, overApps: overApps)
            p.shapeRadius = radius
            p.refreshShape()
            let ownBlur: Bool = {
                guard #available(macOS 26.0, *), let g = glass as? NSGlassEffectView, WindowBlur.available,
                      g.responds(to: NSSelectorFromString("_variant")) else { return false }
                return (g.value(forKey: "_variant") as? Int) == 15
            }()
            let tintView = p.contentView?.subviews.first { $0.identifier == Self.tintID }
            tintView?.isHidden = !(on && ownBlur)
            if on && ownBlur {
                // 亮边用系统玻璃，底色和模糊自己来（模糊轻一点，跟桌面小组件一样能看出后面的东西）
                if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView {
                    g.tintColor = nil
                    g.cornerRadius = radius
                }
                tintView?.layer?.cornerRadius = radius
                tintView?.layer?.cornerCurve = circle ? .circular : .continuous
                tintView?.layer?.backgroundColor = p.backdrop.blurBase(tint).cgColor
                WindowBlur.set(p, radius: p.backdrop.blurRadius)
            } else if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView {
                g.tintColor = tint
                g.cornerRadius = radius
            } else {
                glass.wantsLayer = true
                glass.layer?.backgroundColor = tint.cgColor
                glass.layer?.cornerRadius = radius
                glass.layer?.cornerCurve = circle ? .circular : .continuous
            }
        }
        if !on { WindowBlur.set(p, radius: 0) }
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
        missionControl.update()
        watchOverApps()
    }


    /// 程序坞图标：.regular = 程序坞 + ⌘Tab 里都有；.accessory = 只在菜单栏
    func applyDock(show: Bool) {
        let policy: NSApplication.ActivationPolicy = WindowSettings.shared.showInDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
        if show, panel != nil {
            // 切换后系统可能把 App 挪到后台，把窗口叫回来
            DispatchQueue.main.async { self.showPanel() }
        }
        rebuildMenu()
    }

    func togglePanel() {
        if panel.isVisible && (panel.isKeyWindow || WindowSettings.shared.mode != .normal) {
            panel.orderOut(nil)
        } else {
            showPanel()
        }
    }

    func showPanel() {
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

    /// 用鼠标拖动窗口时：等松手，再吸附对齐旁边的组件（程序自己挪窗口时不吸）
    private var alignTimer: Timer?
    func windowDidMove(_ n: Notification) {
        guard let p = n.object as? PlanPanel, alignTimer == nil,
              NSEvent.pressedMouseButtons & 1 != 0, p.collapseState?.collapsed != true else { return }
        alignTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self, weak p] t in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            t.invalidate(); self?.alignTimer = nil
            guard let self, let p, p.collapseState?.collapsed != true else { return }
            let others = WidgetAlign.systemWidgets() + self.allPanels.filter { $0 !== p && $0.isVisible }.map(\.frame)
            let f = WidgetAlign.snap(p.frame, to: others)
            if f != p.frame { p.setFrame(f, display: true, animate: true) }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === panel { panel.orderOut(nil); return false }
        if sender === notePanel { closeNoteWindow(); return false }
        if sender === regularNotePanel { closeRegularNoteWindow(); return false }
        // 单独的书窗口：真关掉，下次启动不再自动打开
        if let id = bookPanels.first(where: { $0.value === sender })?.key {
            closeBookWindow(id)
            return false
        }
        return true
    }

    // MARK: - 全屏时藏起来

    @objc private func spaceChanged() {
        for p in allPanels {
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
        let show = NSMenuItem(title: panel?.isVisible == true ? "隐藏窗口" : "显示窗口",
                              action: #selector(menuToggle), keyEquivalent: "")
        menu.addItem(show)
        let note = NSMenuItem(title: "Today", action: #selector(menuNote), keyEquivalent: "")
        note.state = notePanel != nil ? .on : .off
        menu.addItem(note)
        let regular = NSMenuItem(title: "便签", action: #selector(menuRegularNote), keyEquivalent: "")
        regular.state = regularNotePanel != nil ? .on : .off
        menu.addItem(regular)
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

    @objc private func menuToggle() { togglePanel() }
    @objc private func menuNote() { notePanel != nil ? closeNoteWindow() : openNoteWindow() }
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
    @objc private func menuRegularNote() { regularNotePanel != nil ? closeRegularNoteWindow() : openRegularNoteWindow() }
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
        let close: () -> Void = { [weak self, weak w] in
            w?.close()
            self?.extraWindows.removeAll { $0 === w }
        }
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


/// 拖动窗口松手后，像 Mac 桌面小组件一样吸附对齐旁边的组件：
/// 边和边对齐，或者挨着放、中间空 16 点。旁边的组件 = 桌面上的系统小组件 + 每日计划自己的其他窗口
enum WidgetAlign {
    static let reach: CGFloat = 20

    /// 桌面上系统小组件看得见的那块（屏幕坐标，左下为原点）
    static func systemWidgets() -> [NSRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let screenH = NSScreen.screens.first?.frame.height else { return [] }
        var out: [NSRect] = []
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.notificationcenterui",
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let wd = b["Width"], let ht = b["Height"],
                  wd < 1000, ht < 1000, wd >= 100, ht >= 100 else { continue }
            // 系统小组件的窗口四周各留 8 点透明边，里面才是看得见的小组件
            out.append(NSRect(x: x, y: screenH - y - ht, width: wd, height: ht).insetBy(dx: 8, dy: 8))
        }
        return out
    }

    /// 算出吸附后的位置（只挪位置，不改大小）
    static func snap(_ f: NSRect, to others: [NSRect]) -> NSRect {
        let g = WidgetSize.gap
        var bestX: CGFloat?, bestY: CGFloat?
        func consider(_ d: CGFloat, _ best: inout CGFloat?) {
            if abs(d) <= reach, best == nil || abs(d) < abs(best!) { best = d }
        }
        for t in others {
            // 上下离得不远（有重叠或挨着）才对齐左右；左右同理
            let nearV = f.maxY + reach + g >= t.minY && f.minY - reach - g <= t.maxY
            let nearH = f.maxX + reach + g >= t.minX && f.minX - reach - g <= t.maxX
            if nearV {
                for d in [t.minX - f.minX, t.maxX - f.maxX, t.maxX + g - f.minX, t.minX - g - f.maxX] { consider(d, &bestX) }
            }
            if nearH {
                for d in [t.minY - f.minY, t.maxY - f.maxY, t.maxY + g - f.minY, t.minY - g - f.maxY] { consider(d, &bestY) }
            }
        }
        return f.offsetBy(dx: bestX ?? 0, dy: bestY ?? 0)
    }
}

extension NSSize: @retroactive Hashable {
    public func hash(into h: inout Hasher) { h.combine(width); h.combine(height) }
}

/// 看三指上划（调度中心）是不是正在进行。
/// macOS 的 .stationary 同时管三指和四指，分不开；所以平时用 .stationary（四指固定不动），
/// 三指一开始就临时换成 .managed，由系统带着窗口动，结束后再换回来。
/// 标志是顶部的桌面条（WindowManager 的 layer 14 窗口）：手指刚开始上划就出现，划一半缩回去或退出后消失；
/// 四指（显示桌面）时没有它，所以四指时什么都不会变。
/// 每秒看 40 次。
final class MissionControlWatcher {
    private(set) var active = false
    private let needed: () -> Bool
    private let changed: () -> Void
    private var timer: Timer?

    init(needed: @escaping () -> Bool, changed: @escaping () -> Void) {
        self.needed = needed; self.changed = changed
    }

    func update() {
        if needed() {
            guard timer == nil else { return }
            let t = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else {
            timer?.invalidate(); timer = nil
            active = false
        }
    }

    private func tick() {
        let now = Self.spacesBarShown()
        guard now != active else { return }
        active = now
        changed()
    }

    private static func spacesBarShown() -> Bool {
        // 用 NSArray / NSDictionary 直接取，不整张转成 Swift 字典，省一些 CPU
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as NSArray? else { return false }
        for case let w as NSDictionary in list {
            guard (w.object(forKey: kCGWindowLayer) as? NSNumber)?.intValue == 14 else { continue }
            let owner = w.object(forKey: kCGWindowOwnerName) as? String
            if owner == "WindowManager" || owner == "窗口管理器" { return true }
        }
        return false
    }
}

/// 看我们的窗口下面有没有压着别的 App 的窗口
enum WindowsBelow {
    /// 返回正压着别的 App 窗口的那些（窗口编号）。调度中心开着时窗口都缩小挪位了，返回 nil
    static func panelsOverOtherApps(_ panels: [Int]) -> Set<Int>? {
        // 从前到后排好的：排在后面的就是在下面的
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as NSArray? else { return [] }
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        var above: [(id: Int, rect: CGRect)] = []
        var result = Set<Int>()
        for case let w as NSDictionary in list {
            func int(_ k: CFString) -> Int { (w.object(forKey: k) as? NSNumber)?.intValue ?? 0 }
            let layer = int(kCGWindowLayer), owner = w.object(forKey: kCGWindowOwnerName) as? String
            if layer == 14 || layer == 19, owner == "WindowManager" || owner == "窗口管理器" { return nil }
            let mine = int(kCGWindowOwnerPID) == me
            // 别的 App 的普通窗口、浮动窗口；菜单栏、程序坞、桌面小组件不算
            guard mine || (0...8).contains(layer),
                  let b = w.object(forKey: kCGWindowBounds) as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if mine {
                let id = int(kCGWindowNumber)
                if panels.contains(id) { above.append((id, rect)) }
            } else if ((w.object(forKey: kCGWindowAlpha) as? NSNumber)?.doubleValue ?? 1) > 0.05 {
                for a in above {
                    let o = a.rect.intersection(rect)
                    if o.width > 6, o.height > 6 { result.insert(a.id) }   // 只碰到一点边不算
                }
            }
        }
        return result
    }
}
