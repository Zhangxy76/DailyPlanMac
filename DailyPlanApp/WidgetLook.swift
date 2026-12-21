import SwiftUI
import AppKit

// MARK: - 底色：计划书和便签各一套，互不影响。以后调底色只改这里

/// 一个窗口的底色。只画在最底下一层（像小组件的 containerBackground），内容层不画底色
struct Backdrop {
    /// 不透明（有窗框）时铺在内容下面的材质
    let opaqueFill: Material
    /// 半透明（小组件样式）时玻璃下面那层的颜色：白度
    let tintWhite: CGFloat
    /// 半透明时底色浓度，按“玻璃底色”三档：[最透, 加一点, 再浓]。系统浅色（白天）/ 深色（晚上）各一组
    let lightAlphas: [CGFloat]
    let darkAlphas: [CGFloat]
    /// 自己定模糊程度时，底色至少要有这么一点（系统只模糊有颜色的地方）
    let minAlpha: CGFloat

    /// 计划书（主窗口、每本书的单独窗口）
    static let plan = Backdrop(opaqueFill: .regularMaterial, tintWhite: 0.08,
                               lightAlphas: [0, 0.18, 0.35], darkAlphas: [0.35, 0.5, 0.65], minAlpha: 0.02)
    /// 今日便签
    static let note = Backdrop(opaqueFill: .regularMaterial, tintWhite: 0.08,
                               lightAlphas: [0, 0.18, 0.35], darkAlphas: [0.35, 0.5, 0.65], minAlpha: 0.02)

    /// 半透明时的底色。退后（单色）时跟系统小组件一样去掉底色，只剩模糊
    func tint(level: Int, dark: Bool, receded: Bool) -> NSColor {
        let l = max(0, min(2, level))
        return NSColor(white: tintWhite, alpha: receded ? 0 : (dark ? darkAlphas[l] : lightAlphas[l]))
    }

    /// 自己定模糊程度时，铺在玻璃下面的那层
    func blurBase(_ tint: NSColor) -> NSColor {
        NSColor(white: tintWhite, alpha: max(tint.alphaComponent, minAlpha))
    }
}

private struct BackdropKey: EnvironmentKey { static let defaultValue = Backdrop.plan }
extension EnvironmentValues {
    var backdrop: Backdrop {
        get { self[BackdropKey.self] }
        set { self[BackdropKey.self] = newValue }
    }
}

/// 窗口底色：半透明时交给最底层的玻璃（透出桌面），不透明时铺这个窗口自己的材质
struct WindowBackground: View {
    @EnvironmentObject var settings: WindowSettings
    @Environment(\.backdrop) private var backdrop
    var body: some View {
        if settings.translucent { Color.clear } else { Rectangle().fill(backdrop.opaqueFill) }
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
}

// MARK: - 外框：圆角、档位、文字灰阶

/// 套在每个浮动窗口最外层：
/// - 外框形状是 28 点连续圆角，里面的卡片用 ContainerRelativeShape，圆角自动跟外框同心
/// - 按窗口大小给出档位
/// - 半透明时文字用不透明的灰阶（主要白、次要浅灰、再次要深灰），不用“白色 + 透明度”
struct WidgetContainer: ViewModifier {
    @EnvironmentObject var settings: WindowSettings

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let styled = content
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .environment(\.panelFamily, PanelFamily(geo.size))
                .containerShape(RoundedRectangle(cornerRadius: WidgetSize.cornerRadius, style: .continuous))
            if settings.translucent {
                styled.foregroundStyle(WidgetInk.primary, WidgetInk.secondary, WidgetInk.tertiary)
            } else {
                styled
            }
        }
    }
}

/// 半透明时的文字灰阶（不透明）
enum WidgetInk {
    static let primary = Color(white: 0.9)
    static let secondary = Color(white: 0.62)
    static let tertiary = Color(white: 0.42)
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
