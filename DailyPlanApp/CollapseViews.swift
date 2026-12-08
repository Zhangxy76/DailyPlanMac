import SwiftUI
import AppKit

// MARK: - 窗口缩小成一条（钉在最前面时不挡东西）

/// 一个浮动窗口的缩小状态
final class PanelState: ObservableObject {
    @Published var collapsed = false
    let title: String
    let icon: String
    let autosave: String              // 用来记住缩小前的大小（重启后也记得）
    var normalMinSize: NSSize         // 展开时的最小尺寸
    weak var panel: PlanPanel?

    static let barHeight: CGFloat = 40

    init(title: String, icon: String, autosave: String, normalMinSize: NSSize) {
        self.title = title; self.icon = icon; self.autosave = autosave; self.normalMinSize = normalMinSize
    }

    private var key: String { "collapsedFrame-\(autosave)" }

    /// 上次退出时是缩小的：接着缩小
    func restore() {
        guard let p = panel, UserDefaults.standard.string(forKey: key) != nil else { return }
        collapsed = true
        Self.setTrafficLights(p, hidden: true)
        p.minSize = NSSize(width: 200, height: Self.barHeight)
        p.maxSize = NSSize(width: 10_000, height: Self.barHeight)
        var f = p.frame
        if f.height != Self.barHeight {
            f.origin.y = f.maxY - Self.barHeight; f.size.height = Self.barHeight
            p.setFrame(f, display: true)
        }
    }

    func toggle() { collapsed ? expand() : collapse() }

    /// 缩小成一条时不显示左上角红黄绿三个按钮（不透明模式），就是干净的一条
    static func setTrafficLights(_ p: NSWindow, hidden: Bool) {
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            p.standardWindowButton(b)?.isHidden = hidden
        }
    }

    func collapse() {
        guard let p = panel, !collapsed else { return }
        UserDefaults.standard.set(NSStringFromRect(p.frame), forKey: key)
        p.makeFirstResponder(nil)
        collapsed = true
        Self.setTrafficLights(p, hidden: true)
        let f = p.frame
        p.minSize = NSSize(width: 200, height: Self.barHeight)
        p.maxSize = NSSize(width: 10_000, height: Self.barHeight)
        // 上边不动，往上收成一条
        p.setFrame(NSRect(x: f.minX, y: f.maxY - Self.barHeight, width: f.width, height: Self.barHeight),
                   display: true, animate: true)
    }

    func expand() {
        guard let p = panel, collapsed else { return }
        let saved = UserDefaults.standard.string(forKey: key).map(NSRectFromString)
        UserDefaults.standard.removeObject(forKey: key)
        let size = (saved?.size).flatMap { $0.height > Self.barHeight ? $0 : nil } ?? NSSize(width: p.frame.width, height: 520)
        p.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        p.minSize = normalMinSize
        // 从条现在的位置往下展开；屏幕下面放不下就往上挪
        let cur = p.frame
        var f = NSRect(x: cur.minX, y: cur.maxY - size.height, width: size.width, height: size.height)
        if let v = (p.screen ?? NSScreen.main)?.visibleFrame, f.minY < v.minY { f.origin.y = v.minY }
        collapsed = false
        Self.setTrafficLights(p, hidden: WindowSettings.shared.translucent)
        p.setFrame(f, display: true, animate: true)
    }
}

private struct PanelStateKey: EnvironmentKey { static let defaultValue: PanelState? = nil }
extension EnvironmentValues {
    var panelState: PanelState? {
        get { self[PanelStateKey.self] }
        set { self[PanelStateKey.self] = newValue }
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
                .opacity(state.collapsed ? 0 : 1)
                .allowsHitTesting(!state.collapsed)
                .accessibilityHidden(state.collapsed)
        }
        // 缩小时窗口只有一条高：从顶上对齐，藏起来的内容超出的部分剪掉（不然会把这一条挤出窗口）
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
        // 这一条从窗口最顶上开始（不透明时也盖住标题栏那块，不然会被挤到下面看不见）
        .overlay(alignment: .top) {
            if state.collapsed { CollapsedBar(state: state).ignoresSafeArea() }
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
            Image(systemName: state.icon).foregroundStyle(state.icon == "camera.macro" ? Color.pink : .secondary)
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
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { state.expand() }
        .background(WindowBackground())
        .help("双击放大")
    }
}

/// 缩小按钮（放在每个窗口右上角，钉住按钮旁边）
struct CollapseButton: View {
    @Environment(\.panelState) private var state

    var body: some View {
        if let state {
            Button { state.collapse() } label: {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
            }
            .buttonStyle(.borderless)
            .help("缩小成一条（钉在最前面时不挡东西）")
        }
    }
}
