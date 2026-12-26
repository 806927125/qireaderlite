import SwiftUI
import UIKit

// ⭐⭐⭐⭐⭐ **封面取色主题 · 宿主侧**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 从封面图算一个主色（CoverToneMath 纯数学），规整成「能当按钮底 + 白字可读」的色调
//   · 结果写 UserDefaults（"cover.tone.<fnv(url)>"）⇒ 下次秒出、不重复下载/采样
//   · 取不到（没封面 / 下载失败 / 全黑全白）⇒ 返回 nil ⇒ 详情页退回 Theme.accent
//   ⚠️ 只 import SwiftUI/UIKit + 宿主自己的类型（AnalyzeUrl / CoverLoader / CoverToneMath）⇒ 无同名类型冲突 ⭐⭐⭐
@MainActor
final class CoverToneStore {
    static let shared = CoverToneStore()
    private var cache: [String: Color] = [:]

    /// 先看内存/磁盘有没有上次算好的（秒出）
    func cachedColor(for url: String) -> Color? {
        if let c = cache[url] { return c }
        guard !url.isEmpty,
              let hex = UserDefaults.standard.string(forKey: key(url)),
              let tone = CoverToneMath.parse(hex: hex) else { return nil }
        let c = Color(red: tone.r, green: tone.g, blue: tone.b)
        cache[url] = c
        return c
    }

    /// 没有缓存就下载小图（48px）+ 采样算主色
    func loadColor(for url: String) async -> Color? {
        if let c = cachedColor(for: url) { return c }
        guard !url.isEmpty, let req = AnalyzeUrl.request(url) else { return nil }
        let res = await CoverLoader.shared.load(url: url, request: req, pixel: 48)
        guard let img = res.image, let tone = Self.dominant(of: img) else { return nil }
        let fit = CoverToneMath.fitForButton(tone)
        UserDefaults.standard.set(fit.hex, forKey: key(url))
        let c = Color(red: fit.r, green: fit.g, blue: fit.b)
        cache[url] = c
        return c
    }

    /// 把封面画进 24x24 的 RGBA 缓冲 → 纯数学算主色（CoverToneMath）
    nonisolated static func dominant(of image: UIImage) -> CoverTone? {
        guard let cg = image.cgImage else { return nil }
        let w = 24, h = 24
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return CoverToneMath.dominant(rgba: buf, width: w, height: h)
    }

    private func key(_ url: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in url.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return "cover.tone." + String(h, radix: 16)
    }
}
