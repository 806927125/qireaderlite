import Foundation

// ⭐⭐⭐ 录制 → 书源草稿（build 1046 · 2026-12-27「全做」清单 P4 第 9 项）⭐⭐⭐
//
// 输入：「浏览器录制」录到的请求（fetch / xhr）+ 站点地址
// 输出：一份带注释点（notes）的书源 JSON 草稿：认出搜索请求就连模板一起填进去
//   · 搜索请求认：url / body 里带 search / keyword / wd= / kw= / query= / q=
//   · 带 /api/ 或 json 的 → JSON 模板（JSONPath）；否则 → 静态 HTML 模板（CSS）
//   · 认不出搜索请求 ⇒ 用 /search?keyword={{key}} 兑底 + 提醒
//
// ⚠️ 这是「草稿」不是成品：规则还要用「规则调试器」一条条试
// 纯 Foundation ⇒ 沙盒能真编真测

struct SourceDraft: Hashable {
    let json: String
    let notes: [String]
    /// 0…3 颗星（认出搜索请求 + 域名可得 ⇒ 3）
    let confidence: Int
}

enum RecordedSourceGen {
    struct Req: Hashable {
        let kind: String
        let method: String
        let url: String
        let body: String
    }

    static let searchWords = ["search", "keyword", "wd=", "kw=", "query=", "q=", "key="]

    static func origin(_ url: String) -> String {
        guard let u = URL(string: url), let scheme = u.scheme?.lowercased(), let host = u.host else { return "" }
        if let port = u.port { return scheme + "://" + host + ":" + String(port) }
        return scheme + "://" + host
    }

    static func host(_ url: String) -> String { URL(string: url)?.host ?? "" }

    static func searchRequest(in reqs: [Req]) -> Req? {
        for r in reqs {
            let hay = (r.url + " " + r.body).lowercased()
            if searchWords.contains(where: { hay.contains($0) }) { return r }
        }
        return nil
    }

    /// 把 URL 里的关键字值换成 {{key}}（只动 keyword 类参数）
    static func templatize(_ url: String) -> String {
        guard var comps = URLComponents(string: url) else { return url }
        if let items = comps.queryItems {
            comps.queryItems = items.map { item in
                let name = item.name.lowercased()
                if ["keyword", "key", "wd", "kw", "query", "q", "word", "k"].contains(name) {
                    return URLQueryItem(name: item.name, value: "{{key}}")
                }
                return item
            }
        }
        // URLComponents 会把 {{key}} 里的花括号编码掉 ⇒ 手动还原
        return (comps.url?.absoluteString ?? url)
            .replacingOccurrences(of: "%7B%7Bkey%7D%7D", with: "{{key}}")
    }

    static func templatizeBody(_ body: String) -> String {
        let pairs = body.split(separator: "&").map(String.init)
        var out: [String] = []
        for p in pairs {
            let parts = p.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { out.append(p); continue }
            let key = parts[0].lowercased()
            if ["keyword", "key", "wd", "kw", "query", "q", "word", "k"].contains(key) {
                out.append(parts[0] + "={{key}}")
            } else {
                out.append(p)
            }
        }
        return out.joined(separator: "&")
    }

    static func draft(siteURL: String, requests: [Req]) -> SourceDraft {
        var notes: [String] = []
        var base = origin(siteURL)
        if base.isEmpty, let first = requests.first { base = origin(first.url) }
        if base.isEmpty { base = "https://example.com" }
        let name = host(base).isEmpty ? "新书源" : host(base)

        let search = searchRequest(in: requests)
        var isJSON = false
        var searchUrl = "/search?keyword={{key}}"
        if let s = search {
            let path = s.url.replacingOccurrences(of: origin(s.url), with: "")
            let method = s.method.uppercased()
            if method == "POST" && !s.body.isEmpty {
                searchUrl = path + ",{\"method\":\"POST\",\"body\":\"" + templatizeBody(s.body) + "\"}"
            } else {
                searchUrl = templatize(path)
            }
            let hay = (s.url + " " + s.body).lowercased()
            isJSON = hay.contains("/api/") || hay.contains("json")
        } else {
            notes.append("没从录到的请求里认出搜索接口 ⇒ searchUrl 先用 /search?keyword={{key}} 兑底，改成实际地址")
        }
        let hasAPI = requests.contains { $0.url.lowercased().contains("/api/") || $0.url.lowercased().contains("json") }
        if hasAPI { isJSON = true }

        var ruleSearch: [String: String]
        var ruleToc: [String: String]
        var ruleContent: [String: String]
        if isJSON {
            ruleSearch = ["bookList": "$.data.list[*]", "name": "$.name", "author": "$.author", "bookUrl": "$.id", "coverUrl": "$.cover", "lastChapter": "$.lastChapter"]
            ruleToc = ["chapterList": "$.data.chapters[*]", "chapterName": "$.title", "chapterUrl": "$.id"]
            ruleContent = ["content": "$.data.content"]
            notes.append("接口看起来是 JSON：规则先按 $.data.list[*] 这类 JSONPath 写了，按实际字段改")
        } else {
            ruleSearch = ["bookList": ".book-list li", "name": "h3 a@text", "author": ".author@text", "bookUrl": "h3 a@href", "coverUrl": "img@src"]
            ruleToc = ["chapterList": "#list dd a", "chapterName": "text", "chapterUrl": "href"]
            ruleContent = ["content": "#content@textNodes", "nextContentUrl": ".next@href"]
            notes.append("看着是静态页面：bookList / 目录 / 正文先用占位选择器，用「规则调试器」逐条换成真的")
        }
        let obj: [String: Any] = [
            "bookSourceName": name,
            "bookSourceUrl": base,
            "bookSourceGroup": "录制草稿",
            "bookSourceType": 0,
            "enabled": true,
            "enabledExplore": true,
            "searchUrl": searchUrl,
            "ruleSearch": ruleSearch,
            "ruleToc": ruleToc,
            "ruleContent": ruleContent,
        ]
        let json = (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        notes.append("把 bookSourceUrl 改成目标站主页；搜一次、开一章确认能不能跑")
        // ★数：认出搜索 2 分 / 有请求但没认出 1 分 / 啥也没有 0 分；域名可得 +1
        let found = search != nil ? 2 : (requests.isEmpty ? 0 : 1)
        let confidence = found + (host(base).isEmpty ? 0 : 1)
        return SourceDraft(json: json, notes: notes, confidence: min(3, confidence))
    }
}
