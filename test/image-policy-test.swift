import Foundation

/// **探针：图片引擎的纯逻辑**（2026-12-21 · ① 图片/纹理引擎）
///
/// ⚠️ ImagePolicy 只 import Foundation ⇒ 沙盒 swiftc 能真编真跑 ⭐⭐⭐
var __passes = 0
var __fails = 0

func check(_ cond: Bool, _ msg: String) {
    if cond {
        __passes += 1
        print("  ✅ " + msg)
    } else {
        __fails += 1
        print("  ❌ " + msg)
    }
}

print("── ① 解码像素预算（按屏宽推，不拍脑袋） ──")
let screenPx = 1179          // iPhone 15 Pro 屏宽 px
let budget = ImagePolicy.decodePixelBudget(screenWidthPx: screenPx)
check(budget == screenPx * screenPx * 3, "预算 = 屏宽² × 3")
check(budget > 1_000_000 && budget < 24_000_000, "预算不是固定 24M（那条是条漫掉帧真凶）")
check(ImagePolicy.decodePixelBudget(screenWidthPx: 0) > 0, "屏宽 0 也不塌成 0")

print("── ② 缓存键：URL + 目标像素 ──")
let k1 = ImagePolicy.cacheKey(url: "https://a/1.jpg", pixelWidth: 100)
let k2 = ImagePolicy.cacheKey(url: "https://a/1.jpg", pixelWidth: 200)
let k3 = ImagePolicy.cacheKey(url: "https://a/2.jpg", pixelWidth: 100)
check(k1 != k2, "同 URL 不同像素 ⇒ 键不同（不互相污染）")
check(k1 != k3, "不同 URL ⇒ 键不同")
check(k1.contains("100"), "键里带目标像素")

print("── ③ 磁盘文件名：跨进程稳定 ──")
let key = "https://a/1.jpg|100"
let n1 = ImagePolicy.diskName(for: key)
let n2 = ImagePolicy.diskName(for: key)
check(n1 == n2, "同一 key ⇒ 同一文件名（跨进程稳定 ⇒ 磁盘缓存不白存）")
check(n1.hasSuffix(".img"), "有 .img 后缀")
check(ImagePolicy.diskName(for: "https://b/2.jpg|200") != n1, "不同 key ⇒ 不同文件名")
check(!n1.contains("/") && !n1.contains(":"), "文件名不含非法字符")

print("── ④ 预取窗口 ──")
let win = ImagePolicy.prefetchWindow(visibleCount: 10, radius: 6)
check(win.count == 6, "窗口大小 = radius（不预取整本）")
check(win.lowerBound < 10 && win.upperBound > 10, "窗口跨过可见边界（前后都取一点）")
check(ImagePolicy.prefetchWindow(visibleCount: 10, radius: 0).isEmpty, "radius = 0 ⇒ 不预取")
check(ImagePolicy.prefetchWindow(visibleCount: 0, radius: 6).isEmpty, "可见区为空 ⇒ 不预取")

print("── ⑤ 缩样目标 ──")
check(ImagePolicy.decodePixel(forShortEdgePt: 76, scale: 3) == 228, "76pt @3x ⇒ 228px")
check(ImagePolicy.decodePixel(forShortEdgePt: 0, scale: 3) >= 3, "0 不返回 0")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
