import Foundation

// ⭐⭐⭐⭐⭐ **稳定哈希**（2026-12-13 性能优化）
//
// ⚠️ 为什么不能用 `String.hashValue`：
//   Swift 的 Hasher **每个进程一个随机种子** ⇒ 同一个字符串在两次启动里 hashValue 不同
//   ⇒ 用它当缓存文件名 ⇒ **下次启动永远对不上** ⇒ 缓存等于没有 ⭐⭐⭐
//   （`CacheFiles.safeName` / `ContentCache.key` 原来都是 `abs(s.hashValue)`）
//
// ⭐ 这里用 FNV-1a 64（纯 Swift，纯 Foundation）：
//   · 跨进程、跨平台（iOS / Linux 沙盒）结果一致 ⇒ 门禁能真跑真值
//   · 定宽 16 位十六进制 ⇒ 缓存文件名等长、可读性尚可
enum StableHash {
    /// FNV-1a 64-bit（按 UTF-8 字节）
    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// 16 位十六进制（小写、左侧补零到定宽）
    static func fileToken(_ text: String) -> String {
        let hex = String(fnv1a64(text), radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}
