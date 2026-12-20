import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **MotionEngine · 策略层（纯逻辑）**（2026-12-20 动画引擎 1A）⭐⭐⭐⭐⭐
//
//  ⚠️ 依赖纪律：只 import Foundation ⇒ 沙盒 swiftc 真编真跑（G7）
//    ⇒ 掉帧率 / 滚动 / 热状态 / 减弱动态效果 **全部输入注入**，这里不摸 UIKit。
//
//  ⚠️⚠️⚠️ 铁律 I1：**每一张卡都要有入场动画**（2026-12-15 用户：「别把我动画去了啊」）
//    ⇒ 降档（transformOnly / instant）只在探针**实测掉帧**时发生，
//      默认输入（掉帧 0 / 不热 / 无障碍关）⇒ **full**，曲线时序与旧版逐字一致 ⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

/// 引擎认识的全部动效种类（G5：每个 kind 都必须有 Trace 打点）
enum MotionKind: Int, CaseIterable {
    case cardEnter      // 列表卡片入场（CardAppear）
    case blockEnter     // 整块入场（BlockAppear）
    case tabBump        // 标签切换弹一下（TabBump）
    case press          // 按压回弹（Pressable）
    case symbolBounce   // 图标弹跳（iconBounce）
    case rollingNumber  // 数字滚动（RollingNumber）
    case shimmer        // 骨架扫光（ShimmerBlock）

    /// 日志用的名字（rawValue 是 Int ⇒ 计数定长数组零分配）
    var name: String {
        switch self {
        case .cardEnter: return "cardEnter"
        case .blockEnter: return "blockEnter"
        case .tabBump: return "tabBump"
        case .press: return "press"
        case .symbolBounce: return "symbolBounce"
        case .rollingNumber: return "rollingNumber"
        case .shimmer: return "shimmer"
        }
    }
}

/// 动效档位：full = 全套；transformOnly = 只保留位移/缩放（去 opacity 离屏合成）；
/// instant = 直接就位（无障碍 / 极端掉帧兜底，必打日志）
enum MotionTier {
    case full
    case transformOnly
    case instant
}

/// 渲染后端：SwiftUI（现状路径）/ CoreAnimation（一次性提交，插值交 render server）
enum MotionBackend {
    case swiftUI
    case coreAnimation
}

/// 策略输入（全部注入 ⇒ 探针可模拟任何场景）
struct MotionInputs {
    /// 最近 0.5s 的掉帧率（FrameMonitor 实测；0 = 满帧率）
    var droppedRatio: Double
    /// 有滚动容器正在滚（ScrollGate.shared.depth > 0）
    var isScrolling: Bool
    /// 热状态映射：0 nominal / 1 fair / 2 serious / 3 critical
    var thermal: Int
    /// 系统「减弱动态效果」（I5：开了 ⇒ 全关）
    var reduceMotion: Bool
}

enum MotionPolicy {
    /// 掉帧率达到这里 ⇒ 降 transformOnly（去 opacity，保位移/缩放）
    static let dropThreshold = 0.25
    /// 掉帧率达到这里**且**设备已经 serious+ 发热 ⇒ instant 兜底
    static let dropHighThreshold = 0.5

    /// ⭐⭐⭐ CA 后端**已登记**的 kind（G6 的单一真相）：
    ///   第一版只有整块入场 / 切 tab / 骨架扫光三个「低频大块」走 CA；
    ///   行级 cardEnter 不登记（CA 宿主每行一个 UIView ⇒ 成本比省的多）⭐⭐⭐
    static let caRegisteredKinds: Set<MotionKind> = [.blockEnter, .tabBump, .shimmer]

    /// 每次 play 实时判定（不是全局开关）。默认输入 ⇒ full。
    static func resolve(kind: MotionKind, inputs: MotionInputs,
                        caEnabled: Set<MotionKind>) -> (tier: MotionTier, backend: MotionBackend) {
        // I5：无障碍优先 ⇒ 全关（不是砍效果，是系统要求）
        if inputs.reduceMotion { return (.instant, .swiftUI) }
        let tier: MotionTier
        if inputs.droppedRatio >= dropHighThreshold && inputs.thermal >= 2 {
            tier = .instant
        } else if inputs.droppedRatio >= dropThreshold || inputs.thermal >= 2 {
            tier = .transformOnly
        } else {
            tier = .full
        }
        // G6：CA 只在「已登记 ∩ 已启用」的 kind 上生效；instant 不渲染动画 ⇒ 一律 SwiftUI
        let useCA = tier != .instant
            && Self.caRegisteredKinds.contains(kind)
            && caEnabled.contains(kind)
        return (tier, useCA ? .coreAnimation : .swiftUI)
    }
}