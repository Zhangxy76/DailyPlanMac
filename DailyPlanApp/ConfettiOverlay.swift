import AppKit
import QuartzCore

/// 轻量级 Core Animation 彩花/五彩纸屑特效层：
/// - 仅在勾选完成时按需显示透明穿透窗口（ignoresMouseEvents = true），不挡任何点击
/// - 纯 GPU CALayer 动画，无常驻 Timer / SwiftUI 重绘，动画结束自动清理并隐藏窗口
@MainActor
final class ConfettiController {
    static let shared = ConfettiController()

    private var overlayPanel: NSPanel?
    private var activeGenerations = 0

    private let palette: [NSColor] = [
        NSColor(srgbRed: 0.99, green: 0.36, blue: 0.42, alpha: 1), // 珊瑚红
        NSColor(srgbRed: 1.00, green: 0.72, blue: 0.16, alpha: 1), // 明黄
        NSColor(srgbRed: 0.22, green: 0.78, blue: 0.56, alpha: 1), // 薄荷绿
        NSColor(srgbRed: 0.23, green: 0.60, blue: 0.98, alpha: 1), // 天蓝
        NSColor(srgbRed: 0.66, green: 0.44, blue: 0.98, alpha: 1), // 紫罗兰
        NSColor(srgbRed: 1.00, green: 0.54, blue: 0.24, alpha: 1), // 活力橙
    ]

    private init() {}

    /// 勾选完成任务后调用：在鼠标勾选处绽放小朵彩花；若当天所有在学任务已全部清零，再放一次更大的庆祝烟花
    func celebrateCheck(store: PlanStore) {
        guard WindowSettings.shared.confettiEnabled else { return }
        let clickPoint = NSEvent.mouseLocation
        burstSmall(at: clickPoint)
        if Self.isAllTodayCleared(store) {
            let anchor = grandAnchor(near: clickPoint)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.burstGrand(around: anchor)
            }
        }
    }

    private static func isAllTodayCleared(_ store: PlanStore) -> Bool {
        let activeItems = TodaySummaryView.items(store).filter { !$0.resting }
        guard !activeItems.isEmpty else { return false }
        var total = 0
        for item in activeItems {
            let group = TodayGroup(item, store: store)
            total += group.tasks.count
            if group.tasks.contains(where: { !$0.done }) { return false }
        }
        return total > 0
    }

    private func grandAnchor(near point: NSPoint) -> NSPoint {
        if let panel = AppDelegate.shared.panel, panel.isVisible, panel.collapseState?.collapsed != true,
           panel.frame.insetBy(dx: -40, dy: -40).contains(point) {
            return NSPoint(x: panel.frame.midX, y: panel.frame.midY + panel.frame.height * 0.12)
        }
        if let key = NSApp.keyWindow, key.isVisible, key.frame.contains(point) {
            return NSPoint(x: key.frame.midX, y: key.frame.midY + key.frame.height * 0.1)
        }
        return point
    }

    private func ensureOverlay(covering screen: NSScreen) -> (NSPanel, CALayer)? {
        let panel: NSPanel
        if let existing = overlayPanel {
            panel = existing
        } else {
            let p = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.hidesOnDeactivate = false
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            view.layer?.masksToBounds = false
            p.contentView = view
            overlayPanel = p
            panel = p
        }
        if panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: false)
            panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
        }
        guard let rootLayer = panel.contentView?.layer else { return nil }
        panel.orderFrontRegardless()
        return (panel, rootLayer)
    }

    private func screen(for point: NSPoint) -> NSScreen {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func burstSmall(at screenPoint: NSPoint) {
        let targetScreen = screen(for: screenPoint)
        guard let (panel, rootLayer) = ensureOverlay(covering: targetScreen) else { return }
        let local = NSPoint(x: screenPoint.x - panel.frame.minX, y: screenPoint.y - panel.frame.minY)
        spawnParticles(in: rootLayer, origin: local, count: 20, minRadius: 24, maxRadius: 64,
                       gravity: 34, duration: 0.78, scaleRange: 0.8...1.15)
    }

    private func burstGrand(around center: NSPoint) {
        let targetScreen = screen(for: center)
        guard let (panel, rootLayer) = ensureOverlay(covering: targetScreen) else { return }
        let base = NSPoint(x: center.x - panel.frame.minX, y: center.y - panel.frame.minY)
        let offsets: [(dx: CGFloat, dy: CGFloat, delay: TimeInterval, count: Int)] = [
            (0, 12, 0.0, 32),
            (-58, -14, 0.12, 22),
            (58, -8, 0.22, 22),
        ]
        for wave in offsets {
            let pt = NSPoint(x: base.x + wave.dx, y: base.y + wave.dy)
            if wave.delay == 0 {
                spawnParticles(in: rootLayer, origin: pt, count: wave.count, minRadius: 55, maxRadius: 165,
                               gravity: 88, duration: 1.25, scaleRange: 1.0...1.5)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + wave.delay) { [weak self] in
                    guard let self, let (_, layer) = self.ensureOverlay(covering: targetScreen) else { return }
                    self.spawnParticles(in: layer, origin: pt, count: wave.count, minRadius: 48, maxRadius: 145,
                                        gravity: 82, duration: 1.18, scaleRange: 0.95...1.45)
                }
            }
        }
    }

    private func spawnParticles(in rootLayer: CALayer,
                                origin: NSPoint,
                                count: Int,
                                minRadius: CGFloat,
                                maxRadius: CGFloat,
                                gravity: CGFloat,
                                duration: CFTimeInterval,
                                scaleRange: ClosedRange<CGFloat>) {
        let container = CALayer()
        container.frame = rootLayer.bounds
        rootLayer.addSublayer(container)

        activeGenerations += 1
        let now = CACurrentMediaTime()

        for i in 0..<count {
            let particle = CALayer()
            let color = palette[i % palette.count]
            let isDot = i % 3 == 0
            let scale = CGFloat.random(in: scaleRange)
            let w: CGFloat = (isDot ? 5.0 : 6.5) * scale
            let h: CGFloat = (isDot ? 5.0 : 3.4) * scale
            particle.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            particle.cornerRadius = isDot ? w / 2 : 1.0
            particle.backgroundColor = color.cgColor
            particle.position = origin
            particle.opacity = 0
            container.addSublayer(particle)

            // 均匀分布角度并叠加随机扰动，避免粒子扎堆
            let baseAngle = (CGFloat(i) / CGFloat(count)) * .pi * 2
            let angle = baseAngle + CGFloat.random(in: -0.22...0.22)
            let radius = CGFloat.random(in: minRadius...maxRadius)
            let dx = cos(angle) * radius
            let dy = sin(angle) * radius
            let endPoint = CGPoint(x: origin.x + dx, y: origin.y + dy - gravity * CGFloat.random(in: 0.65...1.25))
            let midPoint = CGPoint(x: origin.x + dx * 0.62, y: origin.y + dy * 0.72)

            let path = CGMutablePath()
            path.move(to: origin)
            path.addQuadCurve(to: endPoint, control: midPoint)

            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = path
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.84, 0.34, 1.0)

            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = CGFloat.random(in: 0...(.pi * 2))
            spin.toValue = (spin.fromValue as! CGFloat) + CGFloat.random(in: -5.5...5.5)

            let pop = CAKeyframeAnimation(keyPath: "transform.scale")
            pop.values = [0.25, 1.15, 0.95, 0.55]
            pop.keyTimes = [0.0, 0.16, 0.55, 1.0]

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.0, 1.0, 1.0, 0.0]
            fade.keyTimes = [0.0, 0.08, 0.58, 1.0]

            let group = CAAnimationGroup()
            group.animations = [move, spin, pop, fade]
            group.duration = duration * Double.random(in: 0.86...1.08)
            group.beginTime = now + Double.random(in: 0...0.03)
            group.fillMode = .forwards
            group.isRemovedOnCompletion = false
            particle.add(group, forKey: "confetti")
        }

        let cleanupDelay = duration + 0.18
        DispatchQueue.main.asyncAfter(deadline: .now() + cleanupDelay) { [weak self, weak container] in
            container?.removeFromSuperlayer()
            guard let self else { return }
            self.activeGenerations = max(0, self.activeGenerations - 1)
            if self.activeGenerations == 0 {
                self.overlayPanel?.orderOut(nil)
            }
        }
    }
}
