import SwiftUI
import UIKit
import QuartzCore

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **深空背景 · Core Animation 直驱**（build 1052 · 2026-12-27）⭐⭐⭐⭐⭐
//
//  用户：「UI 滑动有时候会掉帧」+「**不能缩减动画**」+「动画质量要增加」
//
//  ⚠️ 旧版为什么会在滑动时掉帧：
//    · TerminalBackdrop 用 TimelineView(.animation) **每帧**重算一棵 SwiftUI 树
//      （3 个 RadialGradient + drawingGroup + 2 个 Canvas + GeometryReader）
//      ⇒ 120Hz 下主线程每帧都有活 ⇒ 一滚动就抢帧预算 ⭐
//    · 而且「滚动时冻结背景」= **把动画停了**（上一版为了省帧预算的权宜）
//
//  ⚠️ 这一版怎么做到「**不砍动画反而更顺**」：
//    · 渐变/星点**各画一次**成位图（CGImage，NSCache 复用）⇒ 之后只有图层合成
//    · 漂移 / 缩放 / 星屑闪烁 / 辉光呼吸 全是 **CABasicAnimation**
//      ⇒ 插值在 **render server** 上跑（主线程零逐帧开销）⭐⭐⭐
//    · 滚动时**照常漂移**（不再冻结）⇒ 动画一点没少，反而滚动中也在动 ⭐⭐⭐
//    · 三颗光球各有周期 + 相位、星屑两层错相、辉光慢呼吸 ⇒ 观感更有层次
//    （数值全部来自 Core/BackdropMotion.swift —— 单一真相，探针钉死）
//
//  ⚠️ 不许做的事（门禁 test/backdrop-ca.test.js 钉住）：
//    · 不许回到 TimelineView / Canvas 每帧重画
//    · 不许 .blur / drawingGroup（大面积逐帧重画）
//    · 不许把 reduceMotion（无障碍）漏掉：开了就静态不动
// ══════════════════════════════════════════════════════════════════

// MARK: - 烘焙纹理（一次画好，跨页面共享）

/// 径向渐变 + 星点图：**只画一次**进 CGImage，交给 CALayer.contents 合成。
/// 缓存是静态的 ⇒ 5 个 tab 页各自一个背景视图，纹理只一份（内存不翻倍）⭐⭐⭐
private enum BackdropTextures {
    /// 预算：两套配色 ×（3 辉光 + 3 光球）≈ 3MB + 星图（按屏幕尺寸）≈ 6~12MB
    private static let cache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>()
        c.countLimit = 24
        c.totalCostLimit = 64 << 20
        return c
    }()

    /// 径向渐变：中心 color（已带 alpha）→ 边缘全透明
    static func radial(_ color: UIColor, diameter: Int = 256) -> CGImage? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        _ = color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = String(format: "radial-%.3f-%.3f-%.3f-%.3f-%d", r, g, b, a, diameter) as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let size = CGSize(width: diameter, height: diameter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1          // 位图就是 diameter×diameter 像素（渐变是低频信号 ⇒ 放大不糊）
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            let clear = color.withAlphaComponent(0).cgColor
            guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: [color.cgColor, clear] as CFArray,
                                        locations: nil) else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            cg.drawRadialGradient(grad,
                                  startCenter: center, startRadius: 0,
                                  endCenter: center, endRadius: size.width / 2,
                                  options: [])
        }
        guard let out = image.cgImage else { return nil }
        cache.setObject(out, forKey: key, cost: diameter * diameter * 4)
        return out
    }

    /// 星点图：与旧 SwiftUI StarField 的 Canvas **逐点同序同种子** ⇒ 星点位置一模一样
    static func stars(width: CGFloat, height: CGFloat, scale: CGFloat,
                      seed seedValue: UInt64, dark: Bool) -> CGImage? {
        let pxW = max(1, Int((width * scale).rounded(.up)))
        let pxH = max(1, Int((height * scale).rounded(.up)))
        let key = "stars-\(pxW)x\(pxH)-\(seedValue)-\(dark ? 1 : 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let size = CGSize(width: pxW, height: pxH)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            // 固定种子 xorshift64（与 StarField 同一套算法、同一调用顺序）
            var seed = seedValue
            func rnd() -> Double {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return Double(seed % 10000) / 10000.0
            }
            let cols = 12, rows = 26
            let w = CGFloat(pxW), h = CGFloat(pxH)
            for r in 0..<rows {
                for c in 0..<cols {
                    let x = w * (CGFloat(c) + CGFloat(rnd() * 0.9)) / CGFloat(cols)
                    let y = h * (CGFloat(r) + CGFloat(rnd() * 0.9)) / CGFloat(rows)
                    let r0 = CGFloat(0.6 + rnd() * 0.9) * scale
                    let dot: UIColor
                    if dark {
                        dot = UIColor.white.withAlphaComponent(CGFloat(0.35 + rnd() * 0.45))
                    } else {
                        dot = UIColor(red: 0.42, green: 0.50, blue: 0.86,
                                      alpha: CGFloat(0.10 + rnd() * 0.16))
                    }
                    cg.setFillColor(dot.cgColor)
                    cg.fillEllipse(in: CGRect(x: x, y: y, width: r0, height: r0))
                }
            }
        }
        guard let out = image.cgImage else { return nil }
        cache.setObject(out, forKey: key, cost: pxW * pxH * 4)
        return out
    }
}

// MARK: - 背景视图（3 辉光 + 3 光球 + 2 层星图，全部图层）

final class TerminalBackdropFieldView: UIView {
    /// 深色 / 浅色（由 SwiftUI 的 colorScheme 传进来；变化时换一套烘焙纹理）
    var isDark: Bool = true {
        didSet { if oldValue != isDark { refreshIfNeeded() } }
    }

    private var glowLayers: [CALayer] = []
    private var orbLayers: [CALayer] = []
    private var twinkleLayers: [CALayer] = []
    private let staticStarLayer = CALayer()

    /// 上一次「配色 + 尺寸 + 无障碍」的签名（变了才重建，避免 layout 里反复加动画）
    private var lastSignature = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = true
        buildLayers()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reduceMotionChanged),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appForeground),
                                               name: UIApplication.willEnterForegroundNotification,
                                               object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: 图层骨架（一次性建好，之后只改 contents / frame / 动画）

    private func buildLayers() {
        for _ in 0..<3 {
            let l = CALayer()
            l.contentsGravity = .resize
            l.masksToBounds = true
            l.opacity = 1
            layer.addSublayer(l)
            glowLayers.append(l)
        }
        for _ in 0..<3 {
            let l = CALayer()
            l.contentsGravity = .resize
            l.masksToBounds = true
            l.opacity = 1
            layer.addSublayer(l)
            orbLayers.append(l)
        }
        staticStarLayer.contentsGravity = .resize
        staticStarLayer.opacity = Float(BackdropMotion.starStaticOpacity)
        layer.addSublayer(staticStarLayer)
        for _ in 0..<BackdropMotion.starTwinklePhases.count {
            let l = CALayer()
            l.contentsGravity = .resize
            layer.addSublayer(l)
            twinkleLayers.append(l)
        }
    }

    // MARK: 布局 / 刷新

    override func layoutSubviews() {
        super.layoutSubviews()
        refreshIfNeeded()
    }

    /// 配色 / 尺寸 / 无障碍 任一变了 ⇒ 换纹理 + 重排 + 重挂动画。
    /// 签名没变 ⇒ 什么都不做（绝不每帧重挂动画）⭐⭐⭐
    private func refreshIfNeeded() {
        let size = bounds.size
        let reduce = UIAccessibility.isReduceMotionEnabled
        let sig = "\(isDark ? 1 : 0)-\(Int(size.width.rounded()))x\(Int(size.height.rounded()))-\(reduce ? 1 : 0)"
        guard sig != lastSignature else { return }
        lastSignature = sig
        guard size.width > 0, size.height > 0 else { return }
        applyStyle(size: size)
        layoutFrames(size: size)
        applyAnimations(reduce: reduce)
    }

    @objc private func reduceMotionChanged() { refreshIfNeeded() }

    /// 回前台重挂一次（CA 动画在后台被系统摘掉时也能恢复）
    @objc private func appForeground() {
        lastSignature = ""
        refreshIfNeeded()
    }

    // MARK: 纹理（烘焙一次）

    private func applyStyle(size: CGSize) {
        let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        func resolved(_ color: Color, _ alpha: Double) -> UIColor {
            let base = UIColor(color).resolvedColor(with: traits)
            return base.withAlphaComponent(CGFloat(alpha))
        }

        let glows: [Color] = [Terminal.glow1, Terminal.glow2, Terminal.glow3]
        for (i, l) in glowLayers.enumerated() {
            let alpha = BackdropMotion.glowBaseOpacity(i, dark: isDark)
            let c = resolved(glows[min(i, glows.count - 1)], alpha)
            l.contents = BackdropTextures.radial(c)
            l.opacity = Float(alpha)
        }

        let orbs: [Color] = [Terminal.orb1, Terminal.orb2, Terminal.orb3]
        for (i, l) in orbLayers.enumerated() {
            let c = resolved(orbs[min(i, orbs.count - 1)], BackdropMotion.orbAlpha)
            l.contents = BackdropTextures.radial(c)
            l.opacity = 1
        }

        // 星图：屏幕尺寸 × min(scale, 2) 的位图（缓存命中 ⇒ 切换配色/旋转不用重画）
        let scale = min(UIScreen.main.scale, 2)
        if let img = BackdropTextures.stars(width: size.width, height: size.height, scale: scale,
                                            seed: 0x9E3779B97F4A7C15, dark: isDark) {
            staticStarLayer.contents = img
        }
        for l in twinkleLayers {
            if let img = BackdropTextures.stars(width: size.width, height: size.height, scale: scale,
                                                seed: 0x85EBCA6B24C27929, dark: isDark) {
                l.contents = img
            }
        }
    }

    // MARK: 几何（与旧 SwiftUI 版的坐标/尺寸逐字一致）

    private func layoutFrames(size: CGSize) {
        let w = size.width, h = size.height
        let m = max(w, h), n = min(w, h)

        let glowSpec: [(CGFloat, CGFloat, CGFloat)] = [
            (w * 0.15, -h * 0.10, m * 1.05),
            (w * 1.05, h * 0.25, m * 0.95),
            (w * 0.62, h * 0.45, m * 0.62),
        ]
        for (i, l) in glowLayers.enumerated() {
            let spec = glowSpec[min(i, glowSpec.count - 1)]
            l.bounds = CGRect(x: 0, y: 0, width: spec.2, height: spec.2)
            l.position = CGPoint(x: spec.0, y: spec.1)
        }

        let orbSpec: [(CGFloat, CGFloat, CGFloat)] = [
            (w * 0.16, h * 0.08, n * 0.62),
            (w * 0.84, h * 0.72, n * 0.56),
            (w * 0.72, h * 0.45, n * 0.42),
        ]
        for (i, l) in orbLayers.enumerated() {
            let spec = orbSpec[min(i, orbSpec.count - 1)]
            l.bounds = CGRect(x: 0, y: 0, width: spec.2, height: spec.2)
            l.position = CGPoint(x: spec.0, y: spec.1)
            l.transform = CATransform3DIdentity
        }

        for l in [staticStarLayer] + twinkleLayers {
            l.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            l.position = CGPoint(x: w / 2, y: h / 2)
        }
    }

    // MARK: 动画（render server 直驱；主线程零逐帧）

    /// render server 上跑的单向动画（autoreverses 回来 = 一整周期）
    private func loopAnimation(keyPath: String, from: Any, to: Any,
                               halfDuration: Double, offset: Double,
                               begin: CFTimeInterval) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.duration = halfDuration
        a.beginTime = begin
        a.timeOffset = offset
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.isRemovedOnCompletion = false
        a.fillMode = .both
        return a
    }

    private func applyAnimations(reduce: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 幂等：先清掉旧动画（尺寸/配色/无障碍变化会再来一遍）
        for l in glowLayers { l.removeAllAnimations() }
        for l in orbLayers { l.removeAllAnimations() }
        for l in twinkleLayers { l.removeAllAnimations() }

        if reduce {
            // 无障碍「减弱动态效果」：静态就位（不是砍，是系统要求）
            for l in orbLayers { l.transform = CATransform3DIdentity }
            for l in twinkleLayers {
                l.opacity = Float(BackdropMotion.twinkleOpacity(progress: 0.5))
            }
            for (i, l) in glowLayers.enumerated() {
                l.opacity = Float(BackdropMotion.glowBaseOpacity(i, dark: isDark))
            }
        } else {
            let now = CACurrentMediaTime()

            // ① 光球：各自周期 + 各自相位（质量升级：不再同相位一起晃）
            for (i, l) in orbLayers.enumerated() {
                let half = BackdropMotion.halfCycle(BackdropMotion.orbCycle(i))
                let offset = BackdropMotion.orbPhase(i) * half
                let baseX = l.position.x, baseY = l.position.y
                l.add(loopAnimation(keyPath: "position.x",
                                    from: baseX,
                                    to: baseX + CGFloat(BackdropMotion.driftX),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "driftX")
                l.add(loopAnimation(keyPath: "position.y",
                                    from: baseY,
                                    to: baseY + CGFloat(BackdropMotion.driftY),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "driftY")
                l.add(loopAnimation(keyPath: "transform.scale",
                                    from: 1.0,
                                    to: 1.0 + CGFloat(BackdropMotion.scaleRise),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "driftScale")
            }

            // ② 星屑：两层错相闪烁（0.18 ↔ 0.48）
            for (i, l) in twinkleLayers.enumerated() {
                let half = BackdropMotion.halfCycle(BackdropMotion.twinkleCycle)
                let offset = BackdropMotion.twinklePhase(i) * half
                l.opacity = Float(BackdropMotion.twinkleLow)
                l.add(loopAnimation(keyPath: "opacity",
                                    from: CGFloat(BackdropMotion.twinkleLow),
                                    to: CGFloat(BackdropMotion.twinkleHigh),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "twinkle")
            }

            // ③ 辉光：慢呼吸 ±8%（均值不变）
            for (i, l) in glowLayers.enumerated() {
                let base = BackdropMotion.glowBaseOpacity(i, dark: isDark)
                let depth = BackdropMotion.glowPulseDepth
                let half = BackdropMotion.halfCycle(BackdropMotion.glowPulseCycle)
                let offset = BackdropMotion.glowPulsePhase(i) * half
                l.opacity = Float(base)
                l.add(loopAnimation(keyPath: "opacity",
                                    from: CGFloat(base * (1 - depth)),
                                    to: CGFloat(base * (1 + depth)),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "breathe")
            }
        }

        CATransaction.commit()
    }
}

// MARK: - SwiftUI 桥

/// 深空背景的图层场（替代旧 TimelineView 那棵每帧重算的树）
struct TerminalBackdropField: UIViewRepresentable {
    /// 深色 / 浅色（决定用哪一套烘焙纹理）
    var isDark: Bool

    func makeUIView(context: Context) -> TerminalBackdropFieldView {
        let view = TerminalBackdropFieldView()
        view.isDark = isDark
        return view
    }

    func updateUIView(_ uiView: TerminalBackdropFieldView, context: Context) {
        if uiView.isDark != isDark { uiView.isDark = isDark }
    }
}
