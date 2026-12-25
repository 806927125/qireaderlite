import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **正则生成器**（2026-12-25 用户：「正则生成器」）⭐⭐⭐⭐⭐
//
//   · 给一段样本 + 要匹配/删除的片段 ⇒ 生成候选正则 + Legado 净化规则 `##pattern##replacement##`
//   · 当场预览替换效果与命中次数（不合法正则直接报错）
//   · 纯 Foundation（Linux 沙盒也能真编真跑 ⇒ 门禁能真验）
// =============================================================================
enum RegexTool {
    /// 转义成字面量（`\` `^` `$` `.` `|` `?` `*` `+` `(` `)` `[` `]` `{` `}`）
    static func escapeLiteral(_ s: String) -> String {
        let meta = Set("\\^$.|?*+()[]{}")
        var out = ""
        for ch in s {
            if meta.contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// 根据「要匹配的片段」生成候选正则
    ///   · 片段里任意空白 → `\\s+`（原文换行/多空格都能匹配）
    ///   · 其它字符按字面量转义
    static func suggestPattern(from sample: String, target: String) -> String? {
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let parts = t.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !parts.isEmpty else { return nil }
        return parts.map(escapeLiteral).joined(separator: "\\s+")
    }

    /// 拼成 Legado 净化规则：`##pattern##replacement##`
    static func buildReplaceRule(pattern: String, replacement: String) -> String {
        "##\(pattern)##\(replacement)##"
    }

    /// 预览：返回（替换后文本，命中次数，错误）
    static func preview(sample: String, pattern: String, replacement: String) -> (output: String, count: Int, error: String?) {
        guard !pattern.isEmpty else { return (sample, 0, "正则是空的") }
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else {
            return (sample, 0, "正则不合法")
        }
        let ns = sample as NSString
        let range = NSRange(location: 0, length: ns.length)
        let count = re.numberOfMatches(in: sample, options: [], range: range)
        let out = re.stringByReplacingMatches(in: sample, options: [], range: range, withTemplate: replacement)
        return (out, count, nil)
    }
}
