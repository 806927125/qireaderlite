import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **深空背景 · 运动学（纯数值，单一真相）**（build 1052 · 2026-12-27）⭐⭐⭐⭐⭐
//
//  用户：「UI 滑动有时候会掉帧」+「**不能缩减动画**」+「动画质量要增加」
//    ⇒ 这一版**没有砍任何动画**，反而加了层次；优化的路子是
//      「把每帧重算的 SwiftUI 驱动」换成「**Core Animation 在 render server 上直驱**」
//      （主线程零逐帧开销；滚动时背景照常漂移，不再冻结）
//
//  ⚠️ 为什么数值要单独抽到 Core/（纯 Foundation）：
//    · 幅度/周期/相位 是动画的「本体」—— 以后谁想砍动画（把 26 改小、周期改 0）
//      ⇒ test/backdrop-motion-test.swift（沙盒 swiftc 真编真跑）当场红 ⭐⭐⭐
//    · TerminalBackdropLayer.swift（UIKit）与探针**共用同一套函数** ⇒ 不会两边漂
//
//  ⚠️ 与旧 SwiftUI 版逐字一致的数值（不许改小）：
//    · 漂移幅度 X 26pt / Y 22pt（旧：offset(x: 26 * phase, y: 22 * phase)）
//    · 缩放 1 → 1.12（旧：scaleEffect(1 + 0.12 * phase)）
//    · 半程 16s（旧：phase = (1 - cos(t * .pi / 16)) / 2 ⇒ 一整来回 32s）
//    · 星屑闪烁明暗 0.18 ↔ 0.48（旧：opacity(0.18 + 0.30 * twinkle)）
//    · 静止星点层 0.5（旧：StarField().opacity(0.5)）
//
//  ⚠️ 2026-12-27 质量升级（都是「加」，不是「减」）：
//    ① 三颗光球**各自**一个周期 + 相位（旧版三颗同相位同步漂 ⇒ 像一块板一起晃）
//    ② 第二层闪烁星屑**错相**（两层星星不同步明暗 ⇒ 星空有呼吸层次）
//    ③ 三团辉光**慢呼吸** ±8%（26s 一次，只动 opacity ⇒ render server 上零成本）
// ══════════════════════════════════════════════════════════════════

enum BackdropMotion {
    // ── ① 光球漂移（余弦缓入缓出；幅度与旧版逐字一致）──
    /// 三颗光球各自的**整周期**（秒）—— 旧版三颗共用 32s 同相位；现在拆开 = 有层次
    static let orbCycles: [Double] = [32, 36, 40]
    /// 三颗的相位错开（占「半程」的比例 0…1）⇒ 有前有后，不再一起晃
    static let orbPhases: [Double] = [0.0, 0.34, 0.68]
    /// 位移幅度（pt）—— 旧版 26 / 22，**不许改小**
    static let driftX: Double = 26
    static let driftY: Double = 22
    /// 缩放增量 —— 旧版 1 → 1.12，**不许改小**
    static let scaleRise: Double = 0.12

    // ── ② 星屑闪烁（8s 一个明暗来回）──
    static let twinkleCycle: Double = 8
    static let twinkleLow: Double = 0.18
    static let twinkleHigh: Double = 0.48
    /// 静止星点层（第一层星图）常驻不透明度
    static let starStaticOpacity: Double = 0.5
    /// 闪烁星屑层的相位（半程比例）：两层错开半程 ⇒ 一明一暗交替呼吸
    static let starTwinklePhases: [Double] = [0.0, 0.5]

    // ── ③ 辉光慢呼吸（2026-12-27 新增：更细腻的极光感）──
    static let glowPulseCycle: Double = 26
    /// ±8% 的透明度起伏（均值仍是原来的基准不透明度 ⇒ 观感不变，只是「会呼吸」）
    static let glowPulseDepth: Double = 0.08
    static let glowPulsePhases: [Double] = [0.0, 0.37, 0.71]
    /// 三团辉光的基准不透明度（深色 / 浅色）—— 与旧 SwiftUI 版逐字一致
    static let glowOpacityDark: [Double] = [0.85, 0.85, 0.50]
    static let glowOpacityLight: [Double] = [0.70, 0.70, 0.55]
    /// 光球渐变的中心不透明度（旧版 c.opacity(0.42)）
    static let orbAlpha: Double = 0.42

    // MARK: - 取值（越界安全 —— CA 的循环里不会因为索引炸掉）

    private static func pick(_ list: [Double], _ index: Int) -> Double {
        guard !list.isEmpty else { return 0 }
        return list[min(max(index, 0), list.count - 1)]
    }

    static func orbCycle(_ index: Int) -> Double { pick(orbCycles, index) }
    static func orbPhase(_ index: Int) -> Double { pick(orbPhases, index) }
    static func twinklePhase(_ index: Int) -> Double { pick(starTwinklePhases, index) }
    static func glowPulsePhase(_ index: Int) -> Double { pick(glowPulsePhases, index) }

    static func glowBaseOpacity(_ index: Int, dark: Bool) -> Double {
        pick(dark ? glowOpacityDark : glowOpacityLight, index)
    }

    /// 半程时长（CA 动画单向时长；autoreverses 走完就是整周期）
    static func halfCycle(_ cycle: Double) -> Double { cycle / 2 }

    // MARK: - 曲线（CA 的 from/to 与探针共用同一套公式）

    /// 半程内的归一化进度 → 0…1 的余弦缓入缓出。
    /// ⚠️ 与旧版 `(1 - cos(t * .pi / 16)) / 2`**同一个公式**（progress = t / 16）⭐⭐⭐
    static func phase(progress: Double) -> Double {
        let u = min(max(progress, 0), 1)
        return (1 - cos(u * .pi)) / 2
    }

    /// 光球漂移位移（pt）：半程末到 (26, 22)，再自动折返
    static func drift(progress: Double) -> (x: Double, y: Double) {
        let p = phase(progress: progress)
        return (driftX * p, driftY * p)
    }

    /// 光球缩放：1 → 1 + 0.12
    static func scale(progress: Double) -> Double {
        1 + scaleRise * phase(progress: progress)
    }

    /// 闪烁星屑的不透明度：0.18（暗）→ 0.48（亮），再折返
    static func twinkleOpacity(progress: Double) -> Double {
        twinkleLow + (twinkleHigh - twinkleLow) * phase(progress: progress)
    }

    /// 辉光呼吸的不透明度：base × (1 ∓ depth)，均值仍是 base
    static func glowOpacity(base: Double, progress: Double) -> Double {
        let p = phase(progress: progress)
        return base * (1 - glowPulseDepth + 2 * glowPulseDepth * p)
    }
}
