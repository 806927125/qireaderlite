import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **图片引擎的纯逻辑**（ImagePolicy）⭐⭐⭐⭐⭐
//
//  ⚠️ **只 import Foundation** ⇒ 沙盒 swiftc 能真编真跑（门禁探针）⭐⭐⭐
//  ⚠️ 纪律：这里**不许**出现 UIKit / 网络 / 任何有副作用的东西 ⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

/// 图片引擎的纯逻辑（预算 / 键 / 磁盘名 / 预取窗口）
enum ImagePolicy {

    /// ⭐⭐⭐ **解码像素预算**（按屏宽推，**不拍脑袋**）⭐⭐⭐
    ///
    /// 固定 24M 的毛病：一张长条漫画按 24M 解码 ⇒ ≈ 96MB ⇒ 内存缓存只装得下 1~2 张
    /// ⇒ 滑过去就**重下载 + 重解码** ⇒ 滑动中疯狂掉帧 ⭐⭐⭐
    ///
    /// 现在按**屏宽**推：屏宽px² × 3 ⇒ 一屏左右的像素量 ⇒
    /// 内存里能同时装下好几张 ⇒ 滑回去不用重解码 ⭐⭐⭐
    static func decodePixelBudget(screenWidthPx: Int) -> Int {
        let w = max(1, screenWidthPx)
        return w * w * 3
    }

    /// **缓存键**：URL + **目标像素宽** ⇒ 不同尺寸不互相污染（同一张图要 76pt 与 200pt 两份）
    static func cacheKey(url: String, pixelWidth: Int) -> String {
        url + "|" + String(pixelWidth)
    }

    /// ⭐⭐⭐ **磁盘文件名**（稳定 hash）⭐⭐⭐
    ///
    /// ⚠️ **不能用 String.hashValue**：Swift 的字符串哈希**每次进程都换种子**
    ///   ⇒ 磁盘缓存每次启动全 miss ⇒ 缓存白存 ⭐⭐⭐
    /// ⇒ 自己算 FNV-1a 64（**跨进程稳定**）⭐⭐⭐
    static func diskName(for key: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in Array(key.utf8) {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex + ".img"
    }

    /// **预取窗口**：可见区外再取 N 张（左右各 N/2）⇒ 不预取整本
    static func prefetchWindow(visibleCount: Int, radius: Int) -> Range<Int> {
        guard visibleCount > 0, radius > 0 else { return 0..<0 }
        let lo = max(0, visibleCount - radius / 2)
        let hi = visibleCount + radius - radius / 2
        return lo..<max(lo + 1, hi)
    }

    /// **缩样目标**：短边像素（越大越清晰 ⇒ 越大越费内存）
    static func decodePixel(forShortEdgePt: Double, scale: Double) -> Int {
        Int((max(forShortEdgePt, 1) * max(scale, 1)).rounded(.up))
    }
}
