import SwiftUI
import AppKit

// MARK: - 窗口缩小成一条（钉在最前面时不挡东西）

/// 缩小成什么样
enum CollapseStyle: String, CaseIterable {
    case bar      // 一条标签栏：图标 + 名字
    case circle   // 一个小圆：只有图标

    var name: String { self == .bar ? "标签栏（一条）" : "小圆" }
}

/// 一个浮动窗口的缩小状态
final class PanelState: ObservableObject {
    /// 不用时“退后”了（内容变灰、背景去掉底色）
    var receded = false {
        didSet { if oldValue != receded { onShapeChange?() } }
    }
    @Published var collapsed = false {
        didSet { if oldValue != collapsed { onShapeChange?() } }      // 窗口外框、调大小的细条跟着换
    }
    /// 现在缩成的样子（缩小时按设置定；设置改了会跟着换）
    @Published private(set) var shape: CollapseStyle = .bar
    @Published var title: String
    @Published var noteColor: Color?
    let icon: String
    let autosave: String              // 用来记住缩小前的大小（重启后也记得）
    var normalMinSize: NSSize         // 展开时的最小尺寸
    weak var panel: PlanPanel?
    /// 变成小圆 / 变回来时，窗口外框要跟着换（由窗口那边设置）
    var onShapeChange: (() -> Void)?

    static let barHeight: CGFloat = 40
    static let circleSize: CGFloat = 52

    var isCircle: Bool { collapsed && shape == .circle }

    /// 设置里给这个窗口选的缩小样式（便签和计划分开选）
    var wantedStyle: CollapseStyle {
        autosave == "DailyPlanNote" || autosave.hasPrefix("DailyPlanRegularNote")
            ? WindowSettings.shared.noteCollapseStyle : WindowSettings.shared.collapseStyle
    }

    init(title: String, icon: String, autosave: String, normalMinSize: NSSize) {
        self.title = title; self.icon = icon; self.autosave = autosave; self.normalMinSize = normalMinSize
    }

    private var key: String { "collapsedFrame-\(autosave)" }

    /// 上次退出时是缩小的：接着缩小
    func restore() {
        guard let p = panel, UserDefaults.standard.string(forKey: key) != nil else { return }
        collapsed = true
        shape = wantedStyle
        onShapeChange?()
        // 记住的位置已经是缩小后的样子时就别再挪
        let f = p.frame
        let now: CollapseStyle? = f.size == NSSize(width: Self.circleSize, height: Self.circleSize) ? .circle
            : (f.height == Self.barHeight ? .bar : nil)
        p.setFrame(collapsedFrame(from: f, current: now), display: true)
        lockSize(p)
    }

    func toggle() { collapsed ? expand() : collapse() }

    /// 缩小后的窗口位置。
    /// 一条：上边、左右不动，往上收。小圆：放在原来窗口的右上角（缩小按钮那里）。
    /// current：已经缩小、只是换样子时，现在的那一条 / 小圆
    private func collapsedFrame(from f: NSRect, current: CollapseStyle?) -> NSRect {
        switch shape {
        case .bar:
            if current == .circle {
                // 小圆换成一条：右上角对齐小圆，宽度用展开时的宽度
                let w = savedFrame?.width ?? 320
                return NSRect(x: f.maxX - w, y: f.maxY - Self.barHeight, width: w, height: Self.barHeight)
            }
            return NSRect(x: f.minX, y: f.maxY - Self.barHeight, width: f.width, height: Self.barHeight)
        case .circle:
            let d = Self.circleSize
            let inset: CGFloat = current == nil ? 8 : 0
            return NSRect(x: f.maxX - d - inset, y: f.maxY - d - inset, width: d, height: d)
        }
    }

    private var savedFrame: NSRect? {
        UserDefaults.standard.string(forKey: key).map(NSRectFromString).flatMap { $0.height > Self.barHeight ? $0 : nil }
    }

    /// 缩小时不能拖边框改大小（一条只能改宽度，小圆不能改）
    private func lockSize(_ p: NSWindow) {
        if shape == .circle {
            let s = NSSize(width: Self.circleSize, height: Self.circleSize)
            p.minSize = s; p.maxSize = s
        } else {
            p.minSize = NSSize(width: 200, height: Self.barHeight)
            p.maxSize = NSSize(width: 10_000, height: Self.barHeight)
        }
    }

    func collapse() {
        guard let p = panel, !collapsed else { return }
        UserDefaults.standard.set(NSStringFromRect(p.frame), forKey: key)
        p.makeFirstResponder(nil)
        let f = p.frame
        collapsed = true
        shape = wantedStyle
        p.minSize = .zero
        p.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        if shape == .circle {
            // 换成没有窗框的样子后直接变成小圆（方窗框缩小的动画会露出方角）
            onShapeChange?()
            p.setFrame(collapsedFrame(from: f, current: nil), display: true)
            onShapeChange?()
        } else {
            p.setFrame(collapsedFrame(from: f, current: nil), display: true, animate: true)
        }
        lockSize(p)
    }

    /// 缩小着的时候在设置里换了样子：一条 ↔ 小圆 直接换过去
    func restyle() {
        guard let p = panel, collapsed, shape != wantedStyle else { return }
        let old = shape
        shape = wantedStyle
        p.minSize = .zero
        p.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        p.setFrame(collapsedFrame(from: p.frame, current: old), display: true)
        lockSize(p)
        onShapeChange?()
    }

    func resize(to size: NSSize) {
        guard let p = panel, !collapsed else { return }
        let frame = expandedFrame(size: size, x: p.frame.minX, top: p.frame.maxY, panel: p)
        guard frame != p.frame else { return }
        p.setFrame(frame, display: true)
        p.saveFrame(usingName: autosave)
    }

    private func expandedFrame(size: NSSize, x: CGFloat, top: CGFloat, panel p: NSWindow) -> NSRect {
        var f = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
        if let v = (p.screen ?? NSScreen.main)?.visibleFrame {
            if f.maxY > v.maxY { f.origin.y = v.maxY - f.height }
            if f.minY < v.minY { f.origin.y = v.minY }
            if f.maxX > v.maxX { f.origin.x = v.maxX - f.width }
            if f.minX < v.minX { f.origin.x = v.minX }
        }
        return f
    }

    func expand() {
        guard let p = panel, collapsed else { return }
        let size = savedFrame?.size ?? NSSize(width: max(p.frame.width, 320), height: 520)
        UserDefaults.standard.removeObject(forKey: key)
        p.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        p.minSize = normalMinSize
        // 从现在的位置往下展开：一条是左边对齐，小圆是右上角对齐；放不下就挪进屏幕
        let cur = p.frame
        let wasCircle = shape == .circle
        let x = wasCircle ? cur.maxX + 8 - size.width : cur.minX
        let top = wasCircle ? cur.maxY + 8 : cur.maxY
        let f = expandedFrame(size: size, x: x, top: top, panel: p)
        collapsed = false
        if wasCircle {
            onShapeChange?()                  // 先换回原来的窗框
            p.setFrame(f, display: true)
            onShapeChange?()
        } else {
            p.setFrame(f, display: true, animate: true)
        }
    }
}

private struct PanelStateKey: EnvironmentKey { static let defaultValue: PanelState? = nil }
extension EnvironmentValues {
    var panelState: PanelState? {
        get { self[PanelStateKey.self] }
        set { self[PanelStateKey.self] = newValue }
    }
}

struct WidgetSizeMenu: View {
    @Environment(\.panelState) private var state

    var body: some View {
        if let state, !state.collapsed {
            Menu("组件大小") {
                Button("小（164 × 164）") { state.resize(to: WidgetSize.small) }
                Button("中（344 × 164）") { state.resize(to: WidgetSize.medium) }
                Button("大（344 × 344）") { state.resize(to: WidgetSize.large) }
            }
        }
    }
}

/// 窗口最外层：展开时显示原来的内容，缩小时只显示一条
/// （原来的内容一直留着、只是藏起来，展开后还在原来那一页）
struct CollapsibleRoot<Content: View>: View {
    @ObservedObject var state: PanelState
    let content: Content

    var body: some View {
        ZStack(alignment: .top) {
            content
                .modifier(WidgetContainer())
                .modifier(RecedeEffect())
                .opacity(state.collapsed ? 0 : 1)
                .allowsHitTesting(!state.collapsed)
                .accessibilityHidden(state.collapsed)
        }
        // 缩小时窗口只有一条高：从顶上对齐，藏起来的内容超出的部分剪掉（不然会把这一条挤出窗口）
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
        // 这一条从窗口最顶上开始
        .overlay(alignment: .top) {
            if state.isCircle {
                CollapsedCircle(state: state).ignoresSafeArea()
            } else if state.collapsed {
                CollapsedBar(state: state).ignoresSafeArea()
            }
        }
        .environment(\.panelState, state)
    }
}

/// 缩小后的那一条：图标 + 名字 + 放大按钮；双击这一条也能放大
struct CollapsedBar: View {
    @ObservedObject var state: PanelState
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: state.icon).foregroundStyle(state.noteColor ?? Color.secondary)
            Text(state.title).font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            Button { state.expand() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .help("放大")
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, minHeight: PanelState.barHeight, maxHeight: PanelState.barHeight)
        .background(WindowBackground())
        .help("拖动这一条可以移动，双击放大")
        // 拖动、双击放大在窗口那边处理（PlanPanel.sendEvent）：这里加手势的话会把按下鼠标吃掉，窗口就拖不动
    }
}

/// 缩成小圆：只有图标。按住拖动，点一下放大（在窗口那边处理：PlanPanel.sendEvent）
struct CollapsedCircle: View {
    @ObservedObject var state: PanelState
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        ZStack {
            // 半透明时底下是窗口的玻璃（已经切成圆的）；不透明时自己画一个圆
            if !settings.translucent {
                Circle().fill(.regularMaterial)
                Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
            Image(systemName: state.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(state.noteColor ?? Color.secondary)
        }
        .frame(width: PanelState.circleSize, height: PanelState.circleSize)
        .contentShape(Circle())
        .help("\(state.title)：点一下放大，按住可以拖动")
    }
}

/// 缩小按钮（放在每个窗口右上角，钉住按钮旁边）
struct CollapseButton: View {
    @Environment(\.panelState) private var state
    @EnvironmentObject var settings: WindowSettings

    var body: some View {
        if let state {
            Button { state.collapse() } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
            }
            .buttonStyle(.borderless)
            .help(state.wantedStyle == .circle ? "缩小成小圆（钉在最前面时不挡东西）" : "缩小成一条（钉在最前面时不挡东西）")
        }
    }
}


// MARK: - 不用时“退后”（像 Mac 桌面小组件）

/// 现在在用的是不是别的 App（不是每日计划，也不是点了桌面）
final class FrontApp: ObservableObject {
    static let shared = FrontApp()
    @Published private(set) var otherAppInFront = false
    private init() {
        update(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] n in
            self?.update(n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }
    private func update(_ app: NSRunningApplication?) {
        let id = app?.bundleIdentifier
        // 点桌面 = 访达在最前面；这时和用每日计划时一样，显示原来的颜色
        otherAppInFront = id != nil && id != Bundle.main.bundleIdentifier && id != "com.apple.finder"
    }
}

/// 半透明（小组件样式）时：你在用别的 App、鼠标也不在窗口上，就像 Mac 桌面小组件那样“退后”——
/// 内容去饱和成灰阶，卡片底和窗口底色都去掉只剩模糊（像系统去掉 containerBackground）；
/// 鼠标放上来、回到桌面或用每日计划时，马上恢复
struct RecedeEffect: ViewModifier {
    @EnvironmentObject var settings: WindowSettings
    @Environment(\.panelState) private var panelState
    @ObservedObject private var front = FrontApp.shared
    @State private var hovering = false

    func body(content: Content) -> some View {
        // 小组件样式：单色 = 一直退后；全彩 = 一直不退后；自动 = 在用别的 App、鼠标也不在窗口上时退后
        let style = settings.resolvedWidgetColorStyle
        let receded = settings.translucent
            && (style == 2 || (style == 1 && front.otherAppInFront && !hovering))
        content
            .environment(\.widgetReceded, receded)
            // 退后 = 去饱和（文字本来就是不透明灰阶，见 WidgetInk），不再整体调暗：规范里不用整体效果去模拟退后
            .saturation(receded ? 0 : 1)
            // 不加自己的过渡动画：切换的时机和节奏交给系统（直接切换）
            .onHover { hovering = $0 }
            .onAppear { panelState?.receded = receded }
            .onChange(of: receded) { _, r in panelState?.receded = r }
    }
}
