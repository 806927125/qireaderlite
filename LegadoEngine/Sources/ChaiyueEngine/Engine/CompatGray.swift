import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **兼容规则库的灰度分桶**（2026-12-25 用户：「热更新与规则的安全网 1-4」之 ① 灰度发布）
//
// ⚠️⚠️ **与上游的 diff**：本文件是**新增**的 ⇒ 同步柴阅上游时保留即可（不冲突）⭐⭐⭐
//
//   · 条目带 `percent`（0-100）⇒ 只有命中分桶的**书源**才生效
//   · 分桶 = FNV-1a(id + "|" + 书源地址) % 100 ⇒ **同一个源永远同一个桶**（可复现、可回退）
//   · ⚠️ 宿主侧（App/Core/SourceCompat.swift）也有一份同样的算法（用于 UI 显示「灰度未命中」）
//     ⇒ 两边必须一致 ⇒ **门禁钉住同一组常量**（test/source-toolbox.test.js）⭐⭐⭐
// =============================================================================
public enum ChaiyueCompatGray {
    /// FNV-1a 64bit 偏移 basis（与宿主侧一致）
    public static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    /// FNV-1a 64bit 质数（与宿主侧一致）
    public static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3

    /// FNV-1a 64bit（十六进制字符串）
    public static func fnv1aHex(_ s: String) -> String {
        var hash = fnvOffsetBasis
        for b in s.utf8 {
            hash ^= UInt64(b)
            hash = hash &* fnvPrime
        }
        return String(format: "%016llx", hash)
    }

    /// 某个条目在某个源上的桶（0-99）
    public static func bucket(id: String, url: String) -> Int {
        let h = fnv1aHex(id + "|" + url)
        let v = UInt64(h, radix: 16) ?? 0
        return Int(v % 100)
    }

    /// 灰度是否命中（percent=100 恒命中；0 恒不命中）
    public static func hit(id: String, url: String, percent: Int) -> Bool {
        let p = max(0, min(100, percent))
        if p >= 100 { return true }
        if p <= 0 { return false }
        return bucket(id: id, url: url) < p
    }
}
