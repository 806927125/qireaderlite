import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **书源自动快照**（2026-12-26 用户：「全做」P0 第 2 件）⭐⭐⭐⭐⭐
//
//   · 每次 AI 修源 / 规则补丁 写入前，自动存一版「改之前的原始 JSON」
//   · 每个源最多留 12 版；可按时间看、一键恢复到任意一版
//   · 纯 Foundation（UserDefaults）⇒ 沙盒真编真跑 ⭐⭐⭐
// =============================================================================

struct SourceSnapshot: Equatable {
    let time: Double
    let reason: String
    /// 原始 JSON 文本（书源 raw）
    let raw: String
}

enum SourceSnapshotStore {
    static let limit = 12

    static func key(for url: String) -> String { "source.snapshots." + fnv1aHex(url) }

    static func load(for url: String) -> [SourceSnapshot] {
        guard let text = UserDefaults.standard.string(forKey: key(for: url)),
              let data = text.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { it in
            guard let raw = it["raw"] as? String else { return nil }
            return SourceSnapshot(time: (it["time"] as? NSNumber)?.doubleValue ?? 0,
                                  reason: (it["reason"] as? String) ?? "",
                                  raw: raw)
        }
    }

    static func save(_ list: [SourceSnapshot], for url: String) {
        var items = list
        if items.count > limit { items = Array(items.prefix(limit)) }
        let arr: [[String: Any]] = items.map { ["time": $0.time, "reason": $0.reason, "raw": $0.raw] }
        guard let data = try? JSONSerialization.data(withJSONObject: arr),
              let text = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(text, forKey: key(for: url))
    }

    /// 写入前存一版快照（同 raw 不重复存）
    static func push(for url: String, raw: [String: Any], reason: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: raw),
              let text = String(data: data, encoding: .utf8) else { return }
        var list = load(for: url)
        if list.first?.raw == text { return }
        list.insert(SourceSnapshot(time: Date().timeIntervalSince1970, reason: reason, raw: text), at: 0)
        save(list, for: url)
    }

    static func latest(for url: String) -> SourceSnapshot? { load(for: url).first }

    static func clear(for url: String) {
        UserDefaults.standard.removeObject(forKey: key(for: url))
    }

    /// 把快照 raw 还原成书源（解析失败 ⇒ nil）
    static func parse(_ snap: SourceSnapshot) -> (list: [BookSource], raws: [String: [String: Any]])? {
        guard let data = snap.raw.data(using: .utf8) else { return nil }
        guard let parsed = try? BookSourceParser.parse(data, archive: false), !parsed.list.isEmpty else { return nil }
        return (parsed.list, parsed.raws)
    }
}
