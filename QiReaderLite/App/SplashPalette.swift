import SwiftUI

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **开屏配色（三套）**（2026-12-06 · 照豆包那份原型逐字搬）⭐⭐⭐⭐⭐
//
//  原型：https://4mmm1akxu4j0h.doubao.link/app/app_17kefcrpubr
//  原型用 CSS 变量（body[data-theme=…]）切三套；这里把每套的变量值抄成 Swift 常量。
//
//  ⚠️ **数值一个字没改**（连 glassBg 的三段 alpha、shadow 的偏移/模糊都照抄），
//     改的时候对着原型核 —— 差 0.04 的 alpha 观感就变。
// ══════════════════════════════════════════════════════════════════

enum SplashPalette: String, CaseIterable, Identifiable {
    /// 青瓷 · 青绿米白（**默认**；用户 2026-12-06 点名要这个）
    case celadon
    /// 晨曦 · 纸感暖橙
    case paper
    /// 暮色 · 紫粉渐变
    case dusk

    var id: String { rawValue }

    /// 设置里显示的名字
    var title: String {
        switch self {
        case .celadon: return "青瓷 · 青绿米白"
        case .paper:   return "晨曦 · 纸感暖橙"
        case .dusk:    return "暮色 · 紫粉渐变"
        }
    }

    /// 设置里那个小圆点的渐变（照原型 .swatch[data-t=…] i 的 background）
    var swatchStops: [UInt32] {
        switch self {
        case .celadon: return [0xF5FAF0, 0x58A88C, 0x78ACCD]
        case .paper:   return [0xFFF3DC, 0xF6A96F, 0x79C0A8]
        case .dusk:    return [0x312A5C, 0xFF8FB1, 0x8FB4FF]
        }
    }

    // MARK: - 一套配色的全部变量

    var pageBg: UInt32 { colors.pageBg }
    var bg1: UInt32 { colors.bg1 }
    var bg2: UInt32 { colors.bg2 }
    var bg3: UInt32 { colors.bg3 }
    var glowA: UInt32 { colors.glowA }
    var glowB: UInt32 { colors.glowB }
    var text: UInt32 { colors.text }
    var subAlpha: Double { colors.subAlpha }
    var accent: UInt32 { colors.accent }
    var accent2: UInt32 { colors.accent2 }
    var accentRGB: UInt32 { colors.accentRGB }
    var glassAlphaTop: Double { colors.glassAlphaTop }
    var glassAlphaMid: Double { colors.glassAlphaMid }
    var glassAlphaBottom: Double { colors.glassAlphaBottom }
    var glassBorderAlpha: Double { colors.glassBorderAlpha }
    var shadowRGB: UInt32 { colors.shadowRGB }
    var shadowAlpha: Double { colors.shadowAlpha }
    var veil: UInt32 { colors.veil }
    var grain: Double { colors.grain }

    private struct Colors {
        let pageBg, bg1, bg2, bg3: UInt32
        let glowA, glowB: UInt32
        let text: UInt32
        let subAlpha: Double
        let accent, accent2, accentRGB: UInt32
        let glassAlphaTop, glassAlphaMid, glassAlphaBottom: Double
        let glassBorderAlpha: Double
        let shadowRGB: UInt32
        let shadowAlpha: Double
        let veil: UInt32
        let grain: Double
    }

    private var colors: Colors {
        switch self {
        case .celadon:
            return Colors(pageBg: 0xE2ECE4, bg1: 0xF5FAF0, bg2: 0xD6EADD, bg3: 0xC9DCE8,
                          glowA: 0x58A88C, glowB: 0x78ACCD,
                          text: 0x1E2B26, subAlpha: 0.58,
                          accent: 0x2B7C64, accent2: 0x5C9FBE, accentRGB: 0x2B7C64,
                          glassAlphaTop: 0.70, glassAlphaMid: 0.36, glassAlphaBottom: 0.54,
                          glassBorderAlpha: 0.82,
                          shadowRGB: 0x325C4E, shadowAlpha: 0.40,
                          veil: 0xF4FAF4, grain: 0.14)
        case .paper:
            return Colors(pageBg: 0xEDE4D4, bg1: 0xFFF9EE, bg2: 0xFBE2C7, bg3: 0xD9EADF,
                          glowA: 0xFF9E5E, glowB: 0x6EBAA2,
                          text: 0x2E241C, subAlpha: 0.60,
                          accent: 0xE0703F, accent2: 0x3E9078, accentRGB: 0xE0703F,
                          glassAlphaTop: 0.72, glassAlphaMid: 0.38, glassAlphaBottom: 0.56,
                          glassBorderAlpha: 0.85,
                          shadowRGB: 0x784E30, shadowAlpha: 0.45,
                          veil: 0xFDF6E7, grain: 0.16)
        case .dusk:
            return Colors(pageBg: 0x12132B, bg1: 0x312A5C, bg2: 0x5A3F72, bg3: 0x1D2B4A,
                          glowA: 0xFF8FB1, glowB: 0x8FB4FF,
                          text: 0xF6F1FF, subAlpha: 0.62,
                          accent: 0xFF8FB1, accent2: 0x8FB4FF, accentRGB: 0xFF8FB1,
                          glassAlphaTop: 0.16, glassAlphaMid: 0.04, glassAlphaBottom: 0.09,
                          glassBorderAlpha: 0.24,
                          shadowRGB: 0x000000, shadowAlpha: 0.75,
                          veil: 0x0D0E1F, grain: 0.20)
        }
    }
}

// MARK: - 存 / 取

enum SplashSettings {
    static let paletteKey = "splash.palette"

    /// 默认青瓷（用户 2026-12-06 点名要的那个）
    static var palette: SplashPalette {
        guard let raw = UserDefaults.standard.string(forKey: paletteKey),
              let p = SplashPalette(rawValue: raw) else { return .celadon }
        return p
    }
}

/// ⭐⭐⭐ **开屏的显示控制**（设置里「重播开屏」也走这里）⭐⭐⭐
///   ⇒ 每次冷启动都播（用户 2026-12-06 定的）
@MainActor
final class SplashPresenter: ObservableObject {
    static let shared = SplashPresenter()
    @Published var showing = true
    private init() {}
    /// 重播（设置页「重播开屏」）
    func play() { showing = true }
    func dismiss() { showing = false }
}

// MARK: - 小工具

extension Color {
    /// 0xRRGGBB
    static func splash(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(uiColor: UIColor(appHex: hex, alpha: CGFloat(alpha)))
    }
}
