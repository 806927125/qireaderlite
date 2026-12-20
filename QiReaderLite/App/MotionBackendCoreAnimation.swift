import SwiftUI
import UIKit
import QuartzCore

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐ **MotionEngine · CoreAnimation 后端**（2026-12-20 动画引擎 1A）⭐⭐⭐
//
//  ⚠️ 1A **不启用**（MotionEngine.flags.caEnabled = []）⇒ 全部动效仍走 SwiftUI 旧路径。
//    2A 才逐 kind 打开：blockEnter / tabBump / shimmer（低频大块，CA 一次提交最划算）。
//
//  ⚠️⚠️⚠️ 两条契约（G6 / I4①）：
//    ① 只服务 MotionPolicy.caRegisteredKinds 里**已登记**的 kind——未登记一律 SwiftUI ⭐⭐⭐
//    ② 必须**隔一帧提交**（asyncAfter 0.02）：布局同一事务里提交的动画会被吞
//      （withAnimation 的同款先例，CardAppear/BlockAppear/tabBump 都踩过）⭐⭐⭐
//
//  ⚠️ 只做 opacity / position / transform（图层变换，不重光栅）；禁 blur/drawingGroup。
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

    /// 整块入场：淡入 + 上浮（blockEnter 用；2A 接线）
    static func fadeInUp(_ layer: CALayer, rise: CGFloat, duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = duration
        let move = CABasicAnimation(keyPath: "position.y")
        move.fromValue = layer.position.y + rise
        move.toValue = layer.position.y
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "motion.fade")
        layer.add(move, forKey: "motion.rise")
    }

    /// 骨架扫光：gradient layer 上横着扫过去，repeatForever（shimmer 用；2A 接线）
    static func shimmerSweep(_ gradient: CAGradientLayer, width: CGFloat) {
        let sweep = CAKeyframeAnimation(keyPath: "position.x")
        sweep.values = [-width * 0.5, width * 1.5]
        sweep.duration = 1.15
        sweep.repeatCount = .infinity
        sweep.isRemovedOnCompletion = false
        gradient.add(sweep, forKey: "motion.shimmer")
    }
}

/// CA 宿主：透明 UIView，找到 layer 后隔一帧提交动画（2A 接线）。
/// ⚠️ 行级 kind（cardEnter）不用宿主——每行一个 UIView 的成本比省的多（不登记）。
struct CAHost: UIViewRepresentable {
    let kind: MotionKind
    /// 拿到宿主 view 后由调用方挂动画（内部走 MotionBackendCoreAnimation.commit）
    let attach: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        // I4①：隔一帧（makeUIView 当帧 layer 还没进层级，提交会被吞）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { attach(v) }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}