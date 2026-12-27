import Foundation

// ⭐⭐⭐ 自动追更下载（build 1043 · 2026-12-26「全做」清单 P3 第 3 项）⭐⭐⭐
//
// 一句话：追更检查发现书架上的书有新章 ⇒ **自动把这本书加进离线下载队列**（已缓存的章由引擎跳过，只补新章）
//
// 口径：
//   · 默认**关**（会耗流量 / 骚扰站方）；开关键 shelf.autoDownload，单次上限 shelf.autoDownloadLimit（默认 20 章）
//   · 只补「看过之后新出现的章」：seenChapterCount（上次打开这本书时记的章数）→ total（本次目录章数）
//   · **第一次检查（seen = nil）不自动下** —— 那只是记基线，不算更新（跟追更通知同一套规则）
//   · 一次最多补 limit 章（上限 200）⇒ 断更很久的书不会一口气下几百章
//
// 纯 Foundation（只算计划/文案）⇒ Linux 沙盒能真编真测；真的入队在 ShelfUpdateCenter.autoDownload

enum AutoUpdateDownload {
    static let enabledKey = "shelf.autoDownload"
    static let limitKey = "shelf.autoDownloadLimit"
    static let defaultLimit = 20
    static let maxLimit = 200

    /// 开关（默认关）
    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) == nil ? false : defaults.bool(forKey: enabledKey)
    }

    static func clampLimit(_ value: Int) -> Int { min(maxLimit, max(1, value)) }

    static func limit(defaults: UserDefaults = .standard) -> Int {
        let raw = (defaults.object(forKey: limitKey) as? NSNumber)?.intValue ?? 0
        return raw > 0 ? clampLimit(raw) : defaultLimit
    }

    /// 这一次要自动补的章（**正章节下标**）：seen..<min(total, seen + limit)
    /// - Returns: nil = 不用下（第一次检查 / 没新章 / 数据不对）
    static func plan(seen: Int?, total: Int, limit: Int) -> Range<Int>? {
        guard let seen, seen >= 0, total > seen else { return nil }
        let upper = min(total, seen + clampLimit(limit))
        return upper > seen ? seen..<upper : nil
    }

    /// 看板摘要（前 3 本 + 等 N 本）
    static func summary(queued: [(name: String, chapters: Int)]) -> String {
        guard !queued.isEmpty else { return "没有需要补的章" }
        let parts = queued.prefix(3).map { "《\($0.name)》+\($0.chapters) 章" }
        let tail = queued.count > 3 ? " 等 \(queued.count) 本" : ""
        return "已入队 \(queued.count) 本：" + parts.joined(separator: "、") + tail
    }
}