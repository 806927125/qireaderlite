import Foundation

// ⭐⭐⭐ RSS 订阅（build 1047 · P4 补余项）⭐⭐⭐
//
// 自己扫标签（不靠 XMLParser）⇒ 纯 Foundation ⇒ 沙盒能真编真测
//   · 吃 RSS 2.0（<channel>/<item>）和 Atom（<entry> / <link href>）两种
//   · CDATA / HTML 实体 / 标签全去掉 ⇒ 给阅读用的纯文本
//
// 订阅存在 UserDefaults（rss.subscriptions）

struct RSSItem: Hashable, Identifiable {
    let title: String
    let link: String
    let date: String
    let summary: String
    /// 能拿到 content 就用 content，否则回退 summary
    let content: String
    var id: String { link.isEmpty ? title : link }
}

struct RSSFeed: Hashable {
    let title: String
    let link: String
    let description: String
    let items: [RSSItem]
}

enum RSSFeedParser {
    static func parse(_ raw: String) -> RSSFeed? {
        let text = raw
        guard let feedTitle = firstTag("title", in: text) else { return nil }
        var items: [RSSItem] = []
        for block in blocks("item", in: text) + blocks("entry", in: text) {
            let title = firstTag("title", in: block) ?? ""
            let link = firstTag("link", in: block) ?? attrTag("link", attr: "href", in: block) ?? ""
            let date = firstTag("pubDate", in: block) ?? firstTag("published", in: block) ?? firstTag("updated", in: block) ?? ""
            let summary = stripHTML(firstTag("description", in: block) ?? firstTag("summary", in: block) ?? "")
            let contentRaw = firstTag("content:encoded", in: block) ?? firstTag("content", in: block) ?? ""
            let content = stripHTML(contentRaw)
            if title.isEmpty && link.isEmpty { continue }
            items.append(RSSItem(title: title, link: link, date: date.trimmingCharacters(in: .whitespacesAndNewlines),
                                 summary: summary, content: content.isEmpty ? summary : content))
        }
        let desc = stripHTML(firstTag("description", in: text) ?? firstTag("subtitle", in: text) ?? "")
        return RSSFeed(title: feedTitle, link: firstTag("link", in: text) ?? "", description: desc, items: items)
    }

    // MARK: - 扫标签

    /// 抽出所有 `<tag ...>…</tag>` 里的内容（可嵌套同名标签也无所谓：只取最简单的配对）
    static func blocks(_ tag: String, in text: String) -> [String] {
        var out: [String] = []
        var rest = text[...]
        let openPrefix = "<" + tag
        while let range = rest.range(of: openPrefix) {
            // 标签名字后面得是 > 或空白（别把 <items> 当成 <item>）
            let afterName = rest[range.upperBound...]
            guard let first = afterName.first, first == ">" || first == " " || first == "\n" || first == "\t" else {
                rest = rest[range.upperBound...]
                continue
            }
            let closeTag = "</" + tag + ">"
            guard let openEnd = rest.range(of: ">", range: range.upperBound..<rest.endIndex),
                  let close = rest.range(of: closeTag, range: openEnd.upperBound..<rest.endIndex) else { break }
            out.append(unwrapCDATA(String(rest[openEnd.upperBound..<close.lowerBound])))
            rest = rest[close.upperBound...]
        }
        return out
    }

    /// 第一个 `<tag>…</tag>` 里的文本（带实体解码与 CDATA 脱壳）
    static func firstTag(_ tag: String, in text: String) -> String? {
        guard let v = blocks(tag, in: text).first else { return nil }
        return decodeEntities(v).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 属性式标签：<link href="…" />（Atom 常用）
    static func attrTag(_ tag: String, attr: String, in text: String) -> String? {
        guard let r = text.range(of: "<" + tag + " ") else { return nil }
        guard let end = text.range(of: ">", range: r.upperBound..<text.endIndex) else { return nil }
        let head = String(text[r.lowerBound..<end.upperBound])
        let needle = attr + "=\""
        guard let a = head.range(of: needle) else { return nil }
        let tail = head[a.upperBound...]
        guard let q = tail.firstIndex(of: "\"") else { return nil }
        return String(tail[..<q])
    }

    static func unwrapCDATA(_ s: String) -> String {
        var t = s
        let open = "<![CDATA["
        let close = "]]>"
        while let a = t.range(of: open), let b = t.range(of: close, range: a.upperBound..<t.endIndex) {
            let inner = String(t[a.upperBound..<b.lowerBound])
            t.replaceSubrange(a.lowerBound..<b.upperBound, with: inner)
        }
        return t
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        let table = ["&lt;": "<", "&gt;": ">", "&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " "]
        for (k, v) in table { t = t.replacingOccurrences(of: k, with: v) }
        // 数字实体 &#1234; / &#x1F600;
        if let re = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);") {
            let ns = t as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                var num = ns.substring(with: m.range(at: 1))
                var value: UInt32?
                if num.hasPrefix("x") || num.hasPrefix("X") {
                    num = String(num.dropFirst())
                    value = UInt32(num, radix: 16)
                } else {
                    value = UInt32(num)
                }
                if let v = value, let scalar = Unicode.Scalar(v) {
                    result.append(Character(scalar))
                } else {
                    result += ns.substring(with: m.range)
                }
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            t = result
        }
        return t
    }

    /// 去 HTML 标签 + 解实体 + 压空白
    static func stripHTML(_ s: String) -> String {
        var t = s
        if let re = try? NSRegularExpression(pattern: "<[^>]+>", options: [.dotMatchesLineSeparators]) {
            t = re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: " ")
        }
        t = decodeEntities(t)
        t = t.replacingOccurrences(of: "\n", with: " ")
        t = t.replacingOccurrences(of: "\r", with: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 订阅仓

struct RSSSubscription: Codable, Hashable, Identifiable {
    let url: String
    var title: String
    var id: String { url }
}

enum RSSStore {
    static let key = "rss.subscriptions"

    static func list(defaults: UserDefaults = .standard) -> [RSSSubscription] {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([RSSSubscription].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [RSSSubscription], defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }

    /// 加订阅（同一个地址只留一条；title 空就先用地址）
    @discardableResult
    static func add(url: String, title: String = "", defaults: UserDefaults = .standard) -> [RSSSubscription] {
        let u = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return list(defaults: defaults) }
        var out = list(defaults: defaults).filter { $0.url != u }
        out.insert(RSSSubscription(url: u, title: title.isEmpty ? u : title), at: 0)
        save(out, defaults: defaults)
        return out
    }

    @discardableResult
    static func remove(url: String, defaults: UserDefaults = .standard) -> [RSSSubscription] {
        let out = list(defaults: defaults).filter { $0.url != url }
        save(out, defaults: defaults)
        return out
    }
}
