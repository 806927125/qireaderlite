import Foundation

// ⭐⭐ 汉字注音（拼音）—— 两条渲染路的共同唯一来源（build 1033）⭐⭐
//
// 为什么要它：阅读器有**两条排版路**（柴阅的）：
//   ① 原生分页（默认主题：宣纸/晴窗/星夜/烛灯/纸张/素白/…）→ ChaiyueReaderKit 的 ChapterLayout
//   ② 网页主题（.chaiyuetheme 里的 web 模式）→ WebReaderDocument 的 HTML
// 注音两条路都得会画 ⇒ 把「哪些字要注音、注什么」抽成一份纯函数：
//   · 原生：`ranges(_:)` ⇒ (UTF-16 区间, 读音) ⇒ kit 在字的上方画小字
//   · 网页：`webHTML(_:)` ⇒ `<span class="qr-py" data-py="hàn">汉</span>`
//
// ⚠️ 网页主题为什么用 **span + data-py**（不用 <ruby>）：
//   <ruby> 的 <rt> 拼音**会进文字内容**（Range.toString / textContent 都算它）
//   ⇒ 稳定偏移、划词、复制、朗读高亮全要改（一个算错就串行）⭐
//   ⇒ span 的拼音走 CSS `::before { content: attr(data-py) }`（**生成内容不进 textContent**）
//   ⇒ 偏移/划词/复制**一个字都不受影响** ⭐⭐⭐

enum PinyinRuby {
    /// 要注音的字：CJK 统一汉字基本区（U+4E00–U+9FFF）+ 「〇」
    static func isAnnotatable(_ char: Character) -> Bool {
        if char == "〇" { return true }
        guard char.unicodeScalars.count == 1, let scalar = char.unicodeScalars.first else { return false }
        return scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
    }

    /// 原生排版用：要注音的 (UTF-16 区间, 读音)；区间跟 attributed string 的下标对齐
    static func ranges(_ text: String) -> [(NSRange, String)] {
        ranges(text) { PinyinTable.reading(for: $0) }
    }

    static func ranges(_ text: String, reading: (Character) -> String?) -> [(NSRange, String)] {
        var out: [(NSRange, String)] = []
        var offset = 0
        for ch in text {
            let width = ch.utf16.count
            if isAnnotatable(ch), let r = reading(ch) {
                out.append((NSRange(location: offset, length: width), r))
            }
            offset += width
        }
        return out
    }

    /// 网页主题用：带 data-py 的 HTML 片段（**不含**拼音文字本身，拼音由 CSS 画）
    static func webHTML(_ text: String) -> String {
        webHTML(text) { PinyinTable.reading(for: $0) }
    }

    static func webHTML(_ text: String, reading: (Character) -> String?) -> String {
        var out = ""
        out.reserveCapacity(text.count * 2)
        for ch in text {
            if isAnnotatable(ch), let r = reading(ch), !r.isEmpty {
                out += "<span class=\"qr-py\" data-py=\"" + escapeHTML(r) + "\">" + escapeHTML(String(ch)) + "</span>"
            } else {
                out += escapeHTML(String(ch))
            }
        }
        return out
    }

    /// 跟柴阅阅读器同口径的 HTML 转义
    static func escapeHTML(_ text: String) -> String {
        var out = ""
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }
}
