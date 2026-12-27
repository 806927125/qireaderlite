import Foundation

// ⭐⭐⭐ 聚合搜索 · 同名多源合并（build 1045 · 2026-12-27「全做」清单 P1 收尾）⭐⭐⭐
//
// 一句话：全源搜索时，同一个书名在 3 个源都搜到 ⇒ 结果里只占一行（主行 = 按源顺序最前的那个）
//   行下写「3 个源 · 最快 120 ms」，点开展开看每个源（源名 / 字数 / 耗时）
//
// 口径：
//   · 同名判定键 = 书名（+ 作者，有就带上），都做归一化（去空白 / 全角空格 / 小写）
//   · 同一个源重复出现（同源多列）只留第一条
//   · 展开后的源按耗时升序（最快的在最前；没耗时的排最后）
//
// 纯 Foundation（只依赖 Book）⇒ 沙盒能真编真测

struct SearchSourceHit: Hashable, Identifiable {
    let sourceURL: String
    let sourceName: String
    let bookUrl: String
    let wordCount: String
    let lastChapter: String
    let latencyMs: Int?
    var id: String { sourceURL + "|" + bookUrl }
}

enum SearchMerge {
    static let unknownWordCount = "字数未知"
    static let unknownLatency = "耗时未知"

    /// 归一化：去首尾空白 + 全角空格 + 连续空白压成一个 + 小写
    static func normalize(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = t.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{3000}" })
        return parts.joined(separator: " ").lowercased()
    }

    /// 同名判定键：书名（+ 作者，有就带上）
    static func key(name: String, author: String) -> String {
        let n = normalize(name)
        let a = normalize(author)
        return a.isEmpty ? n : n + "|" + a
    }

    static func key(_ book: Book) -> String { key(name: book.name, author: book.author) }

    static func hit(_ book: Book, latency: [String: Int] = [:]) -> SearchSourceHit {
        SearchSourceHit(sourceURL: book.origin,
                        sourceName: book.sourceName.isEmpty ? book.origin : book.sourceName,
                        bookUrl: book.bookUrl,
                        wordCount: book.wordCount.trimmingCharacters(in: .whitespacesAndNewlines),
                        lastChapter: book.lastChapter,
                        latencyMs: latency[book.origin])
    }

    /// 把搜索结果按书名归并（同一个源重复出现只留第一条）
    static func group(_ books: [Book], latency: [String: Int] = [:]) -> [String: [SearchSourceHit]] {
        var out: [String: [SearchSourceHit]] = [:]
        for b in books {
            let k = key(b)
            guard !k.isEmpty else { continue }
            var list = out[k] ?? []
            if !list.contains(where: { $0.sourceURL == b.origin }) {
                list.append(hit(b, latency: latency))
            }
            out[k] = list
        }
        return out
    }

    /// 每个源按耗时升序（快的在前；没耗时的排最后）
    static func sorted(_ hits: [SearchSourceHit]) -> [SearchSourceHit] {
        hits.sorted { a, b in
            switch (a.latencyMs, b.latencyMs) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return false
            }
        }
    }

    static func fastestMs(_ hits: [SearchSourceHit]) -> Int? {
        hits.compactMap(\.latencyMs).min()
    }

    /// 行下摘要：「3 个源 · 最快 120 ms」
    static func summary(_ hits: [SearchSourceHit]) -> String {
        var s = "\(hits.count) 个源"
        if let ms = fastestMs(hits) { s += " · 最快 \(ms) ms" }
        return s
    }

    /// 展开后每行：「起点中文网 · 12 万字 · 120 ms」
    static func line(_ hit: SearchSourceHit) -> String {
        var parts: [String] = [hit.sourceName]
        parts.append(hit.wordCount.isEmpty ? unknownWordCount : hit.wordCount)
        parts.append(hit.latencyMs.map { "\($0) ms" } ?? unknownLatency)
        return parts.joined(separator: " · ")
    }

    /// 只有多个源才需要展开（单源时摘要一行就够了）
    static func needsExpand(_ hits: [SearchSourceHit]) -> Bool { hits.count > 1 }
}
