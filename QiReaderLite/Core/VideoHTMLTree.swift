import Foundation

// ⭐⭐⭐ host.parseHtml 的实现：HTML ⇒ JSON 树（纯 Foundation，Linux 沙盒可测）⭐⭐⭐
//
// 形状照 hongguo-android-cast 的 SourceRuntimeSupport.htmlTree（jsoup 版）：
//   · 元素：{ "tag": "div", "attrs": {…}, "children": [...] }   （attrs / children 为空时**不写**）
//   · 文本：{ "text": "…" }
//   · 根：{ "children": [...] }（= document）
//
// ⚠️ 没有用 CSS 选择器（原仓库也不是 DOM 查询，模块自己递归找节点）
//   ⇒ 只要 tag / attrs / children / text 四件对得上，22 个模块就能跑
// ⚠️ 限制跟 Java 一样：节点数 > 60000 或深度 >= 128 ⇒ 停手（防爆内存/栈）

enum VideoHTMLTree {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta",
        "param", "source", "track", "wbr",
    ]
    private static let rawTags: Set<String> = ["script", "style"]
    private static let rcdataTags: Set<String> = ["textarea", "title"]
    /// 这些标签遇到同名兄弟会先自己收尾（jsoup 也会这样自动闭合）
    private static let autoClose: [String: Set<String>] = [
        "li": ["li"],
        "p": ["p"],
        "dt": ["dt", "dd"],
        "dd": ["dt", "dd"],
        "option": ["option"],
        "tr": ["tr", "td", "th"],
        "td": ["td", "th"],
        "th": ["td", "th"],
    ]
    private static let bannedAttr: Set<String> = ["__proto__", "constructor", "prototype"]

    private final class Node {
        let tag: String?
        var attrs: [String: String] = [:]
        var text: String = ""
        var children: [Node] = []
        init(tag: String?) { self.tag = tag }

        func dictionary() -> [String: Any] {
            guard let tag else { return ["text": text] }
            var out: [String: Any] = ["tag": tag]
            if !attrs.isEmpty { out["attrs"] = attrs }
            if !children.isEmpty { out["children"] = children.map { $0.dictionary() } }
            return out
        }
    }

    static func json(_ html: String) -> String {
        let root = build(html)
        var out: [String: Any] = [:]
        if !root.children.isEmpty { out["children"] = root.children.map { $0.dictionary() } }
        guard JSONSerialization.isValidJSONObject(out),
              let data = try? JSONSerialization.data(withJSONObject: out, options: []),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    // MARK: - 解析

    private static func build(_ html: String) -> Node {
        let document = Node(tag: nil)
        let chars = Array(html)
        let n = chars.count
        var stack: [Node] = [document]
        var count = 0
        var i = 0

        func appendText(_ value: String) {
            guard !value.isEmpty else { return }
            let node = Node(tag: nil)
            node.text = value
            stack[stack.count - 1].children.append(node)
            count += 1
        }

        while i < n {
            if count > 60000 || stack.count >= 128 {
                // ⚠️ 超限就停手（跟 Java 一样直接放弃整页解析结果）
                if stack.count >= 128 || count > 60000 { break }
            }
            let c = chars[i]
            if c != "<" {
                let start = i
                while i < n && chars[i] != "<" { i += 1 }
                appendText(decodeEntities(String(chars[start..<i])))
                continue
            }
            // 注释 / doctype / 处理指令
            if matches(chars, i, "<!--") {
                i += 4
                while i + 2 < n && !(chars[i] == "-" && chars[i + 1] == "-" && chars[i + 2] == ">") { i += 1 }
                i = min(n, i + 3)
                continue
            }
            if matches(chars, i, "<!") || matches(chars, i, "<?") {
                while i < n && chars[i] != ">" { i += 1 }
                i = min(n, i + 1)
                continue
            }
            // 结束标签
            if matches(chars, i, "</") {
                i += 2
                let start = i
                while i < n && !(chars[i] == ">" || chars[i].isWhitespace) { i += 1 }
                let name = String(chars[start..<i]).lowercased()
                while i < n && chars[i] != ">" { i += 1 }
                i = min(n, i + 1)
                if let hit = stack.lastIndex(where: { $0.tag == name }), hit > 0 {
                    stack.removeSubrange(hit..<stack.count)
                }
                continue
            }
            // 开始标签
            i += 1
            let nameStart = i
            while i < n && !chars[i].isWhitespace && chars[i] != ">" && chars[i] != "/" { i += 1 }
            let tag = String(chars[nameStart..<i]).lowercased()
            if tag.isEmpty {
                appendText("<")
                continue
            }
            var attrs: [String: String] = [:]
            var selfClosing = false
            while i < n {
                while i < n && chars[i].isWhitespace { i += 1 }
                if i >= n { break }
                if chars[i] == ">" { i += 1; break }
                if chars[i] == "/" {
                    if i + 1 < n && chars[i + 1] == ">" { selfClosing = true; i += 2; break }
                    i += 1
                    continue
                }
                let keyStart = i
                while i < n, !chars[i].isWhitespace, chars[i] != "=", chars[i] != ">", chars[i] != "/" { i += 1 }
                let key = String(chars[keyStart..<i]).lowercased()
                while i < n && chars[i].isWhitespace { i += 1 }
                var value = ""
                if i < n && chars[i] == "=" {
                    i += 1
                    while i < n && chars[i].isWhitespace { i += 1 }
                    if i < n && (chars[i] == "\"" || chars[i] == "'") {
                        let quote = chars[i]
                        i += 1
                        let valStart = i
                        while i < n && chars[i] != quote { i += 1 }
                        value = String(chars[valStart..<i])
                        if i < n { i += 1 }
                    } else {
                        let valStart = i
                        while i < n, !chars[i].isWhitespace, chars[i] != ">" { i += 1 }
                        value = String(chars[valStart..<i])
                    }
                }
                if !key.isEmpty, !bannedAttr.contains(key) {
                    attrs[key] = decodeEntities(value)
                }
            }
            // 同名兄弟自动收尾
            if let closes = autoClose[tag], let top = stack.last?.tag, closes.contains(top) {
                stack.removeLast()
            }
            let node = Node(tag: tag)
            node.attrs = attrs
            stack[stack.count - 1].children.append(node)
            count += 1
            if voidTags.contains(tag) || selfClosing { continue }
            stack.append(node)
            // script / style / textarea / title：一直读到配套的结束标签
            if rawTags.contains(tag) || rcdataTags.contains(tag) {
                let closeTag = "</" + tag
                let contentStart = i
                var end = n
                var scan = i
                while scan < n {
                    if chars[scan] == "<" && matchesLower(chars, scan, closeTag) { end = scan; break }
                    scan += 1
                }
                var content = String(chars[contentStart..<end])
                if rcdataTags.contains(tag) { content = decodeEntities(content) }
                if !content.isEmpty {
                    let textNode = Node(tag: nil)
                    textNode.text = content
                    node.children.append(textNode)
                    count += 1
                }
                i = end
                // 跳过结束标签
                if matchesLower(chars, i, closeTag) {
                    while i < n && chars[i] != ">" { i += 1 }
                    i = min(n, i + 1)
                }
                stack.removeLast()
            }
        }
        return document
    }

    private static func matches(_ chars: [Character], _ at: Int, _ needle: String) -> Bool {
        let target = Array(needle)
        guard at + target.count <= chars.count else { return false }
        for k in 0..<target.count where chars[at + k] != target[k] { return false }
        return true
    }

    private static func matchesLower(_ chars: [Character], _ at: Int, _ lowerNeedle: String) -> Bool {
        let target = Array(lowerNeedle)
        guard at + target.count <= chars.count else { return false }
        for k in 0..<target.count {
            let c = chars[at + k]
            let lower = Character(String(c).lowercased())
            if lower != target[k] { return false }
        }
        return true
    }

    // MARK: - 实体

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "ldquo": "“", "rdquo": "”",
        "lsquo": "‘", "rsquo": "’", "middot": "·", "copy": "©", "reg": "®",
        "times": "×", "laquo": "«", "raquo": "»", "deg": "°", "yen": "¥",
    ]

    static func decodeEntities(_ value: String) -> String {
        guard value.contains("&") else { return value }
        let chars = Array(value)
        let n = chars.count
        var out = String()
        out.reserveCapacity(n)
        var i = 0
        while i < n {
            guard chars[i] == "&" else {
                out.append(chars[i])
                i += 1
                continue
            }
            var end = i + 1
            var length = 0
            while end < n && length < 12 && chars[end] != ";" && chars[end] != "&" && !chars[end].isWhitespace {
                end += 1
                length += 1
            }
            guard end < n, chars[end] == ";", length > 0 else {
                out.append(chars[i])
                i += 1
                continue
            }
            let body = String(chars[(i + 1)..<end])
            var decoded: String?
            if body.hasPrefix("#") {
                let digits = String(body.dropFirst())
                let value: UInt32?
                if digits.hasPrefix("x") || digits.hasPrefix("X") {
                    value = UInt32(digits.dropFirst(), radix: 16)
                } else {
                    value = UInt32(digits, radix: 10)
                }
                if let value, let scalar = Unicode.Scalar(value) { decoded = String(Character(scalar)) }
            } else {
                decoded = namedEntities[body.lowercased()]
            }
            if let decoded {
                out.append(decoded)
                i = end + 1
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }
}
