import SwiftUI
import AppKit

// MARK: - 窗口缩小成一条（钉在最前面时不挡东西）

/// 缩小成什么样
enum CollapseStyle: String, CaseIterable {
    case bar      // 一条标签栏：图标 + 名字
    case circle   // 屏幕角落小图标：不占地方、不暴露清单内容

    var name: String { self == .bar ? "标签栏（一条）" : "小图标（屏幕角落）" }
}

/// 一个浮动窗口的缩小状态
final class PanelState: ObservableObject {
    /// 不用时“退后”了（内容变灰、背景去掉底色）
    var receded = false {
        didSet { if oldValue != receded { onShapeChange?() } }
    }
    struct MorphStage {
        let stageSize: CGSize
        let fromRect: CGRect       // SwiftUI 坐标（左上角原点）
        let toRect: CGRect         // SwiftUI 坐标（左上角原点）
        let fromRadius: CGFloat
        let toRadius: CGFloat
        let collapsing: Bool
        let targetShape: CollapseStyle
        let frozenSize: CGSize
    }

    @Published private(set) var morph: MorphStage?
    @Published private(set) var morphPhase = false
    @Published var collapsed = false {
        didSet { if oldValue != collapsed && morph == nil { onShapeChange?() } }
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
    private var morphGeneration = 0
    private var lastExpandedFrame: NSRect?

    static let barHeight: CGFloat = 40
    static let circleSize: CGFloat = 42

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
    /// 一条：上边、左右不动，往上收。
    /// 小图标：自动收起到当前所在屏幕最近的角落（留 18pt 边距），共享屏幕时不占地方、不暴露内容。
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
            if current == nil, let v = (panel?.screen ?? NSScreen.main)?.visibleFrame {
                let margin: CGFloat = 18
                let nearRight = abs(v.maxX - f.midX) <= abs(f.midX - v.minX)
                let nearTop = abs(v.maxY - f.midY) <= abs(f.midY - v.minY)
                let x = nearRight ? v.maxX - d - margin : v.minX + margin
                let y = nearTop ? v.maxY - d - margin : v.minY + margin
                return NSRect(x: x, y: y, width: d, height: d)
            }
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

    private static func localSwiftUIRect(_ rect: NSRect, in union: NSRect) -> CGRect {
        CGRect(
            x: rect.minX - union.minX,
            y: union.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    func collapse() {
        guard let p = panel, !collapsed, morph == nil else { return }
        let from = p.frame
        lastExpandedFrame = from
        UserDefaults.standard.set(NSStringFromRect(from), forKey: key)
        p.makeFirstResponder(nil)

        let targetShape = wantedStyle
        let fromRadius = p.squareCorners ? 0 : WidgetSize.cornerRadius
        let toRadius: CGFloat = targetShape == .circle ? Self.circleSize / 2 : Self.barHeight / 2
        shape = targetShape
        let to = collapsedFrame(from: from, current: nil)
        let union = from.union(to).insetBy(dx: -8, dy: -8)

        let stage = MorphStage(
            stageSize: union.size,
            fromRect: Self.localSwiftUIRect(from, in: union),
            toRect: Self.localSwiftUIRect(to, in: union),
            fromRadius: fromRadius,
            toRadius: toRadius,
            collapsing: true,
            targetShape: targetShape,
            frozenSize: from.size
        )

        morphGeneration += 1
        let gen = morphGeneration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var initTx = Transaction()
        initTx.disablesAnimations = true
        withTransaction(initTx) {
            morphPhase = false
            morph = stage
        }
        p.enterMorphStage(union: union)
        p.contentView?.layoutSubtreeIfNeeded()
        CATransaction.commit()

        let animDuration = 0.30
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            guard let self, self.morphGeneration == gen else { return }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: animDuration)) {
                self.morphPhase = true
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + animDuration + 0.03) { [weak self, weak p] in
            guard let self, let p, self.morphGeneration == gen else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                self.collapsed = true
                self.morph = nil
                self.morphPhase = false
            }
            p.isMorphing = false
            p.setFrame(to, display: false)
            self.lockSize(p)
            self.onShapeChange?()
            p.contentView?.layoutSubtreeIfNeeded()
            p.displayIfNeeded()
            CATransaction.commit()
        }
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
        guard let p = panel, collapsed, morph == nil else { return }
        let saved = lastExpandedFrame ?? savedFrame
        let size = saved?.size ?? WidgetSize.large
        lastExpandedFrame = nil
        UserDefaults.standard.removeObject(forKey: key)

        let from = p.frame
        let wasCircle = shape == .circle
        let fromRadius: CGFloat = wasCircle ? Self.circleSize / 2 : Self.barHeight / 2
        let target: NSRect
        if wasCircle, let saved {
            target = expandedFrame(size: saved.size, x: saved.minX, top: saved.maxY, panel: p)
        } else {
            let x = wasCircle ? from.maxX + 8 - size.width : from.minX
            let top = wasCircle ? from.maxY + 8 : from.maxY
            target = expandedFrame(size: size, x: x, top: top, panel: p)
        }
        let targetIsSquareNote = p.isNote && WindowSettings.shared.noteStyle != .widget
        let toRadius: CGFloat = targetIsSquareNote ? 0 : WidgetSize.cornerRadius
        let union = from.union(target).insetBy(dx: -8, dy: -8)

        let stage = MorphStage(
            stageSize: union.size,
            fromRect: Self.localSwiftUIRect(from, in: union),
            toRect: Self.localSwiftUIRect(target, in: union),
            fromRadius: fromRadius,
            toRadius: toRadius,
            collapsing: false,
            targetShape: shape,
            frozenSize: target.size
        )

        morphGeneration += 1
        let gen = morphGeneration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var initTx = Transaction()
        initTx.disablesAnimations = true
        withTransaction(initTx) {
            morphPhase = false
            morph = stage
        }
        p.enterMorphStage(union: union)
        p.contentView?.layoutSubtreeIfNeeded()
        CATransaction.commit()

        let animDuration = 0.30
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            guard let self, self.morphGeneration == gen else { return }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: animDuration)) {
                self.morphPhase = true
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + animDuration + 0.03) { [weak self, weak p] in
            guard let self, let p, self.morphGeneration == gen else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                self.collapsed = false
                self.morph = nil
                self.morphPhase = false
            }
            p.isMorphing = false
            p.minSize = self.normalMinSize
            p.setFrame(target, display: false)
            p.saveFrame(usingName: self.autosave)
            self.onShapeChange?()
            p.contentView?.layoutSubtreeIfNeeded()
            p.displayIfNeeded()
            CATransaction.commit()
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

/// 窗口最外层：静止时显示正常面板或角落小图标；收起/展开时在一个固定透明舞台内，
/// 由同一个 SwiftUI 视图以弹簧动画连续形变尺寸、位置、圆角与内容/图案渐变（借鉴 DynamicNotchKit / boring.notch）。
struct CollapsibleRoot<Content: View>: View {
    @ObservedObject var state: PanelState
    @EnvironmentObject var settings: WindowSettings
    @Environment(\.backdrop) private var backdrop
    @Environment(\.isNotePanel) private var isNote
    @Environment(\.colorScheme) private var colorScheme
    let content: Content

    var body: some View {
        let m = state.morph
        let activeRect = m.map { state.morphPhase ? $0.toRect : $0.fromRect }
        let activeRadius = m.map { state.morphPhase ? $0.toRadius : $0.fromRadius } ?? 0
        let mainOpacity: Double = {
            if let m { return (m.collapsing ? !state.morphPhase : state.morphPhase) ? 1 : 0 }
            return state.collapsed ? 0 : 1
        }()
        let collapsedOpacity: Double = {
            if let m { return (m.collapsing ? state.morphPhase : !state.morphPhase) ? 1 : 0 }
            return state.collapsed ? 1 : 0
        }()
        let mainScale: CGFloat = {
            if let m { return (m.collapsing ? !state.morphPhase : state.morphPhase) ? 1.0 : 0.88 }
            return 1.0
        }()
        let morphShape = RoundedRectangle(cornerRadius: activeRadius, style: .continuous)

        let isCircleTarget = (m?.targetShape ?? state.shape) == .circle
        let iconScale: CGFloat = {
            if let m { return (m.collapsing ? state.morphPhase : !state.morphPhase) ? 1.0 : 0.76 }
            return 1.0
        }()

        let cardBody = ZStack(alignment: .topLeading) {
            // 保持同一个 content 实例不被 if/else 销毁重建，保留便签编辑状态与滚动位置
            content
                .modifier(WidgetContainer())
                .modifier(RecedeEffect())
                .frame(width: m?.frozenSize.width, height: m?.frozenSize.height, alignment: .topLeading)
                .scaleEffect(mainScale, anchor: .topLeading)
                .opacity(mainOpacity)
                .allowsHitTesting(!state.collapsed && m == nil)
                .accessibilityHidden(mainOpacity == 0)

            Group {
                if isCircleTarget {
                    CollapsedCircle(state: state, inMorphStage: m != nil)
                        .scaleEffect(iconScale)
                } else {
                    CollapsedBar(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCircleTarget ? .center : .top)
            .opacity(collapsedOpacity)
            .allowsHitTesting(state.collapsed && m == nil)
            .accessibilityHidden(collapsedOpacity == 0)
        }
        .background {
            if m != nil {
                morphSurface
            }
        }
        .frame(
            minWidth: m == nil ? 0 : activeRect?.width,
            maxWidth: m == nil ? .infinity : activeRect?.width,
            minHeight: m == nil ? 0 : activeRect?.height,
            maxHeight: m == nil ? .infinity : activeRect?.height,
            alignment: .topLeading
        )
        .clipped()

        ZStack(alignment: .topLeading) {
            Color.clear
            cardBody
                .clipShape(morphShape)
                .overlay {
                    if m != nil {
                        morphShape.strokeBorder(
                            settings.translucent ? Color.white.opacity(0.26) : Color.primary.opacity(0.14),
                            lineWidth: 0.75
                        )
                    }
                }
                .offset(x: activeRect?.minX ?? 0, y: activeRect?.minY ?? 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.panelState, state)
    }

    @ViewBuilder
    private var morphSurface: some View {
        let systemDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if settings.translucent && !(isNote && settings.noteStyle != .widget) {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(Color(nsColor: backdrop.tint(dark: systemDark)))
            }
        } else {
            Rectangle().fill(Color(nsColor: .windowBackgroundColor))
        }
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

/// 缩成小图标：与形变动画末帧共用同一套 SwiftUI 毛玻璃材质，零切换闪烁，按住可拖动，点一下平滑展开
struct CollapsedCircle: View {
    @ObservedObject var state: PanelState
    @EnvironmentObject var settings: WindowSettings
    @Environment(\.backdrop) private var backdrop
    var inMorphStage = false
    @State private var hovering = false

    private var isMainPlan: Bool { state.autosave == "DailyPlanPanel" }

    var body: some View {
        let systemDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ZStack {
            if !inMorphStage {
                if settings.translucent {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(Color(nsColor: backdrop.tint(dark: systemDark)))
                    Circle().strokeBorder(Color.white.opacity(hovering ? 0.42 : 0.26), lineWidth: 0.75)
                } else {
                    Circle().fill(Color(nsColor: .windowBackgroundColor))
                    Circle().strokeBorder(Color.primary.opacity(hovering ? 0.24 : 0.14), lineWidth: 0.75)
                }
            }

            Image(systemName: isMainPlan ? "checklist" : state.icon)
                .font(.system(size: isMainPlan ? 17 : 16, weight: .semibold))
                .foregroundStyle(state.noteColor ?? (settings.translucent ? Color.white.opacity(0.95) : Color.primary))
        }
        .frame(width: PanelState.circleSize, height: PanelState.circleSize)
        .scaleEffect(!inMorphStage && hovering ? 1.07 : 1.0)
        .animation(.easeOut(duration: 0.14), value: hovering)
        .contentShape(Circle())
        .onHover { hovering = $0 }
        .help("\(state.title)：点一下展开，按住可拖动")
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
