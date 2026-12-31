import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// =============================================================================
// ⭐⭐⭐⭐⭐ **元数据补全**（2026-12-26「全做」P1；2026-12-31 用户：「元数据补全应该去百度里找候选」）⭐⭐⭐⭐⭐
//   · 用书名去**百度百科**搜索结果页找候选（标题 / 摘要 / 作者 / 年份）
//   · 用户点一个候选 ⇒ 写回书架的 Book（author / intro）
//   · 纯 Foundation（URLSession + 字符串扫描）⇒ 沙盒 swiftc 能真编真跑
//
// ⚠️ 为什么换掉 Google Books / Open Library：
//   · 中文网文（番茄 / 起点 / 纵横这些）在那边基本查不到 ⇒ 用户搜出来是空的
//   · 百度百科是中文网文 / 出版物最全的一份 ⇒「去百度里找候选」⭐⭐⭐
//
// ⚠️ 只用 **百科搜索结果页**（`baike.baidu.com/search/none?word=…`）：
//   · 百度网页搜索（www.baidu.com/s、m.baidu.com/s）在非中国网络会 302 到验证页 / 图形验证码
//   · 百科词条详情页（/item/…）也有安全验证（403）
//   · 搜索结果页是**服务端渲染的普通 HTML**（2026-12-31 实测 200 / ~80KB）⇒ 最稳 ⭐
//   · 所以候选**不带封面**（搜索页里没有封面图；写回时 `coverURL` 为空 ⇒ 原封面不动）⭐
// =============================================================================

struct MetadataCandidate: Equatable, Identifiable {
    var id: String { "\(sourceName)|\(title)|\(authors)" }
    let sourceName: String
    let title: String
    let authors: String
    let intro: String
    let coverURL: String
    let publisher: String
    let year: String
}

enum MetadataEnrich {
    static let sourceName = "百度百科"

    /// 找候选：先按书名查；查不到且带了作者 ⇒ 再按「书名 作者」查一次
    static func search(title: String, author: String) async -> [MetadataCandidate] {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        var out = await fetchBaike(word: t)
        if out.isEmpty {
            let a = author.trimmingCharacters(in: .whitespacesAndNewlines)
            if !a.isEmpty { out = await fetchBaike(word: t + " " + a) }
        }
        // 去重（标题 + 作者相同的只留一条）
        var seen = Set<String>()
        return out.filter { c in seen.insert(c.title + "|" + c.authors).inserted }
    }

    /// 抓百度百科搜索结果页
    static func fetchBaike(word: String) async -> [MetadataCandidate] {
        guard let enc = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://baike.baidu.com/search/none?word=\(enc)") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        // ⚠️ 必须带浏览器 UA + 中文 Accept-Language（当爬虫会被拦）
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else { return [] }
        return parseSearchPage(html)
    }

    // MARK: - 纯函数（沙盒 swiftc 真跑）

    /// 解析百度百科搜索结果页里的候选
    ///
    /// HTML 形态（2026-12-31 实测）：
    /// ```
    /// <ul class="search-list" alog-group="g-1" id="searchList">
    ///   <li><a href="http://baike.baidu.com/item/…"><span><em>大梦主</em>_百度百科</span><em class="arrow"></em>
    ///       <p>《<em>大梦主</em>》是阅文集团白金作家忘语创作的幻想修仙小说，…</p></a></li>
    ///   <div class="grey"></div>
    ///   <li>…</li>
    /// </ul>
    /// ```
    static func parseSearchPage(_ html: String) -> [MetadataCandidate] {
        guard let block = searchListBlock(html) else { return [] }
        var out: [MetadataCandidate] = []
        for item in splitItems(block) {
            guard let spanHTML = firstTag(item, "span") else { continue }
            let titleInfo = splitTitle(cleanText(stripTags(spanHTML)))
            guard !titleInfo.base.isEmpty else { continue }
            let summary = cleanText(stripTags(firstTag(item, "p") ?? ""))
            let hay = titleInfo.desc + " " + summary
            out.append(MetadataCandidate(sourceName: sourceName,
                                         title: titleInfo.base,
                                         authors: extractAuthor(hay),
                                         intro: String(summary.prefix(300)),
                                         coverURL: "",
                                         publisher: "",
                                         year: extractYear(hay)))
        }
        return out
    }

    /// `<ul … id="searchList">…</ul>` 里的内容（没有就 nil）
    static func searchListBlock(_ html: String) -> String? {
        if let r = html.range(of: "id=\"searchList\"") {
            return blockBody(from: r.upperBound, in: html)
        }
        if let r = html.range(of: "class=\"search-list\"") {
            return blockBody(from: r.upperBound, in: html)
        }
        return nil
    }

    private static func blockBody(from start: String.Index, in html: String) -> String? {
        guard let gt = html.range(of: ">", range: start..<html.endIndex),
              let end = html.range(of: "</ul>", range: gt.upperBound..<html.endIndex) else { return nil }
        return String(html[gt.upperBound..<end.lowerBound])
    }

    /// 按 `<li>…</li>` 切候选
    static func splitItems(_ block: String) -> [String] {
        var out: [String] = []
        var rest = block[...]
        while let s = rest.range(of: "<li"), let e = rest.range(of: "</li>", range: s.upperBound..<rest.endIndex) {
            out.append(String(rest[s.upperBound..<e.lowerBound]))
            rest = rest[e.upperBound...]
        }
        return out
    }

    /// 取第一个 `<tag …>…</tag>` 的内部内容（没有就 nil）
    static func firstTag(_ s: String, _ tag: String) -> String? {
        guard let open = s.range(of: "<" + tag) else { return nil }
        let after = open.upperBound
        if after < s.endIndex {
            let ch = s[after]
            if ch != ">" && ch != " " && ch != "\t" && ch != "\n" { return nil }
        }
        guard let gt = s.range(of: ">", range: open.upperBound..<s.endIndex),
              let close = s.range(of: "</" + tag + ">", range: gt.upperBound..<s.endIndex) else { return nil }
        return String(s[gt.upperBound..<close.lowerBound])
    }

    /// 去掉 HTML 标签 + 解基本实体（`<em>` 这类包在词上的都要去掉）
    static func stripTags(_ s: String) -> String {
        var out = ""
        var inTag = false
        for ch in s {
            if ch == "<" { inTag = true; continue }
            if ch == ">" { inTag = false; continue }
            if !inTag { out.append(ch) }
        }
        let ents: [(String, String)] = [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
                                        ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " ")]
        for (k, v) in ents { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }

    /// 压空白（换行 / 多空格 ⇒ 单个空格）+ trim
    static func cleanText(_ s: String) -> String {
        var out = ""
        var lastSpace = false
        for ch in s {
            if ch == "\n" || ch == "\t" || ch == "\r" || ch == " " || ch == "\u{3000}" {
                if !lastSpace { out.append(" ") }
                lastSpace = true
            } else {
                out.append(ch)
                lastSpace = false
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 词条名清洗：去 `_百度百科` / ` - 百度百科` 后缀，拆出括号里的补充说明
    ///   例：`大梦主_百度百科` ⇒ 大梦主；`凡人修仙传(忘语创作的长篇网络小说) - 百度百科` ⇒ (凡人修仙传, 忘语创作的长篇网络小说)
    static func splitTitle(_ raw: String) -> (base: String, desc: String) {
        var t = raw
        for suffix in ["_百度百科", " - 百度百科", "- 百度百科", "_ 百度百科", "-百度百科"] {
            if t.hasSuffix(suffix) { t = String(t.dropLast(suffix.count)) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = t.firstIndex(where: { $0 == "(" || $0 == "（" }) {
            let base = String(t[..<i]).trimmingCharacters(in: .whitespaces)
            var desc = String(t[t.index(after: i)...])
            if desc.hasSuffix(")") || desc.hasSuffix("）") { desc = String(desc.dropLast()) }
            return (base, desc.trimmingCharacters(in: .whitespaces))
        }
        return (t, "")
    }

    /// 从「标题补充说明 + 摘要」里抠作者（抠不到就空 ⇒ 写回时不覆盖原值）
    ///   例：「阅文集团白金作家忘语创作的幻想修仙小说」⇒ 忘语
    ///       「网络作家忘语的长篇仙侠小说」⇒ 忘语
    ///       「作者：忘语」/「作者简介 忘语，本名…」⇒ 忘语
    ///       「忘语创作的长篇网络小说」⇒ 忘语
    static func extractAuthor(_ text: String) -> String {
        for kw in ["作者简介", "作家", "作者：", "作者:"] {
            if let name = token(after: kw, in: text), isValidName(name) { return name }
        }
        if let name = token(before: "创作", in: text), isValidName(name) { return name }
        return ""
    }

    /// 关键词**后面**那一段的第一个词
    static func token(after kw: String, in text: String) -> String? {
        guard let r = text.range(of: kw) else { return nil }
        return firstWord(in: String(text[r.upperBound...]))
    }

    /// 关键词**前面**那一段的最后一个词
    static func token(before kw: String, in text: String) -> String? {
        guard let r = text.range(of: kw) else { return nil }
        return lastWord(in: String(text[..<r.lowerBound]))
    }

    private static let wordStops: Set<Character> = Set("，。、；;：:（）() \u{3000}\n\t的著和与及是由为在")

    private static func firstWord(in s: String) -> String? {
        // 跳过前导空白 / 冒号 / 逗号（「作者简介 忘语，…」这种）
        var seg = ""
        var started = false
        for ch in s {
            if !started {
                if ch == " " || ch == "\u{3000}" || ch == "\n" || ch == "\t" || ch == "：" || ch == ":" || ch == "，" || ch == "," { continue }
                started = true
            }
            if wordStops.contains(ch) { break }
            seg.append(ch)
            if seg.count > 16 { break }
        }
        // 短语截断（「忘语创作的…」⇒ 忘语）
        for p in ["创作", "所著", "著作", "的长篇", "的小说", "的玄幻", "的仙侠", "的武侠"] {
            if let r = seg.range(of: p), r.lowerBound != seg.startIndex {
                seg = String(seg[..<r.lowerBound])
                break
            }
        }
        return seg.isEmpty ? nil : seg
    }

    private static func lastWord(in s: String) -> String? {
        var out: [Character] = []
        for ch in s.reversed() {
            if wordStops.contains(ch) { break }
            out.append(ch)
            if out.count > 16 { break }
        }
        if out.isEmpty { return nil }
        return String(out.reversed())
    }

    private static func isValidName(_ s: String) -> Bool {
        let n = s.count
        guard n >= 2 && n <= 12 else { return false }
        return !s.allSatisfy { $0.isNumber }
    }

    /// 抠年份（摘要里「2020年5月…」这种）
    static func extractYear(_ text: String) -> String {
        let chars = Array(text)
        var i = 0
        while i + 4 < chars.count {
            let four = String(chars[i..<(i + 4)])
            if four.allSatisfy({ $0.isNumber }), chars[i + 4] == "年",
               four.hasPrefix("19") || four.hasPrefix("20") {
                return four
            }
            i += 1
        }
        return ""
    }
}
