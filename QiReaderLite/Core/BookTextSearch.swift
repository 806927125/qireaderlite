import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ 书内搜索的核心逻辑（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 在**一章正文**里找关键词（不区分大小写；中文/英文都能搜）
//   · 命中片段带前后文（context 字）+ 省略号；换行压成空格（列表里一行一个片段好看）
//   · 章节**标题**命中也算一条（没缓存正文的章也能搜出来）
//   · 纯 Foundation ⇒ 沙盒 swiftc 真编真跑（见 test/book-text-search-test.swift）
// =============================================================================

/// 一条书内搜索结果（一章一条）
struct BookSearchHit: Equatable {
    /// 正文章节下标（除去卷之后的下标 —— 与宿主目录/进度的口径一致）
    var chapterIndex: Int
    var title: String
    /// 命中片段（第一条；标题命中而正文没命中时就是标题本身）
    var snippet: String
    /// 这一章命中几次（标题命中也算 1 次）
    var count: Int
}

enum BookTextSearch {

    /// 在一段正文里找关键词
    /// - Returns: 命中次数 + 最多 `limit` 个片段（每个片段 = 关键词前后各 `context` 字）
    static func find(in text: String, keyword: String, limit: Int = 2, context: Int = 16) -> (count: Int, snippets: [String]) {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, !text.isEmpty, limit > 0 else { return (0, []) }
        let ns = text as NSString
        var count = 0
        var snippets: [String] = []
        var cursor = 0
        while cursor < ns.length {
            let r = ns.range(of: kw, options: [.caseInsensitive], range: NSRange(location: cursor, length: ns.length - cursor))
            if r.location == NSNotFound || r.length == 0 { break }
            count += 1
            if snippets.count < limit {
                let start = max(0, r.location - context)
                let end = min(ns.length, r.location + r.length + context)
                var s = ns.substring(with: NSRange(location: start, length: end - start))
                s = s.replacingOccurrences(of: "\r\n", with: " ")
                s = s.replacingOccurrences(of: "\n", with: " ")
                s = s.replacingOccurrences(of: "\r", with: " ")
                s = s.replacingOccurrences(of: "\t", with: " ")
                if start > 0 { s = "…" + s }
                if end < ns.length { s = s + "…" }
                snippets.append(s)
            }
            cursor = r.location + r.length
        }
        return (count, snippets)
    }

    /// 在一批章节里搜（只有命中才返回）
    /// - Parameter chapters: (正文章节下标, 标题, 正文)
    static func search(chapters: [(index: Int, title: String, text: String)],
                       keyword: String,
                       limitPerChapter: Int = 2,
                       context: Int = 16) -> [BookSearchHit] {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return [] }
        var out: [BookSearchHit] = []
        for c in chapters {
            let titleHit = c.title.range(of: kw, options: [.caseInsensitive]) != nil
            let res = find(in: c.text, keyword: kw, limit: limitPerChapter, context: context)
            guard res.count > 0 || titleHit else { continue }
            var snippet = res.snippets.first ?? ""
            if res.count == 0 { snippet = c.title }
            out.append(BookSearchHit(chapterIndex: c.index, title: c.title, snippet: snippet,
                                     count: res.count + (titleHit ? 1 : 0)))
        }
        return out
    }

    /// 字节数说人话：0 B / 1023 B / 1.5 KB / 4.5 MB / 1.20 GB
    static func humanSize(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1024
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1024)
    }
}
