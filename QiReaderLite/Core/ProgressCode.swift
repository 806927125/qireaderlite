import Foundation

// ⭐⭐⭐ 阅读进度码 + 二维码传进度（build 1046 · 2026-12-27「全做」清单 P4 第 3 项）⭐⭐⭐
//
// 一句话：把「读到哪本书 / 第几章 / 章名 / 读到多少」编成一条短码（也能生二维码）
//   另一台手机扫一下 / 粘一下 ⇒ 书架上找到这本书就把进度改到这里
//   格式与配置分享码同一套：QYP1:<8 位校验>:<base64url(JSON)>
//
// 纯 Foundation ⇒ 沙盒能真编真测

struct ReadingProgressPayload: Hashable {
    let bookName: String
    let author: String
    let origin: String
    let chapterIndex: Int
    let chapterTitle: String
    let ratio: Double
}

enum ProgressCode {
    static let prefix = "QYP1:"

    static func fnv1a(_ data: Data) -> String {
        var h: UInt32 = 0x811C_9DC5
        for b in data { h = (h ^ UInt32(b)) &* 0x0100_0193 }
        return String(format: "%08x", h)
    }

    static func encode(_ p: ReadingProgressPayload) -> String? {
        let obj: [String: Any] = [
            "n": p.bookName, "a": p.author, "o": p.origin,
            "i": p.chapterIndex, "t": p.chapterTitle,
            "r": (p.ratio * 1000).rounded() / 1000,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + fnv1a(data) + ":" + b64
    }

    static func decode(_ code: String) -> ReadingProgressPayload? {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix(prefix) else { return nil }
        let rest = String(t.dropFirst(prefix.count))
        let parts = rest.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let check = parts[0]
        var s = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let data = Data(base64Encoded: s), fnv1a(data) == check else { return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let name = (obj["n"] as? String) ?? ""
        guard !name.isEmpty else { return nil }
        let idx = (obj["i"] as? NSNumber)?.intValue ?? 0
        let ratio = (obj["r"] as? NSNumber)?.doubleValue ?? 0
        return ReadingProgressPayload(bookName: name,
                                      author: (obj["a"] as? String) ?? "",
                                      origin: (obj["o"] as? String) ?? "",
                                      chapterIndex: max(0, idx),
                                      chapterTitle: (obj["t"] as? String) ?? "",
                                      ratio: min(max(ratio, 0), 1))
    }

    /// 人话：「剑来 · 第 121 章 春风得意（30%）」
    static func summary(_ p: ReadingProgressPayload) -> String {
        var s = p.bookName
        s += " · 第 \(p.chapterIndex + 1) 章"
        if !p.chapterTitle.isEmpty { s += " " + p.chapterTitle }
        if p.ratio > 0.01 { s += String(format: "（%.0f%%）", p.ratio * 100) }
        return s
    }
}
