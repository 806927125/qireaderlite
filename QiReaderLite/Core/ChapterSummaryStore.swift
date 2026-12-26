import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **章节摘要存档（章节摘要时间线）**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 阅读器「更多 → AI 本章小结」生成成功 ⇒ 宿主把摘要按书存下来（同章覆盖）
//   · 详情页「⋯ → 章节摘要时间线」按**当前目录顺序**列出来，点一条直接跳到那一章
//   · 纯 Foundation（UserDefaults）⇒ 沙盒 swiftc 真编真跑
// =============================================================================

struct ChapterSummary: Codable, Equatable {
    /// 章节标题（按标题对齐当前目录 —— 换源后标题没了 ⇒ aligned 里 index = nil）
    var chapterTitle: String
    var text: String
    /// 生成时间（timeIntervalSince1970）
    var time: Double
}

enum ChapterSummaryStore {
    /// 每本书最多留多少条（超了丢最旧的）
    static let limit = 200

    static func key(bookUrl: String) -> String { "chapter.summaries." + hashKey(bookUrl) }

    private static func hashKey(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }

    static func load(bookUrl: String) -> [ChapterSummary] {
        guard let data = UserDefaults.standard.data(forKey: key(bookUrl: bookUrl)) else { return [] }
        return (try? JSONDecoder().decode([ChapterSummary].self, from: data)) ?? []
    }

    private static func persist(_ list: [ChapterSummary], bookUrl: String) {
        var items = list
        if items.count > limit { items = Array(items.suffix(limit)) }
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key(bookUrl: bookUrl))
    }

    /// 存一条摘要（同一章标题 ⇒ 覆盖旧的；空标题 / 空正文 ⇒ 忽略）
    static func save(bookUrl: String, chapterTitle: String, text: String, time: Double = Date().timeIntervalSince1970) {
        let t = chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !body.isEmpty else { return }
        var list = load(bookUrl: bookUrl)
        list.removeAll { $0.chapterTitle == t }
        list.append(ChapterSummary(chapterTitle: t, text: body, time: time))
        persist(list, bookUrl: bookUrl)
    }

    static func remove(bookUrl: String, chapterTitle: String) {
        var list = load(bookUrl: bookUrl)
        list.removeAll { $0.chapterTitle == chapterTitle }
        persist(list, bookUrl: bookUrl)
    }

    static func clear(bookUrl: String) {
        UserDefaults.standard.removeObject(forKey: key(bookUrl: bookUrl))
    }

    /// 按当前目录顺序对齐：目录里找得到的按目录顺序排前面；找不到的（换源/改名）按时间倒序排后面（index = nil）
    static func aligned(summaries: [ChapterSummary], chapterTitles: [String]) -> [(index: Int?, summary: ChapterSummary)] {
        var pos: [String: Int] = [:]
        for (i, t) in chapterTitles.enumerated() where pos[t] == nil { pos[t] = i }
        var known: [(Int, ChapterSummary)] = []
        var unknown: [ChapterSummary] = []
        for s in summaries {
            if let i = pos[s.chapterTitle] { known.append((i, s)) } else { unknown.append(s) }
        }
        known.sort { $0.0 < $1.0 }
        unknown.sort { $0.time > $1.time }
        var out: [(index: Int?, summary: ChapterSummary)] = []
        for k in known { out.append((index: k.0, summary: k.1)) }
        for u in unknown { out.append((index: nil, summary: u)) }
        return out
    }
}
