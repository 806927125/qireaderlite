import Foundation

// ⭐⭐⭐ 配置分享码（build 1046 · 2026-12-27「全做」清单 P4 第 2 项）⭐⭐⭐
//
// 一句话：把「换手机要重设一遍」的设置（字号 / 主题 / 字体 / 语音 / 限速 / 开关…）压成一条码
//   QY1:<8 位校验>:<base64url(JSON)>
//   · 白名单机制：**只打包/只接受白名单里的键**（AI Key、WebDAV 密码、视频登录 cookie 这类绝不带上）
//   · FNV-1a 32 位校验：抄错一位 ⇒ 校验不过 ⇒ 直接报假，不会把垃圾写进设置
//
// 纯 Foundation ⇒ 沙盒能真编真测

enum ShareCode {
    static let prefix = "QY1:"

    /// ⭐⭐ 白名单（分享码里能出现、能被写入的设置键）
    static let allowedKeys: [String] = [
        "reader.fontSize", "reader.spacing", "reader.font", "reader.lightTheme", "reader.darkTheme",
        "reader.keepScreenOn", "reader.tapNext", "reader.tapLeft", "reader.tapCenter", "reader.tapRight",
        "reader.headerLeft", "reader.headerRight", "reader.footerLeft", "reader.footerRight",
        "reader.volumeTurn", "reader.dualPage", "reader.preload", "reader.eyeCare", "reader.pinyin",
        "speech.rate", "speech.voice",
        "rateLimit.intervalMs", "rateLimit.cooldownEnabled", "rateLimit.cooldownSeconds",
        "rateLimit.imagePacing", "rateLimit.videoPacing",
        "shelf.autoDownload", "patrol.enabled", "patrol.intervalHours",
    ]

    static func fnv1a(_ data: Data) -> String {
        var h: UInt32 = 0x811C_9DC5
        for b in data { h = (h ^ UInt32(b)) &* 0x0100_0193 }
        return String(format: "%08x", h)
    }

    /// 只留白名单里的键（多余的丢掉）
    static func filter(_ settings: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in settings where allowedKeys.contains(k) { out[k] = v }
        return out
    }

    static func encode(_ settings: [String: String]) -> String? {
        let clean = filter(settings)
        guard !clean.isEmpty else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys]) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + fnv1a(data) + ":" + b64
    }

    static func decode(_ code: String) -> [String: String]? {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(prefix) else { return nil }
        let rest = String(t.dropFirst(prefix.count))
        let parts = rest.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let check = parts[0]
        var s = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let data = Data(base64Encoded: s), fnv1a(data) == check else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        let clean = filter(obj)
        return clean.isEmpty ? nil : clean
    }
}
