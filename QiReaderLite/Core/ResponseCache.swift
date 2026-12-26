import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **响应缓存层**（2026-12-26 用户：「全做」P0）⭐⭐⭐⭐⭐
//
//   · 正文（content）按「源地址 + 章节地址 + 规则指纹」缓存 24h，200 条上限（LRU 截断）
//   · 规则改了 ⇒ 指纹变 ⇒ 缓存自然失效（不会拿旧规则的缓存）
//   · 失败时由调用方回退到缓存（SourceService.content 里先查缓存）
//   · 落盘：Caches/qr-response-cache.json（App 重装/系统清缓存会清掉）
//   · 纯 Foundation ⇒ 沙盒能真编真跑 ⭐⭐⭐
// =============================================================================

struct CachedContent: Codable {
    let title: String
    let content: String
    let nextUrl: String
    let at: Double
}

enum ResponseCache {
    /// 缓存有效期（秒）：24h
    static let ttl: TimeInterval = 24 * 3600
    /// 最多缓存条数
    static let limit = 200

    static func fileURL() -> URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return dir.appendingPathComponent("qr-response-cache.json")
    }

    /// 缓存键：源地址 + 章节地址 + 规则指纹（规则改了 ⇒ 键变）
    static func contentKey(source: BookSource, chapterURL: String) -> String {
        let sig = [
            source.bookSourceUrl,
            chapterURL,
            source.ruleContent.content.raw ?? "",
            source.ruleContent.nextContentUrl.raw ?? "",
            source.jsLib ?? "",
        ].joined(separator: "|")
        return fnv1aHex(sig)
    }

    private static func load() -> [String: CachedContent] {
        guard let url = fileURL(), let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: CachedContent].self, from: data) else { return [:] }
        return map
    }

    private static func save(_ map: [String: CachedContent]) {
        guard let url = fileURL(), let data = try? JSONEncoder().encode(map) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// 读缓存（过期/不存在 ⇒ nil）
    static func getContent(key: String) -> SourceService.ContentDTO? {
        let map = load()
        guard let c = map[key], Date().timeIntervalSince1970 - c.at < ttl else { return nil }
        let json: [String: Any] = ["title": c.title, "content": c.content, "nextUrl": c.nextUrl]
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(SourceService.ContentDTO.self, from: data)
    }

    /// 写缓存（截断到 limit 条：按 at 新→旧保留）
    static func putContent(key: String, dto: SourceService.ContentDTO) {
        guard !dto.content.isEmpty else { return }
        var map = load()
        map[key] = CachedContent(title: dto.title, content: dto.content, nextUrl: dto.nextUrl, at: Date().timeIntervalSince1970)
        if map.count > limit {
            let sorted = map.sorted { $0.value.at > $1.value.at }
            map = Dictionary(uniqueKeysWithValues: Array(sorted.prefix(limit)).map { ($0.key, $0.value) })
        }
        save(map)
    }

    static func count() -> Int { load().count }

    /// 清空缓存；返回清掉多少条
    @discardableResult
    static func clear() -> Int {
        let n = count()
        if let url = fileURL() { try? FileManager.default.removeItem(at: url) }
        return n
    }
}
