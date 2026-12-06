import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **开屏时间线：原型的 CSS 关键帧 → 纯函数**（2026-12-06）⭐⭐⭐⭐⭐
//
//  原型：https://4mmm1akxu4j0h.doubao.link/app/app_17kefcrpubr
//
//  ⚠️⚠️⚠️ **为什么必须是「纯函数 + 一个时钟」，不能用 withAnimation** ⭐⭐⭐
//    SwiftUI 的动画是在**两个端点值之间插值修饰符**（opacity / scale / offset），
//    **不会**按帧拿一个插值后的 t 去重算 body。
//    ⇒ 写 .opacity(f(t)) + withAnimation 只会从 f(0) 线性/曲线插到 f(末值)，
//      **中间的关键帧全丢**（水波「先扬后抑」那种三段 opacity 直接没了）⭐⭐⭐
//    ⇒ 正解：TimelineView(.animation) 每帧给一个 t，元素状态全部由这里的纯函数算。
//      这也顺带让时间线**可被门禁逐条钉死**（纯函数 ⇒ 静态可查）。
//
//  ⚠️ CSS 的 animation-timing-function 是**逐关键帧段**生效的（不是整条），
//    所以 keyframes(_:_:_:) 里每一段都要各自过一次曲线。
// ══════════════════════════════════════════════════════════════════

enum SplashTimeline {

    // MARK: - 段落表（秒；照原型 CSS 的 animation-delay / duration）

    /// 水波三圈：0.10 / 0.45 / 0.80，各 2.6s
    static let rippleDelay: [Double] = [0.10, 0.45, 0.80]
    static let rippleDuration = 2.6

    /// 玻璃卡片上浮：0.42 起，1.05s
    static let cardDelay = 0.42
    static let cardDuration = 1.05

    /// 玻璃球：0.55 起，0.9s
    static let orbDelay = 0.55
    static let orbDuration = 0.9

    /// 书页四笔描线：0.78 / 0.92 / 1.02 / 1.10，各 1.0s（错开 60~120ms）
    static let bookDelay: [Double] = [0.78, 0.92, 1.02, 1.10]
    static let bookDuration = 1.0

    /// 标题两字：1.06 / 1.18，各 0.9s（错峰 120ms）
    static let titleDelay: [Double] = [1.06, 1.18]
    static let titleDuration = 0.9

    /// 玻璃扫光：1.35 起，1.6s
    static let sheenDelay = 1.35
    static let sheenDuration = 1.6

    /// 副标舒展：1.62 起，1.0s
    static let tagDelay = 1.62
    static let tagDuration = 1.0

    /// 分隔细线：1.80 起，0.9s
    static let ruleDelay = 1.80
    static let ruleDuration = 0.9

    /// 进度条底出现：1.95 起，0.4s
    static let barFadeDelay = 1.95
    static let barFadeDuration = 0.4

    /// 进度条填满：2.00 起，1.1s
    static let barFillDelay = 2.00
    static let barFillDuration = 1.1

    /// 纸白转场：3.30 起，0.55s
    static let veilDelay = 3.30
    static let veilDuration = 0.55

    /// 原型脚本里的 CYCLE
    static let total = 4.05

    // MARK: - 曲线（cubic-bezier 的四个控制值）

    static let curveRipple: (Double, Double, Double, Double) = (0.2, 0.6, 0.2, 1.0)
    /// cardIn / orbIn / charIn / ruleIn
    static let curveOut: (Double, Double, Double, Double) = (0.16, 1.0, 0.3, 1.0)
    /// draw（书页描线）
    static let curveDraw: (Double, Double, Double, Double) = (0.5, 0.0, 0.3, 1.0)
    /// fill（进度条）
    static let curveFill: (Double, Double, Double, Double) = (0.4, 0.0, 0.2, 1.0)
    /// CSS ease-in-out
    static let curveEaseInOut: (Double, Double, Double, Double) = (0.42, 0.0, 0.58, 1.0)
    /// CSS ease-out
    static let curveEaseOut: (Double, Double, Double, Double) = (0.0, 0.0, 0.58, 1.0)
    /// CSS ease
    static let curveEase: (Double, Double, Double, Double) = (0.25, 0.1, 0.25, 1.0)

    // MARK: - 基础

    /// 线性进度 0...1（clamp）
    static func linear(_ t: Double, delay: Double, duration: Double) -> Double {
        guard duration > 0 else { return t >= delay ? 1 : 0 }
        return min(max((t - delay) / duration, 0), 1)
    }

    /// cubic-bezier(x1,y1,x2,y2) 求值：给定 x 返回 y（二分求参数 t）
    /// ⚠️ 原型用的曲线 x1/x2 都在 [0,1] 且单调 ⇒ 二分一定收敛
    static func bezier(_ c: (Double, Double, Double, Double), _ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        let (x1, y1, x2, y2) = c
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<26 {
            t = (lo + hi) / 2
            let u = 1 - t
            let bx = 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t
            if bx < x { lo = t } else { hi = t }
        }
        let u = 1 - t
        return 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t
    }

    /// 关键帧插值：ks = [(位置 0...1, 值)]，**每一段各过一次曲线**（CSS 语义）
    static func keyframes(_ p: Double,
                          _ ks: [(Double, Double)],
                          _ c: (Double, Double, Double, Double)) -> Double {
        guard let first = ks.first else { return 0 }
        if p <= first.0 { return first.1 }
        for i in 1..<ks.count {
            let a = ks[i - 1], b = ks[i]
            if p <= b.0 {
                let span = b.0 - a.0
                guard span > 0 else { return b.1 }
                return a.1 + (b.1 - a.1) * bezier(c, (p - a.0) / span)
            }
        }
        return ks.last?.1 ?? first.1
    }

    // MARK: - 各元素状态

    struct RippleState { let opacity: Double; let scale: Double }

    /// 水波：opacity 0 → .85(18%) → .22(70%) → 0；scale .32 → 2.35
    static func ripple(_ t: Double, _ index: Int) -> RippleState {
        let i = min(max(index, 0), rippleDelay.count - 1)
        let p = linear(t, delay: rippleDelay[i], duration: rippleDuration)
        let opacity = keyframes(p, [(0, 0), (0.18, 0.85), (0.70, 0.22), (1, 0)], curveRipple)
        let scale = 0.32 + (2.35 - 0.32) * bezier(curveRipple, p)
        return RippleState(opacity: opacity, scale: scale)
    }

    struct CardState { let opacity: Double; let offsetFrac: Double; let scale: Double; let blur: Double }

    /// 玻璃卡片：opacity 0→1；translateY -46%→-50%（= 卡片高的 4%）；scale .93→1；blur 10→0
    static func card(_ t: Double) -> CardState {
        let e = bezier(curveOut, linear(t, delay: cardDelay, duration: cardDuration))
        return CardState(opacity: e, offsetFrac: 0.04 * (1 - e), scale: 0.93 + 0.07 * e, blur: 10 * (1 - e))
    }

    struct OrbState { let opacity: Double; let scale: Double }

    /// 玻璃球：opacity 0 → 1(60%) → 1；scale .6 → 1
    static func orb(_ t: Double) -> OrbState {
        let p = linear(t, delay: orbDelay, duration: orbDuration)
        let opacity = keyframes(p, [(0, 0), (0.60, 1), (1, 1)], curveOut)
        return OrbState(opacity: opacity, scale: 0.6 + 0.4 * bezier(curveOut, p))
    }

    /// 书页第 index 笔的描线进度 0...1（stroke-dashoffset 120 → 0）
    static func bookTrim(_ t: Double, _ index: Int) -> Double {
        let i = min(max(index, 0), bookDelay.count - 1)
        return bezier(curveDraw, linear(t, delay: bookDelay[i], duration: bookDuration))
    }

    struct CharState { let opacity: Double; let offsetFrac: Double; let scale: Double; let blur: Double }

    /// 标题第 index 字：opacity 0→1；上移 18%→0；scale .96→1；blur 6→0
    static func titleChar(_ t: Double, _ index: Int) -> CharState {
        let i = min(max(index, 0), titleDelay.count - 1)
        let e = bezier(curveOut, linear(t, delay: titleDelay[i], duration: titleDuration))
        return CharState(opacity: e, offsetFrac: 0.18 * (1 - e), scale: 0.96 + 0.04 * e, blur: 6 * (1 - e))
    }

    struct SheenState { let opacity: Double; let xFrac: Double }

    /// 玻璃扫光：opacity 0 → 1(30%) → 0；left -40% → 120%
    static func sheen(_ t: Double) -> SheenState {
        let p = linear(t, delay: sheenDelay, duration: sheenDuration)
        let opacity = keyframes(p, [(0, 0), (0.30, 1), (1, 0)], curveEaseInOut)
        let xFrac = keyframes(p, [(0, -0.40), (1, 1.20)], curveEaseInOut)
        return SheenState(opacity: opacity, xFrac: xFrac)
    }

    struct TagState { let opacity: Double; let trackingEm: Double; let blur: Double }

    /// 副标：opacity 0→1；字距 .62em → .42em；blur 4→0
    static func tag(_ t: Double) -> TagState {
        let e = bezier(curveEaseOut, linear(t, delay: tagDelay, duration: tagDuration))
        return TagState(opacity: e, trackingEm: 0.62 + (0.42 - 0.62) * e, blur: 4 * (1 - e))
    }

    struct RuleState { let opacity: Double; let widthFrac: Double }

    /// 分隔细线：width 0 → 56%；opacity 0 → 1
    static func rule(_ t: Double) -> RuleState {
        let e = bezier(curveOut, linear(t, delay: ruleDelay, duration: ruleDuration))
        return RuleState(opacity: e, widthFrac: 0.56 * e)
    }

    struct BarState { let opacity: Double; let fill: Double }

    /// 进度条：底 fadeIn 0→1；填充 0→100%
    static func bar(_ t: Double) -> BarState {
        let fade = bezier(curveEase, linear(t, delay: barFadeDelay, duration: barFadeDuration))
        let fill = bezier(curveFill, linear(t, delay: barFillDelay, duration: barFillDuration))
        return BarState(opacity: fade, fill: fill)
    }

    /// 纸白转场：opacity 0 → 1
    static func veil(_ t: Double) -> Double {
        bezier(curveEase, linear(t, delay: veilDelay, duration: veilDuration))
    }

    struct BreathState { let scale: Double; let opacity: Double }

    /// 背景那团呼吸光：6.5s 往复，scale 1→1.14，opacity .7→1
    static func breath(_ t: Double) -> BreathState {
        let phase = (t / 6.5).truncatingRemainder(dividingBy: 1)
        let up = phase < 0.5 ? phase * 2 : (1 - phase) * 2
        let e = bezier(curveEaseInOut, up)
        return BreathState(scale: 1 + 0.14 * e, opacity: 0.7 + 0.3 * e)
    }
}
