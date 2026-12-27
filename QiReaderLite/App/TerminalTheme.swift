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
///
/// ⚠️⭐⭐⭐ **build 1052（2026-12-27 用户：「UI 滑动有时候会掉帧」+「不能缩减动画」+「动画质量要增加」）**：
///   · 旧版：`TimelineView(.animation)` **每帧**重算一棵 SwiftUI 树（3 个 RadialGradient +
///     drawingGroup + 2 个 Canvas + GeometryReader）⇒ 120Hz 下主线程每帧都有活；
///     滚动时还得**冻结背景**去换帧预算（本质上是把动画停了）⭐⭐⭐
///   · 现在：**全部交给 Core Animation**（见 `TerminalBackdropLayer.swift`）
///     – 渐变 / 星点各烤**一次**位图 ⇒ 之后只是图层合成
///     – 漂移 / 缩放 / 星屑闪烁 / 辉光呼吸 全是 `CABasicAnimation`
///       ⇒ 插值在 **render server** 跑（主线程零逐帧开销）
///     – **滚动时不再冻结**：背景照常漂移 ⇒ 动画一点没砍，反而滚动中也在动 ⭐⭐⭐
///     – 三颗光球各自周期+相位、星屑两层错相、辉光慢呼吸 ⇒ 层次感更足（质量增加）
///   · 幅度 / 周期 / 相位都在 `Core/BackdropMotion.swift`（单一真相，探针 + 门禁钉死）
struct TerminalBackdrop: View {
    /// 深色 / 浅色（决定用哪一套烘焙纹理；旧版在 SwiftUI 侧按它区分辉光浓度）
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            // ① 底：纵向渐变（深色 = 平涂深空；浅色 = 初版那套浅蓝白渐变）
            LinearGradient(colors: [Terminal.pageTop, Terminal.pageBottom],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            // ② 三团辉光 + 三颗漂移光球 + 两层星屑 —— 全在 CA 图层里（render server 直驱）
            //   ⚠️ 这里**没有** TimelineView / Canvas / GeometryReader ⇒ 没有逐帧重算 ⭐⭐⭐
            TerminalBackdropField(isDark: scheme == .dark)
                .ignoresSafeArea()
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
