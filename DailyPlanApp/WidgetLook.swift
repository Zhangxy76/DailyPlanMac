import SwiftUI
import AppKit

// MARK: - 底色：计划书和便签各一套，互不影响。以后调底色只改这里

/// 一个窗口的底色。只画在最底下一层（像小组件的 containerBackground），内容层不画底色。
/// 背景统一、不给调：半透明时就是“像系统小组件的玻璃”，只有设置里的“半透明”开关。
/// 半透明时和 WordNote 一样：白天（浅色外观）几乎不铺底、透亮；晚上（深色外观）铺一层深色、暗透；字一直是浅色。
/// 置顶 / 普通的窗口正压着别的 App 的窗口时：底色自动加深（over*），白天浅底深字、晚上深底浅字；没压着就恢复通透
struct Backdrop {
    /// 半透明时玻璃下面那层：白天只有一点点白、晚上的深色底
    let lightTint: NSColor
    let darkTint: NSColor
    /// 正压着别的 App 的窗口时的底色：深很多，后面的内容不会干扰看字
    let overLightTint = NSColor(white: 0.98, alpha: 0.88)
    let overDarkTint = NSColor(white: 0.08, alpha: 0.78)
    /// 自己定模糊程度时，底色至少要有这么一点（系统只模糊有颜色的地方）
    let minAlpha: CGFloat
    /// 背后模糊的半径（和系统桌面小组件差不多）
    let blurRadius: Int32

    /// 计划书（主窗口、每本书的单独窗口）
    static let plan = Backdrop(lightTint: NSColor(white: 1, alpha: 0.04),
                               darkTint: NSColor(white: 0.08, alpha: 0.35),
                               minAlpha: 0.02, blurRadius: 10)
    /// 便签（Today、便签）
    static let note = Backdrop(lightTint: NSColor(white: 1, alpha: 0.04),
                               darkTint: NSColor(white: 0.08, alpha: 0.35),
                               minAlpha: 0.02, blurRadius: 10)

    /// 半透明时的底色。和 WordNote 一样：退后（vibrant / 单色）时底色照样留着，只去掉颜色（见 RecedeEffect）
    func tint(dark: Bool, overApps: Bool) -> NSColor {
        if overApps { return dark ? overDarkTint : overLightTint }
        return dark ? darkTint : lightTint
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
    @Environment(\.widgetReceded) private var receded

    func body(content: Content) -> some View {
        let ink = WidgetInk(receded: receded)
        GeometryReader { geo in
            let styled = content
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .environment(\.panelFamily, PanelFamily(geo.size))
                .containerShape(RoundedRectangle(cornerRadius: WidgetSize.cornerRadius, style: .continuous))
            if settings.translucent {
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
