import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **书摘分享卡片的文本规整**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 划词菜单「书摘卡片」⇒ 宿主弹卡片面板（QuoteCardSheet）⇒ 渲染成图片分享
//   · 这里只做**纯逻辑**（沙盒 swiftc 真编真跑）：规整空白 / 超长截断 / 纯文字版书摘
//   · 卡片里展示：原文摘录 + 《书名》 + 章节 + 落款「轻阅 Lite · 书摘」
// =============================================================================

enum QuoteCardFormatter {
    /// 卡片上最多展示多少字（超了截断加 …）
    static let maxChars = 220

    /// 书摘正文规整：换行 / 制表 / 连续空格 ⇒ 单个空格，去首尾空白
    static func normalized(_ raw: String) -> String {
        var out = ""
        var lastWasSpace = true   // 开头先当真 ⇒ 前导空白不进结果
        for ch in raw {
            if ch.isWhitespace {
                if !lastWasSpace {
                    out.append(" ")
                    lastWasSpace = true
                }
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 规整 + 超长截断（截到 limit 字 + 「…」）
    static func clipped(_ raw: String, limit: Int = maxChars) -> String {
        let s = normalized(raw)
        let cap = max(1, limit)
        guard s.count > cap else { return s }
        return String(s.prefix(cap)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// 纯文字版书摘（复制 / 文字分享用）：
    ///   「摘录」
    ///   ——《书名》 · 章节
    ///   （轻阅 Lite · 书摘）
    static func shareText(text: String, book: String, chapter: String) -> String {
        let q = clipped(text)
        let b = normalized(book)
        let c = normalized(chapter)
        var head = "——《" + (b.isEmpty ? "未命名" : b) + "》"
        if !c.isEmpty { head += " · " + c }
        return "「" + q + "」\n" + head + "\n（轻阅 Lite · 书摘）"
    }
}
