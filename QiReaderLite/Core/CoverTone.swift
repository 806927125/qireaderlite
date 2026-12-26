import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **封面取色**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 宿主把封面缩成 24x24 的 RGBA 像素给这里算主色（纯数学 ⇒ 沙盒真编真跑）
//   · 跳过透明 / 太黑 / 太白的像素（黑边白底不算「封面色」），按饱和度加权
//   · fitForButton：把主色规整成「能当按钮底 + 白字读得清」的颜色（饱和度 ≥0.35、亮度 ≤0.5）
// =============================================================================

struct CoverTone: Equatable {
    var r: Double
    var g: Double
    var b: Double

    /// "#rrggbb"
    var hex: String {
        String(format: "#%02x%02x%02x", clamp255(r), clamp255(g), clamp255(b))
    }

    /// 相对亮度（0...1）
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// 拿它当底时该配浅色字还是深色字
    var prefersLightText: Bool { luminance < 0.55 }

    private func clamp255(_ v: Double) -> Int { max(0, min(255, Int((v * 255).rounded()))) }
}

enum CoverToneMath {
    /// 从 RGBA 像素（每像素 4 字节）算主色；没有可用像素 ⇒ nil
    static func dominant(rgba: [UInt8], width: Int, height: Int, alphaThreshold: Int = 128) -> CoverTone? {
        let count = min(width * height, rgba.count / 4)
        guard count > 0 else { return nil }
        var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0
        for i in 0..<count {
            let o = i * 4
            let a = Int(rgba[o + 3])
            if a < alphaThreshold { continue }
            let r = Double(rgba[o]) / 255.0
            let g = Double(rgba[o + 1]) / 255.0
            let b = Double(rgba[o + 2]) / 255.0
            // ⚠️ 不能用亮度筛「太暗」：纯蓝亮度才 0.07 ⇒ 会被当成黑丢掉（封面蓝是常见主色）⭐⭐⭐
            //   ⇒ 用通道极值：最亮通道 <0.12 = 黑边；最暗通道 >0.92 = 白底
            let mx = max(r, g, b), mn = min(r, g, b)
            if mx < 0.12 || mn > 0.92 { continue }
            let sat = mx <= 0 ? 0 : (mx - mn) / mx
            let w = 0.2 + sat
            sr += r * w
            sg += g * w
            sb += b * w
            sw += w
        }
        guard sw > 0 else { return nil }
        return CoverTone(r: sr / sw, g: sg / sw, b: sb / sw)
    }

    /// 规整成能当按钮底的颜色：饱和度提到 ≥0.35、亮度夹到 ≤0.5、太黑稍微提亮
    static func fitForButton(_ t: CoverTone) -> CoverTone {
        let r = clamp01(t.r), g = clamp01(t.g), b = clamp01(t.b)
        let mx = max(r, g, b), mn = min(r, g, b)
        let v = mx
        let s = mx <= 0 ? 0 : (mx - mn) / mx
        var h = 0.0
        if mx - mn > 1e-9 {
            if mx == r { h = ((g - b) / (mx - mn)).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / (mx - mn) + 2 }
            else { h = (r - g) / (mx - mn) + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        let ns = max(0.35, min(1.0, s))
        let nv = max(0.35, min(0.80, v))   // 太黑提一点、太亮压一点
        // HSB → RGB
        let i = Int(h * 6)
        let f = h * 6 - Double(i)
        let p = nv * (1 - ns)
        let q = nv * (1 - f * ns)
        let tt = nv * (1 - (1 - f) * ns)
        var out: CoverTone
        switch i % 6 {
        case 0: out = CoverTone(r: nv, g: tt, b: p)
        case 1: out = CoverTone(r: q, g: nv, b: p)
        case 2: out = CoverTone(r: p, g: nv, b: tt)
        case 3: out = CoverTone(r: p, g: q, b: nv)
        case 4: out = CoverTone(r: tt, g: p, b: nv)
        default: out = CoverTone(r: nv, g: p, b: q)
        }
        // 亮度超过 0.5 ⇒ 整体压暗（白字才读得清）
        let lum = out.luminance
        if lum > 0.5 {
            let k = 0.5 / lum
            out = CoverTone(r: out.r * k, g: out.g * k, b: out.b * k)
        }
        return out
    }

    /// "#rrggbb" → CoverTone（解析失败 ⇒ nil）
    static func parse(hex: String) -> CoverTone? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = Int(s, radix: 16) else { return nil }
        return CoverTone(r: Double((n >> 16) & 0xff) / 255.0,
                         g: Double((n >> 8) & 0xff) / 255.0,
                         b: Double(n & 0xff) / 255.0)
    }

    private static func clamp01(_ v: Double) -> Double { max(0, min(1, v)) }
}
