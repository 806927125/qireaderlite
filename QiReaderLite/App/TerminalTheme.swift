import SwiftUI
import UIKit

// =============================================================================
// ⭐⭐⭐⭐⭐ **「星澜终端」视觉层**（2026-11-24，按用户给的 HTML 原型做的换肤）⭐⭐⭐⭐⭐
//
// ⚠️ 原型：`阅读App全息终端.html`（深空底 + 玻璃拟态 + 青紫渐变 + 衬线标题）⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **三条硬纪律**（都是本仓库用真机换来的教训，不是审美偏好）⭐⭐⭐⭐⭐
//   ① ⭐⭐⭐ **光斑一律用「径向渐变」，不许用 `.blur()`** ⭐⭐⭐
//      （2026-10-24 真机崩溃日志实证：6 个全屏高斯模糊 + 玻璃采样 ⇒ `scene-update watchdog`
//        ⇒ **App 死机**；而且设备 Thermal serious ⇒ ⇒ 径向渐变零模糊成本、视觉几乎一样）⭐⭐⭐
//   ② ⭐⭐⭐ **玻璃一律委托给 `LiquidGlass`**（系统 `.glassEffect` / 手搓四层）
//      ⇒ **别自己叠半透明白** ⇒ 叠出来是"乳白板子"，不是玻璃（这坑踩过）⭐⭐⭐
//   ③ ⭐⭐⭐ **改配色只改 `Theme` / `Terminal` 的常量** ⇒ 全 App 一次换肤
//      ⇒ 不要去每个页面里手改颜色（会漂）⭐⭐⭐
// =============================================================================

/// ⭐⭐⭐⭐⭐ **动态色**：同一个常量在深色 / 浅色下各取一套 ⭐⭐⭐⭐⭐
///   ⇒ 页面里照旧只写 `Terminal.ink` ⇒ **加日间模式 / 换肤都只改这一处**，不会漂 ⭐⭐⭐
///   ⚠️ 用 `UIColor { traits in }`（不是 `@Environment`）⇒ 静态常量也能跟着外观走 ⭐⭐⭐
private func dyn(_ darkHex: UInt32, _ lightHex: UInt32,
                 darkAlpha: Double = 1, lightAlpha: Double = 1) -> Color {
    Color(uiColor: UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let hex = isDark ? darkHex : lightHex
        let alpha = isDark ? darkAlpha : lightAlpha
        return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                       green: CGFloat((hex >> 8) & 0xFF) / 255,
                       blue: CGFloat(hex & 0xFF) / 255,
                       alpha: CGFloat(alpha))
    })
}

/// 终端配色（深色 = 原型 CSS 变量逐字搬过来；浅色 = 同一套品牌色的日间版）
enum Terminal {
    /// 底色（平涂用）：深空 #070912 / 浅色 #F2F6FB
    static let bg = dyn(0x070912, 0xF2F6FB)
    /// ⭐⭐⭐ **页面底的纵向渐变**（2026-12-05 用户：「换成初版的青蓝底不错」）⭐⭐⭐
    ///   ⇒ 初版（`cbaf295` 栖阅那套）的浅蓝白渐变：顶 #DAE5F6 → 底 #F2F6FB
    ///   ⇒ 深色档两色相同 = 原来的平涂深空 ⭐⭐⭐
    static let pageTop = dyn(0x070912, 0xDAE5F6)
    static let pageBottom = dyn(0x070912, 0xF2F6FB)
    /// 主文字：#eef2ff / #1A1F36
    static let ink = dyn(0xEEF2FF, 0x1A1F36)
    /// 次级文字：rgba(238,242,255,.55) / rgba(26,31,54,.58)
    static let dim = dyn(0xEEF2FF, 0x1A1F36, darkAlpha: 0.55, lightAlpha: 0.58)
    /// 青：#7dd3fc / #0EA5E9（浅底上要更深才看得见）
    static let cyan = dyn(0x7DD3FC, 0x0EA5E9)
    /// 紫：#c084fc / #8B5CF6
    static let violet = dyn(0xC084FC, 0x8B5CF6)
    /// 粉：#f0abfc / #D946EF
    static let pink = dyn(0xF0ABFC, 0xD946EF)
    /// 玻璃底 rgba(255,255,255,.06) / rgba(255,255,255,.62)
    static let glass = dyn(0xFFFFFF, 0xFFFFFF, darkAlpha: 0.06, lightAlpha: 0.62)
    /// 玻璃底（第二层）rgba(255,255,255,.11) / rgba(255,255,255,.80)
    static let glass2 = dyn(0xFFFFFF, 0xFFFFFF, darkAlpha: 0.11, lightAlpha: 0.80)
    /// 描边 rgba(255,255,255,.14) / rgba(26,31,54,.10)
    static let edge = dyn(0xFFFFFF, 0x1A1F36, darkAlpha: 0.14, lightAlpha: 0.10)
    /// 大卡片玻璃里透出的环境色（深色底上很薄；浅色底上要更实，否则玻璃等于没有）
    static let cardTint = dyn(0xFFFFFF, 0xFFFFFF, darkAlpha: 0.08, lightAlpha: 0.55)
    static let cardTint2 = dyn(0x070912, 0xFFFFFF, darkAlpha: 0.04, lightAlpha: 0.30)
    static let cardTintStrong = dyn(0xFFFFFF, 0xFFFFFF, darkAlpha: 0.12, lightAlpha: 0.70)
    static let cardTintStrong2 = dyn(0x070912, 0xFFFFFF, darkAlpha: 0.06, lightAlpha: 0.42)
    /// 圆角 24px（原型 --r）
    static let radius: CGFloat = 24

    /// ⭐⭐⭐ 青→紫渐变（原型的主渐变，用在「继续阅读」按钮/进度环/进度条）⭐⭐⭐
    static let gradient = LinearGradient(
        colors: [cyan, violet],
        startPoint: .leading, endPoint: .trailing
    )
    /// 纵向渐变（用于竖向元素）
    static let gradientV = LinearGradient(
        colors: [cyan, violet],
        startPoint: .top, endPoint: .bottom
    )

    /// ⭐⭐⭐ **进度轨道的底色**（未填充那段）⭐⭐⭐
    static let track = dyn(0xFFFFFF, 0x1A1F36, darkAlpha: 0.10, lightAlpha: 0.10)
    /// ⭐⭐⭐ **书脊竖线**（最近阅读卡片左边那道）⭐⭐⭐
    static let spine = dyn(0xFFFFFF, 0x1A1F36, darkAlpha: 0.25, lightAlpha: 0.22)
    /// ⭐⭐⭐ **Toast 的底色**（两套都是深色浮层：浅色底上它更跳得出来）⭐⭐⭐
    static let toastBg = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black.withAlphaComponent(0.78)
            : UIColor(red: 0.10, green: 0.12, blue: 0.21, alpha: 0.92)
    }

    // ⭐⭐⭐ **标签配色**（胶囊标签）⇒ 也收进主题层 ⇒ 换肤只改这一处 ⭐⭐⭐
    static let tagPink = dyn(0xF06BB8, 0xDB2777)

    /// ⭐⭐⭐ **书源彩色头像的调色板**（按书源名稳定散列）⇒ 收进主题层 ⭐⭐⭐
    static let sourcePalette: [Color] = [
        dyn(0x7DD3FC, 0x0EA5E9),   // 青
        dyn(0xC084FC, 0x8B5CF6),   // 紫
        dyn(0xF0ABFC, 0xD946EF),   // 粉
        dyn(0x5AE0B4, 0x10B981),   // 薄荷
        dyn(0xA5C7FC, 0x3B82F6),   // 天蓝
        dyn(0x8CA5FC, 0x6366F1),   // 靛
    ]

    // ── 背景的三团辉光 + 三个光球（深空版是暗色，日间版是淡彩）──
    //   ⚠️ 浅色版不能太淡：玻璃是**采样背后的内容**做折射和高光的，
    //      底下越接近纯色就越像一块灰白板（build388 用户反馈「浅色不凸显液态玻璃」）⭐⭐⭐
    static let glow1 = dyn(0x1C2442, 0xC9DAFF)
    static let glow2 = dyn(0x291740, 0xDDCBFF)
    static let glow3 = dyn(0x38142E, 0xFFD0E8)
    static let orb1 = dyn(0x3B5CDB, 0x6FA2FF)
    static let orb2 = dyn(0x7D3BED, 0xB085FF)
    static let orb3 = dyn(0xDB2678, 0xFF8FC4)
}

// =============================================================================
// 深空背景：渐变 + 星点 + 三个漂移光球
// =============================================================================

/// ⭐⭐⭐ **深空背景**（原型的 `.stars` + `.orb`）⭐⭐⭐
struct TerminalBackdrop: View {
    /// 浅色底上辉光/光球要淡得多，否则整屏被染成一片粉蓝
    @Environment(\.colorScheme) private var scheme
    /// ⭐⭐⭐ 滚动暂停的「补时」：暂停那一刻记下时间，恢复时把暂停时长补进偏移
    ///   ⇒ 余弦相位连续 ⇒ 松手后光球从冻结的位置**无缝续播**，不会跳一下 ⭐⭐⭐
    @State private var pausedAt: Date? = nil
    @State private var driftOffset: TimeInterval = 0

    var body: some View {
        ZStack {
            // ① 底：纵向渐变（深色 = 平涂深空；浅色 = 初版那套浅蓝白渐变）
            //   + 两团大范围辉光（径向渐变，**不 blur**）⭐⭐⭐
            LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    glow(w * 0.15, -h * 0.10, max(w, h) * 1.05,
                         Terminal.glow1, opacity: scheme == .dark ? 0.85 : 0.70)
                    glow(w * 1.05, h * 0.25, max(w, h) * 0.95,
                         Terminal.glow2, opacity: scheme == .dark ? 0.85 : 0.70)
                    glow(w * 0.62, h * 0.45, max(w, h) * 0.62,
                         Terminal.glow3, opacity: scheme == .dark ? 0.5 : 0.55)
                }
            }
            .ignoresSafeArea()

            // ② 三个漂移光球 + 一层闪烁星屑（原型 .o1/.o2/.o3 + .stars）⭐⭐⭐
            // ⭐⭐⭐⭐⭐ **满帧率 + 滚动闸门**（2026-12-16 用户：「动画性能和动画效果给我全部拉满」）⭐⭐⭐⭐⭐
            //   · 空闲时：minimumInterval: nil ⇒ 跟满屏幕刷新率（ProMotion 120fps，
            //     配合 Info.plist 的 CADisableMinimumFrameDurationOnPhone）⇒ 漂移丝滑到顶 ⭐⭐⭐
            //   · 滚动时：ScrollGate 冻结本 TimelineView ⇒ 背景静止 ⇒ 压在上面的每张玻璃卡片
            //     不再逐帧重采样背景 ⇒ 帧预算全留给滚动和卡片入场（16s 慢漂移停 1s 肉眼无感）⭐⭐⭐
            //   · 松手后：driftOffset 补掉暂停时长 ⇒ 相位连续、无缝续播（不跳变）⭐⭐⭐
            //   ⇒ 曲线仍是余弦（两端缓入缓出）≈ 最初的 easeInOut + autoreverses，幅度不变 ⭐⭐⭐
            let scrolling = ScrollGate.shared.depth > 0
            TimelineView(.animation(minimumInterval: nil, paused: Motion.reduceMotion || scrolling)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate - driftOffset
                let phase = (1 - cos(t * .pi / 16)) / 2
                // 星屑闪烁：8s 一个明暗来回（只动 opacity ⇒ 图层变换，Canvas 不重画）⭐⭐⭐
                let twinkle = (1 + sin(t * .pi / 4)) / 2
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    ZStack {
                        orb(w * 0.16, h * 0.08, min(w, h) * 0.62,
                            Terminal.orb1, phase: phase)
                        orb(w * 0.84, h * 0.72, min(w, h) * 0.56,
                            Terminal.orb2, phase: phase)
                        orb(w * 0.72, h * 0.45, min(w, h) * 0.42,
                            Terminal.orb3, phase: phase)
                        // 第二层星屑（另一套种子）⇑ 明暗呼吸 ⇒ 星空是「活」的 ⭐⭐⭐
                        StarField(seedValue: 0x85EBCA6B24C27929)
                            .opacity(0.18 + 0.30 * twinkle)
                    }
                }
            }
            .ignoresSafeArea()
            // ⭐⭐⭐ 暂停/恢复的补时（相位连续的关键）：
            //   开始滚 ⇒ 记下时刻；停滚 ⇒ 把这段时长累进 driftOffset ⇒ cos 的 t 不动 ⭐⭐⭐
            .onChange(of: scrolling) { _, now in
                if now {
                    pausedAt = .now
                } else if let p = pausedAt {
                    driftOffset += Date.now.timeIntervalSince(p)
                    pausedAt = nil
                }
            }

            // ③ 星点（原型 `.stars`）—— 用 Canvas 画，**不生成几百个 View** ⭐⭐⭐
            StarField()
                .opacity(0.5)
                .ignoresSafeArea()
        }
        .allowsHitTesting(false)
    }

    /// ⭐⭐⭐ **大范围辉光**（径向渐变，零模糊成本）⭐⭐⭐
    private func glow(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                      _ c: Color, opacity: Double = 0.85) -> some View {
        RadialGradient(colors: [c.opacity(opacity), c.opacity(0)],
                       center: .center, startRadius: 0, endRadius: size / 2)
            .frame(width: size, height: size)
            .position(x: x, y: y)
    }

    /// ⭐⭐⭐ **漂移光球**（径向渐变 + 缓慢位移）⭐⭐⭐
    private func orb(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                     _ c: Color, phase: Double) -> some View {
        RadialGradient(colors: [c.opacity(0.42), c.opacity(0)],
                       center: .center, startRadius: 0, endRadius: size / 2)
            .frame(width: size, height: size)
            // ⭐⭐⭐ **光栅化一次**（2026-12-06 用户：「有时候滑动会卡顿」· 动画照旧，不砍）⭐⭐⭐
            //   原来这里没有它 ⇒ `.scaleEffect(1 → 1.12)` 16 秒来回，**每一帧**都要把一张
            //   大面积径向渐变按新缩放**重新光栅化一遍**；而这层背景压在**所有页面**的
            //   系统玻璃卡片底下（玻璃要采样背景）⇒ 每帧整屏重光栅 + 玻璃重新采样 ⇒ 滚动掉帧 ⭐⭐⭐
            //   ⇒ 加上 drawingGroup：渐变只画一次进离屏层，之后的漂移/缩放只是**图层变换**
            //   ⇒ 动画**一模一样**，但每帧不再重画 ⭐⭐⭐
            .drawingGroup()
            .position(x: x, y: y)
            // ⭐ phase 现在是 0…1 连续值（TimelineView 余弦驱动）⇒ 按线性插值取位移/缩放
            //   （幅度与原来完全一致：26/22pt、1→1.12；全程 CGFloat ⇒ 不踩隐式转换坑）⭐⭐⭐
            .offset(x: CGFloat(26 * phase), y: CGFloat(22 * phase))
            .scaleEffect(1 + 0.12 * CGFloat(phase))
    }
}

/// ⭐⭐⭐ **星点层**（Canvas 一次画完 ⇒ 几十个 View 变成一次绘制）⭐⭐⭐
struct StarField: View {
    /// 浅色底上白点看不见 ⇒ 换成淡蓝紫的「星屑」
    @Environment(\.colorScheme) private var scheme
    /// ⭐ 种子可换 ⇒ 同一片天空可以叠两套不同的星点（闪烁层用另一套种子）⭐⭐⭐
    var seedValue: UInt64 = 0x9E3779B97F4A7C15

    var body: some View {
        Canvas { ctx, size in
            // 固定种子 ⇒ 每次布局星点位置一样（不会每次滚动都换位置）⭐⭐⭐
            var seed: UInt64 = seedValue
            func rnd() -> Double {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return Double(seed % 10000) / 10000.0
            }
            let cols = 12, rows = 26
            for r in 0..<rows {
                for c in 0..<cols {
                    // ⚠️⚠️ **Swift 不做 CGFloat ↔ Double 的隐式转换** ⭐⭐⭐
                    //   ⇒ 这里必须**全程用 CGFloat** ⇒ 否则 Xcode 编译报
                    //   「binary operator '*' cannot be applied to 'CGFloat' and 'Double'」⭐⭐⭐
                    let x = size.width * (CGFloat(c) + CGFloat(rnd() * 0.9)) / CGFloat(cols)
                    let y = size.height * (CGFloat(r) + CGFloat(rnd() * 0.9)) / CGFloat(rows)
                    let r0 = CGFloat(0.6 + rnd() * 0.9)
                    let dot: Color = scheme == .dark
                        ? .white.opacity(0.35 + rnd() * 0.45)
                        : Color(red: 0.42, green: 0.50, blue: 0.86).opacity(0.10 + rnd() * 0.16)
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r0, height: r0)),
                             with: .color(dot))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// =============================================================================
// 品牌标题（原型的 `.topbar .brand`）
// =============================================================================

/// ⭐⭐⭐ **终端风格的品牌标题**（小字英文 + 衬线大字）⭐⭐⭐
struct TerminalTitle: View {
    /// 英文小标（原型：READING TERMINAL / CHANNELS / PROFILE）
    let kicker: String
    /// 中文主标（原型：星澜终端 / 书源频道 / 数据中心）
    let title: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker)
                    .font(.system(size: 11, weight: .medium))
                    .tracking(3)
                    .foregroundStyle(Terminal.dim)
                Text(title)
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
    }
}

// =============================================================================
// 进度环（原型 `.cabin .ring`）
// =============================================================================

/// ⭐⭐⭐ **进度环**（原型：圆环 + 渐变弧 + 中间封面）⭐⭐⭐
struct ProgressRing: View {
    /// 0…1
    let progress: Double
    var size: CGFloat = 128
    var lineWidth: CGFloat = 6
    /// 中间内容（封面）
    var center: AnyView

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.10), lineWidth: lineWidth)
            Circle()
                // ⚠️ `trim(from:to:)` 收 **CGFloat** ⇒ `progress` 是 Double ⇒ 必须显式转 ⭐⭐⭐
                .trim(from: 0, to: CGFloat(max(0.001, min(1, progress))))
                .stroke(Terminal.gradientV,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center
        }
        .frame(width: size, height: size)
    }
}

// =============================================================================
// 玻璃卡片（终端风）
// =============================================================================

extension View {
    /// ⭐⭐⭐ **终端风玻璃卡片**（委托给 `LiquidGlass`，不自叠半透明白）⭐⭐⭐
    func terminalCard(cornerRadius: CGFloat = Terminal.radius,
                      strong: Bool = false) -> some View {
        glassCard(cornerRadius: cornerRadius, strong: strong)
    }

    /// ⭐⭐⭐ **终端风的渐变按钮底**（原型 `.cgo`）⭐⭐⭐
    func terminalGradientButton() -> some View {
        background(Terminal.gradient, in: Capsule(style: .continuous))
    }
}
