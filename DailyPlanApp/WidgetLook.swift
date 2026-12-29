import SwiftUI
import AppKit

// 计划和两种便签共用底色，只跟随系统外观。
struct Backdrop {
    let minAlpha: CGFloat = 0.02
    func blurRadius(dark: Bool) -> Int32 { dark ? 10 : 8 }
    static let plan = Backdrop()
    static let note = plan

    func tint(dark: Bool) -> NSColor {
        if dark { return NSColor(white: 0.08, alpha: 0.78) }
        return NSColor(srgbRed: 16.0 / 255, green: 16.0 / 255, blue: 24.0 / 255, alpha: 0.22)
    }

    /// 自己定模糊程度时，铺在玻璃下面的那层
    func blurBase(_ tint: NSColor) -> NSColor {
        tint.withAlphaComponent(max(tint.alphaComponent, minAlpha))
    }
}

private struct BackdropKey: EnvironmentKey { static let defaultValue = Backdrop.plan }
extension EnvironmentValues {
    var backdrop: Backdrop {
        get { self[BackdropKey.self] }
        set { self[BackdropKey.self] = newValue }
    }
}

/// 窗口底色：半透明时交给最底层的玻璃（透出桌面），不透明时铺系统的窗口底色
struct WindowBackground: View {
    @EnvironmentObject var settings: WindowSettings
    var body: some View {
        if settings.translucent { Color.clear } else { Color(nsColor: .windowBackgroundColor) }
    }
}

// MARK: - 档位：窗口现在是小 / 中 / 大 / 特大哪一档（像小组件的 widgetFamily）

enum PanelFamily {
    case small, medium, large, extraLarge

    /// 按窗口实际大小算，不写死：矮的（一格高）是小 / 中，宽的是特大
    init(_ size: CGSize) {
        let cell = WidgetSize.cell
        let tall = size.height >= cell * 1.5
        if !tall { self = size.width >= cell * 1.5 ? .medium : .small }
        else { self = size.width >= cell * 3 ? .extraLarge : .large }
    }

    /// 一格高（小、中）：行只显示一行，次要的说明不显示，免得挤出去
    var isShort: Bool { self == .small || self == .medium }
}

private struct PanelFamilyKey: EnvironmentKey { static let defaultValue = PanelFamily.large }
private struct WidgetRecededKey: EnvironmentKey { static let defaultValue = false }
private struct IsNotePanelKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var panelFamily: PanelFamily {
        get { self[PanelFamilyKey.self] }
        set { self[PanelFamilyKey.self] = newValue }
    }
    /// 现在是单色（退后）的样子：半透明的装饰底不画，跟系统小组件去掉背景一样
    var widgetReceded: Bool {
        get { self[WidgetRecededKey.self] }
        set { self[WidgetRecededKey.self] = newValue }
    }
    var isNotePanel: Bool {
        get { self[IsNotePanelKey.self] }
        set { self[IsNotePanelKey.self] = newValue }
    }
}

// MARK: - 外框：圆角、档位、文字灰阶

/// 套在每个浮动窗口最外层：
/// - 外框形状是 28 点连续圆角，里面的卡片用 ContainerRelativeShape，圆角自动跟外框同心
/// - 按窗口大小给出档位
/// - 半透明时文字用不透明的灰阶（主要白、次要浅灰、再次要深灰），不用“白色 + 透明度”
struct WidgetContainer: ViewModifier {
    @EnvironmentObject var settings: WindowSettings
    @Environment(\.widgetReceded) private var receded
    @Environment(\.isNotePanel) private var isNote

    func body(content: Content) -> some View {
        let ink = WidgetInk(receded: receded)
        let radius: CGFloat = (isNote && settings.noteStyle != .widget) ? 0 : WidgetSize.cornerRadius
        GeometryReader { geo in
            let styled = content
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .environment(\.panelFamily, PanelFamily(geo.size))
                .containerShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            if settings.translucent && !(isNote && settings.noteStyle != .widget) {
                styled.foregroundStyle(ink.primary, ink.secondary, ink.tertiary)
            } else {
                styled
            }
        }
    }
}

/// 半透明时的文字灰阶（不透明），跟着窗口外观走（见 applyLook）：
/// - 深色外观（通透时一直是；加深时是晚上）：浅色字，和 WordNote 用同一套，退后时暗一点点
/// - 浅色外观（白天加深时，浅色底）：深色字
struct WidgetInk {
    var receded = false
    var primary: Color { ink(light: 0.10, dark: receded ? 0.90 : 0.97) }
    var secondary: Color { ink(light: 0.36, dark: receded ? 0.82 : 0.84) }
    var tertiary: Color { ink(light: 0.46, dark: receded ? 0.60 : 0.64) }

    private func ink(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { ap in
            NSColor(white: ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light, alpha: 1)
        })
    }
}

extension View {
    /// 卡片底：圆角跟外框同心（ContainerRelativeShape）；单色（退后）时不画，跟系统小组件去背景一样
    func widgetCard<S: ShapeStyle>(_ style: S) -> some View { modifier(WidgetCard(style: style)) }
}

private struct WidgetCard<S: ShapeStyle>: ViewModifier {
    let style: S
    @Environment(\.widgetReceded) private var receded
    func body(content: Content) -> some View {
        content.background {
            if !receded { ContainerRelativeShape().fill(style) }
        }
    }
}

/// 浮动窗口的可拖拽空白区（不拦截点击，仅由 PlanPanel 在非按钮区域触发窗口拖动）
struct PanelDragHandle: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? PlanPanel)?.addDragHandle(self)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ nsView: Marker, context: Context) {}
}
