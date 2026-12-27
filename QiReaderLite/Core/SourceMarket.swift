import Foundation

// ⭐⭐⭐ 书源市场（build 1047 · P4 补余项）⭐⭐⭐
//
// 一个「市场」= 一份 JSON 目录：每个分组带上名字 / 说明 / 一组书源
//   吃三种形状：
//     A. { "markets": [ { "name": "…", "description": "…", "sources": [ {书源…}, … ] } ] }
//     B. 顶层数组，每项就是一个分组（同上）
//     C. 直接是书源数组 ⇒ 每个书源自己一个入口（description 用 bookSourceComment）
//
// ⚠️ 轻阅没有自己的后端 / 默认市场 ⇒ 市场地址由用户自己填（存在 market.url）
// 纯 Foundation ⇒ 沙盒能真编真测

struct MarketEntry: Identifiable {
    let id: String
    let name: String
    let detail: String
    let sources: [[String: Any]]
    var count: Int { sources.count }
}

enum SourceMarket {
    static let urlKey = "market.url"

    static func isMarketURL(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.hasPrefix("http://") || t.hasPrefix("https://")
    }

    static func parse(_ data: Data) -> [MarketEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return [] }
        if let dict = root as? [String: Any] {
            if let rows = dict["markets"] as? [[String: Any]] {
                return entries(fromGroups: rows)
            }
            if dict["sources"] is [[String: Any]] {
                return entries(fromGroups: [dict])
            }
            if dict["bookSourceUrl"] != nil {
                return [entry(fromSource: dict, index: 0)]
            }
            return []
        }
        if let arr = root as? [[String: Any]] {
            // 数组里有 bookSourceUrl ⇒ 当书源数组；否则当分组数组
            if arr.contains(where: { $0["bookSourceUrl"] != nil }) {
                return arr.filter { $0["bookSourceUrl"] != nil }.enumerated().map { entry(fromSource: $1, index: $0) }
            }
            return entries(fromGroups: arr)
        }
        return []
    }

    private static func entries(fromGroups rows: [[String: Any]]) -> [MarketEntry] {
        var out: [MarketEntry] = []
        for (i, g) in rows.enumerated() {
            let sources = (g["sources"] as? [[String: Any]]) ?? (g["bookSources"] as? [[String: Any]]) ?? []
            let filtered = sources.filter { $0["bookSourceUrl"] != nil }
            guard !filtered.isEmpty else { continue }
            let name = (g["name"] as? String) ?? (g["title"] as? String) ?? ("分组 " + String(i + 1))
            let detail = (g["description"] as? String) ?? (g["detail"] as? String) ?? ""
            out.append(MarketEntry(id: "group-" + String(i) + "-" + name, name: name, detail: detail, sources: filtered))
        }
        return out
    }

    private static func entry(fromSource s: [String: Any], index: Int) -> MarketEntry {
        let name = (s["bookSourceName"] as? String) ?? (s["bookSourceUrl"] as? String) ?? ("书源 " + String(index + 1))
        let detail = (s["bookSourceComment"] as? String) ?? ""
        return MarketEntry(id: "src-" + String(index) + "-" + name, name: name, detail: detail, sources: [s])
    }

    static func summary(_ entries: [MarketEntry]) -> String {
        if entries.isEmpty { return "市场里没有可导入的书源" }
        let total = entries.reduce(0) { $0 + $1.count }
        return "\(entries.count) 个分组 · 共 \(total) 个书源"
    }
}
