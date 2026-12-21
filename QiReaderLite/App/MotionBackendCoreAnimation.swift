import SwiftUI
import UIKit
import QuartzCore

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐ **MotionEngine · CoreAnimation 后端**（2026-12-20 动画引擎 2A 接线）⭐⭐⭐
//
//  2A 启用：blockEnter / tabBump / shimmer（MotionEngine.flags.caEnabled）。
//  行级 cardEnter 不登记（每行一个 UIView 宿主 ⇒ 成本比省的多，设计稿 §4）。
//
//  ⚠️⚠️⚠️ 两条契约（G6 / I4①）：
//    ① 只服务 MotionPolicy.caRegisteredKinds 里**已登记**的 kind——未登记一律 SwiftUI ⭐⭐⭐
//    ② 必须**隔一帧提交**（asyncAfter 0.02）：布局同一事务里提交的动画会被吞
//      （withAnimation 的同款先例，CardAppear/BlockAppear/tabBump 都踩过）⭐⭐⭐
//
//  ⚠️ 只做 opacity / position / transform（图层变换，不重光栅）；禁 blur/drawingGroup。
//  ⚠️ 宿主找不到（SwiftUI 没给这一层 UIView）⇒ **必须回退 SwiftUI 旧路径**，
//    绝不许拿尺寸不匹配的层（页面根/窗口）乱动 ⇒ 整屏闪 ⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

enum MotionBackendCoreAnimation {
    /// 一次性提交：插值交 render server，主线程不再逐帧参与。
    static func commit(kind: MotionKind, animations: @escaping () -> Void) {
        // G6：未登记 kind 一律拒绝（调用方走 SwiftUI 后端）
        guard MotionPolicy.caRegisteredKinds.contains(kind) else { return }
        // I4①：隔一帧再提交（同一布局事务里提交会被吞）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            CATransaction.begin()
            animations()
            CATransaction.commit()
        }
    }

    /// ⭐⭐⭐ 从探针沿 superview 链找**尺寸匹配且真的有内容**的宿主层
    ///   ⇒ 匹配 = 这一块的宿主；找不到 / 只匹配到窗口 ⇒ nil ⇒ 调用方回退 SwiftUI ⭐⭐⭐
    /// ⚠️⚠️⚠️ 光尺寸匹配不够（build949 真机「切 tab 动画没了」根因）：
    ///   background 探针**自己的容器**也与内容同尺寸，但子树里只有透明探针
    ///   ⇒ 把动画挂上去 = 动空气，且「找到了层」⇒ SwiftUI 回退永不触发 ⭐⭐⭐
    ///   ⇒ 空过路容器（无绘制、单子视图、单子层）一律跳过，继续往上找。
    static func resolveHostLayer(from probe: UIView, maxLevels: Int = 8) -> CALayer? {
        let target = probe.bounds.size
        guard target.width > 1, target.height > 1 else { return nil }
        var cur = probe.superview
        var levels = 0
        while let v = cur, levels < maxLevels {
            if v is UIWindow { return nil }
            let s = v.bounds.size
            if abs(s.width - target.width) <= 2, abs(s.height - target.height) <= 2, hasContent(v) {
                return v.layer
            }
            cur = v.superview
            levels += 1
        }
        return nil
    }

    /// 候选宿主必须真的承载内容：有绘制 / 多子视图 / 多子层。
    /// 只包着探针链的空容器三条全不中 ⇒ 跳过（宁可 nil 回退，绝不动空气/乱动别人的层）
    private static func hasContent(_ v: UIView) -> Bool {
        v.layer.contents != nil || v.subviews.count > 1 || (v.layer.sublayers?.count ?? 0) > 1
    }

    /// SwiftUI 弹性曲线 → CASpringAnimation（mass=1；k=ω²；c=2ζω）
    private static func spring(_ keyPath: String, from: CGFloat, to: CGFloat,
                               response: Double, damping: Double) -> CASpringAnimation {
        let omega = 2 * Double.pi / response
        let a = CASpringAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.mass = 1
        a.stiffness = CGFloat(omega * omega)
        a.damping = CGFloat(2 * damping * omega)
        a.initialVelocity = 0
        a.duration = a.settlingDuration
        return a
    }

    /// 整块入场（blockEnter）：淡入 + 上浮 18pt，spring(0.5, 0.72) 同参。
    /// ⚠️ 调用方保证已隔一帧（I4①：CAHostProbe 的 asyncAfter 之后才进来）。
    /// transformOnly 档 ⇒ fade = false（只位移，少一层离屏合成）。
    static func blockEnter(_ layer: CALayer, rise: CGFloat, fade: Bool) {
        if fade {
            layer.add(spring("opacity", from: 0, to: 1, response: 0.5, damping: 0.72),
                      forKey: "motion.block.fade")
        }
        layer.add(spring("position.y", from: layer.position.y + rise, to: layer.position.y,
                         response: 0.5, damping: 0.72),
                  forKey: "motion.block.rise")
    }

    /// 切 tab 弹一下（tabBump）：1.03 → 1 放大回落 + 0.5 → 1 淡入，spring(0.55, 0.8) 同参。
    /// ⚠️ 只能**往上放大**（1.03 → 1），绝不往下缩（会露白边，2026-12-06 真机踩过）⭐⭐⭐
    static func tabBump(_ layer: CALayer, fade: Bool) {
        layer.add(spring("transform.scale", from: 1.03, to: 1, response: 0.55, damping: 0.8),
                  forKey: "motion.bump.scale")
        if fade {
            layer.add(spring("opacity", from: 0.5, to: 1, response: 0.55, damping: 0.8),
                      forKey: "motion.bump.fade")
        }
    }

    /// 骨架扫光：gradient layer 上横着扫过去，repeatForever（shimmer 用）
    static func shimmerSweep(_ gradient: CAGradientLayer, width: CGFloat) {
        let sweep = CAKeyframeAnimation(keyPath: "position.x")
        sweep.values = [-width * 0.5, width * 1.5]
        sweep.duration = 1.15
        sweep.repeatCount = .infinity
        sweep.isRemovedOnCompletion = false
        gradient.add(sweep, forKey: "motion.shimmer")
    }
}

/// ⭐⭐⭐ CA 宿主探针：挂在内容 .background 里（与内容同尺寸），隔一帧沿 superview 链
///   找尺寸匹配的宿主层 ⇒ 找到交 onHost（挂 CAAnimation）；找不到交 fallback（回退 SwiftUI）。
///   ⚠️ I4①：makeUIView 当帧 layer 还没进层级 ⇒ 必须 asyncAfter 0.02 再找再提交 ⭐⭐⭐
struct CAHostProbe: UIViewRepresentable {
    let kind: MotionKind
    let onHost: (CALayer) -> Void
    let fallback: () -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak v] in
            guard let v else { return }
            if let layer = MotionBackendCoreAnimation.resolveHostLayer(from: v) {
                onHost(layer)
            } else {
                fallback()
            }
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// ⭐⭐⭐ 骨架扫光的 CA 实现：整条高光就是一个 CAGradientLayer + CAKeyframeAnimation
///   ⇒ repeatForever 常驻动画完全交 render server，主线程零逐帧开销（设计稿 §4）。
///   SwiftUI 只负责底座圆角矩形和裁剪；这里不动任何 SwiftUI 状态。
struct CAShimmerView: UIViewRepresentable {
    func makeUIView(context: Context) -> CAShimmerUIView { CAShimmerUIView() }
    func updateUIView(_ uiView: CAShimmerUIView, context: Context) {}
}

final class CAShimmerUIView: UIView {
    private let gradient = CAGradientLayer()
    private var activeObserver: NSObjectProtocol?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.colors = [UIColor.clear.cgColor,
                           UIColor.white.withAlphaComponent(0.34).cgColor,
                           UIColor.clear.cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        layer.masksToBounds = true
        // 退后台系统会摘掉 CA 动画 ⇒ 回前台补一次（否则扫光回来就停了）
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.scheduleSweep()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let o = activeObserver { NotificationCenter.default.removeObserver(o) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = CGRect(x: 0, y: 0,
                                width: max(8, bounds.width * 0.55), height: bounds.height)
        scheduleSweep()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        scheduleSweep()
    }

    private func scheduleSweep() {
        guard window != nil, bounds.width > 0 else { return }
        guard gradient.animation(forKey: "motion.shimmer") == nil else { return }
        let w = bounds.width
        // commit 内部：登记守卫 + 隔一帧提交（I4①）
        MotionBackendCoreAnimation.commit(kind: .shimmer) { [gradient] in
            MotionBackendCoreAnimation.shimmerSweep(gradient, width: w)
        }
    }
}