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

    // MARK: - ⭐ build 1076：哪些正文不许进缓存

    /// **视频/音频直链不缓存**（🍅大灰狼短剧：content = `https://dj.langge.uk/video/cached/<集>/720p?key=…&url=<带签名时效的番茄链接>`）
    ///   ⇒ 链接带站方签名/时效 ⇒ 24h 后再拿出来 = 过期地址 ⇒ AVPlayer 加载不了（真机「有时候加载不了」）⭐⭐⭐
    static func isVideoContent(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        let lower = t.lowercased()
        if t.hasPrefix("{") || t.hasPrefix("[") {
            let hasUrlKey = t.contains("\"url\"") || t.contains("\"video") || t.contains("\"play") || t.contains("\"src\"")
            return hasUrlKey && (lower.contains("http") || lower.contains(".mp4") || lower.contains(".m3u8"))
        }
        let head = lower.hasPrefix("http://") || lower.hasPrefix("https://")
        let playable = lower.contains(".mp4") || lower.contains(".m3u8") || lower.contains(".mp3")
            || lower.contains(".m4a") || lower.contains(".aac") || lower.contains("/video/") || lower.contains("/audio/")
        return head && playable
    }

    /// **站方提示语不缓存**（限额 / 没登录 / SVIP / 这次取失败 —— 随后会变；缓存 24h 就把人锁死）
    ///   例：「您今日免登录访问次数已达上限(3次)！…」「获取内容失败: 获取短视频内容失败」「…SVIP专享内容…」
    static func looksLikeNotice(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 120 else { return false }
        let keys = ["次数已达上限", "请登录", "登录后", "登录即可", "SVIP", "svip", "专享",
                    "打赏", "解锁", "获取内容失败", "获取失败", "获取短视频", "未登录", "暂无内容"]
        return keys.contains { t.contains($0) }
    }

    /// 清空缓存；返回清掉多少条
    @discardableResult
    static func clear() -> Int {
        let n = count()
        if let url = fileURL() { try? FileManager.default.removeItem(at: url) }
        return n
    }
}
