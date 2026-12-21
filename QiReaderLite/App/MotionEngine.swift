import SwiftUI
import UIKit

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **MotionEngine · 唯一入口**（2026-12-20 动画引擎 1A）⭐⭐⭐⭐⭐
//
//  8 个动效单元（Motion.swift）每次播放都从这里拿决策：
//    play(kind, animation) → 组装输入（探针掉帧率 / ScrollGate / 热状态 / 无障碍）
//      → MotionPolicy.resolve（纯逻辑，可沙盒真跑）
//      → MotionTrace.record（定长计数）
//      → Decision(tier, backend, animation)
//
//  ⚠️ 默认输入 ⇒ full ⇒ 各单元曲线/时序与旧版一致；
//    instant 档（无障碍 / 极端掉帧+发热）直接就位 + 必打日志。
//  ⚠️ CA 后端 2A 启用三个登记 kind（blockEnter/tabBump/shimmer）；
//    宿主找不到 ⇒ modifier 自动回退 SwiftUI 旧路径（逐字还在）。
//  ⚠️ 每 kind 独立开关：任一 kind 实测有问题 ⇒ 单独摘出 enabledKinds ⇒ 回退旧路径。
//  ⚠️ UIKit/SwiftUI 只在这一层和后端层；策略/打点是纯 Foundation（G7）。
//  ⚠️ 只在主线程调（SwiftUI body / play 都在主线程）。
// ══════════════════════════════════════════════════════════════════

enum MotionEngine {
    struct Decision {
        let tier: MotionTier
        let backend: MotionBackend
        /// instant ⇒ nil（直接就位）；其余 ⇒ 调用点传来的那条曲线（逐字不变）
        let animation: Animation?
    }

    struct Flags {
        /// 参与引擎决策的 kind（摘掉某个 = 那个 kind 整体回退旧 SwiftUI 路径）
        var enabledKinds: Set<MotionKind> = Set(MotionKind.allCases)
        /// CA 后端启用的 kind（任一实测不达标 ⇒ 单独摘掉回退 SwiftUI）。
        /// ⚠️ build949 真机：tabBump 的 CA 宿主匹配到 background 自己的空容器
        ///   ⇒ 动画挂在空气上、SwiftUI 回退又不触发 ⇒ 切 tab 动画没了
        ///   ⇒ 摘掉 tabBump 回退被验证过的 SwiftUI 旧路径（CA 分支保留，修好可随时加回）
        var caEnabled: Set<MotionKind> = [.blockEnter, .shimmer]
        /// 2B：cardEnter 的 transformOnly 变体（掉帧时去 opacity 保位移/缩放）。
        /// 关掉 ⇒ 任何档位都走 full 旧路径（独立回退开关）
        var cardTransformOnly = true
    }

    static var flags = Flags()

    /// 每次播放实时判定（不是全局开关）。默认输入 ⇒ full。
    static func play(kind: MotionKind, animation: Animation?) -> Decision {
        // 单 kind 回退通道：不决策、不降档，曲线原样（仍打点，G5 全覆盖）
        guard flags.enabledKinds.contains(kind) else {
            MotionTrace.shared.record(kind: kind, tier: .full, backend: .swiftUI, cost: 0)
            return Decision(tier: .full, backend: .swiftUI, animation: animation)
        }
        let start = Date()
        let inputs = MotionInputs(
            droppedRatio: FrameMonitor.shared.droppedRatio,
            isScrolling: ScrollGate.shared.depth > 0,
            thermal: thermalLevel(),
            reduceMotion: UIAccessibility.isReduceMotionEnabled
        )
        let r = MotionPolicy.resolve(kind: kind, inputs: inputs, caEnabled: flags.caEnabled)
        var anim = animation
        if r.tier == .instant {
            // ⚠️ instant 必打日志：用户报「没动画」时一行见分晓（无障碍 or 实测掉帧兜底）
            NSLog("[MotionEngine] instant kind=%@ drop=%.2f thermal=%d reduceMotion=%d",
                  kind.name, inputs.droppedRatio, inputs.thermal, inputs.reduceMotion ? 1 : 0)
            anim = nil
        }
        let cost = Date().timeIntervalSince(start)
        MotionTrace.shared.record(kind: kind, tier: r.tier, backend: r.backend, cost: cost)
        // ⭐⭐⭐ **观测引擎**（2026-12-21 · ③）：动画决策也进跨域时间线 ⭐⭐⭐
        //   ⇒ 「掉帧那一刻，动画是不是降了档」一眼可见（原来只有 MotionTrace 自己知道）⭐⭐⭐
        ObsBus.shared.record(.motion, kind.name, value: cost,
                             tags: ["tier": String(describing: r.tier),
                                    "backend": String(describing: r.backend)])
        return Decision(tier: r.tier, backend: r.backend, animation: anim)
    }

    private static func thermalLevel() -> Int {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 1
        }
    }
}