import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **AI 整本问答（阅读助手）· 核心逻辑**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 「整本问答」不可能把整本书发给 AI（贵 + 超长）⇒ 走 **关键词检索（RAG-lite）**：
//       ① 从问题里抽关键词：中文按 2 字滑窗（跳过停用字），英文/数字按整词（小写）
//       ② 在**已缓存的章节**里数命中 ⇒ 命中多的章排前面
//       ③ 把命中前后的片段（±40 字、合并重叠）拼成上下文，总长 ≤ budget（默认 8000 字）
//       ④ 组装提示词：先 system（只按片段答、没找到就说没找到、不编造），首轮带上下文，
//          后续轮只追加 user/assistant（多轮对话带上下文只发一次）
//   · 纯 Foundation ⇒ 沙盒 swiftc 真编真跑（见 test/book-qa-test.swift）
// =============================================================================

enum BookQA {
    /// 一次发给 AI 的正文片段上限（字）
    static let contextBudget = 8000
    /// 多轮对话最多保留多少条消息（含 system）
    static let maxHistory = 10
    /// 单次提问最多多少字
    static let maxQuestion = 300

    /// 停用字（出现这些字的 2 字组合不当关键词：问句里的虚词/指代词）
    static let stopChars: Set<Character> = Set("的了呢吧啊吗是在有和与及或但我你他她它这那哪什么怎如何请说个们一不没把被给让对从到以为于之其此所者得地着过要会能就都也还又再才只很更最太")

    private static func isCJK(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return v >= 0x4E00 && v <= 0x9FFF
    }

    /// 从问题里抽关键词（去重、保序）
    static func keywords(_ question: String) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        func add(_ s: String) {
            guard !s.isEmpty, !seen.contains(s) else { return }
            seen.insert(s)
            out.append(s)
        }
        var ascii = ""
        var cjk = ""
        func flushASCII() {
            let w = ascii.lowercased()
            if w.count >= 2 { add(w) }
            ascii = ""
        }
        func flushCJK() {
            let chars = Array(cjk)
            if chars.count == 1 {
                if !stopChars.contains(chars[0]) { add(String(chars[0])) }
            } else if chars.count >= 2 {
                for i in 0..<(chars.count - 1) {
                    let a = chars[i], b = chars[i + 1]
                    if stopChars.contains(a) || stopChars.contains(b) { continue }
                    add(String([a, b]))
                }
            }
            cjk = ""
        }
        for ch in question {
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                flushCJK()
                ascii.append(ch)
            } else if isCJK(ch) {
                flushASCII()
                cjk.append(ch)
            } else {
                flushASCII()
                flushCJK()
            }
        }
        flushASCII()
        flushCJK()
        return out
    }

    /// 从已缓存章节里挑出与问题相关的片段
    /// - Returns: (上下文文本, 用到的正文章节下标)
    static func pickContext(chapters: [(index: Int, title: String, text: String)],
                            question: String,
                            budget: Int = contextBudget) -> (context: String, chapterIndexes: [Int]) {
        let kws = keywords(question)
        if kws.isEmpty { return fallback(chapters, budget: budget) }
        let ctx = 40
        var scored: [(index: Int, score: Int, chapter: (index: Int, title: String, text: String), ranges: [NSRange])] = []
        for c in chapters {
            let ns = c.text as NSString
            var score = 0
            var ranges: [NSRange] = []
            for kw in kws {
                if c.title.range(of: kw, options: [.caseInsensitive]) != nil { score += 3 }
                var cursor = 0
                var hits = 0
                while cursor < ns.length, hits < 6 {
                    let r = ns.range(of: kw, options: [.caseInsensitive], range: NSRange(location: cursor, length: ns.length - cursor))
                    if r.location == NSNotFound || r.length == 0 { break }
                    score += 1
                    hits += 1
                    ranges.append(r)
                    cursor = r.location + r.length
                }
            }
            if score > 0 { scored.append((c.index, score, c, ranges)) }
        }
        guard !scored.isEmpty else { return ("", []) }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }

        var parts: [String] = []
        var used = 0
        var picked: [Int] = []
        for item in scored {
            let head = "【第 \(item.index + 1) 章 · \(item.chapter.title)】"
            if used + head.count > budget { break }
            let ns = item.chapter.text as NSString
            // 命中区间 ±ctx，合并重叠
            var merged: [NSRange] = []
            for r in item.ranges.sorted(by: { $0.location < $1.location }) {
                let start = max(0, r.location - ctx)
                let end = min(ns.length, r.location + r.length + ctx)
                let span = NSRange(location: start, length: end - start)
                if let last = merged.last, span.location <= last.location + last.length {
                    let e = max(last.location + last.length, span.location + span.length)
                    merged[merged.count - 1] = NSRange(location: last.location, length: e - last.location)
                } else {
                    merged.append(span)
                }
            }
            var body = ""
            if merged.isEmpty {
                // 只有标题命中 ⇒ 给这一章开头 300 字
                let n = min(ns.length, 300)
                if n > 0 { body = clean(ns.substring(with: NSRange(location: 0, length: n))) }
            } else {
                body = merged.map { clean(ns.substring(with: $0)) }.joined(separator: " … ")
            }
            guard !body.isEmpty else { continue }
            var block = head + "\n" + body
            let room = budget - used
            if block.count > room {
                block = String(block.prefix(max(0, room)))
                parts.append(block)
                picked.append(item.index)
                break
            }
            parts.append(block)
            used += block.count + 2
            picked.append(item.index)
        }
        return (parts.joined(separator: "\n\n"), picked)
    }

    /// 没有关键词（例如「这本书讲了什么」）⇒ 拿开头几章凑上下文
    private static func fallback(_ chapters: [(index: Int, title: String, text: String)],
                                 budget: Int) -> (context: String, chapterIndexes: [Int]) {
        let sorted = chapters.sorted { $0.index < $1.index }
        var parts: [String] = []
        var used = 0
        var picked: [Int] = []
        for c in sorted {
            let head = "【第 \(c.index + 1) 章 · \(c.title)】"
            guard used + head.count + 60 < budget else { break }
            let room = budget - used - head.count - 1
            let body = clean(String(c.text.prefix(max(0, min(room, 600)))))
            guard !body.isEmpty else { continue }
            let block = head + "\n" + body
            parts.append(block)
            used += block.count + 2
            picked.append(c.index)
        }
        return (parts.joined(separator: "\n\n"), picked)
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 首轮消息：system + （上下文 + 问题）
    static func firstMessages(book: String, author: String, context: String, question: String) -> [[String: String]] {
        var sys = "你是《\(book)》的中文阅读助手。只能根据下面【正文片段】回答问题；片段里没有的内容就直说没找到，不要编造。回答用简体中文，简洁直接，不超过 200 字。"
        let a = author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { sys += "作者：\(a)。" }
        let ctx = context.isEmpty
            ? "（没有找到与问题相关的正文片段：这本书可能还没缓存章节，或已缓存内容里没有相关段落）"
            : String(context.prefix(contextBudget))
        let q = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxQuestion))
        let user = "【正文片段】\n\(ctx)\n\n【问题】\n\(q)"
        return [
            ["role": "system", "content": sys],
            ["role": "user", "content": user],
        ]
    }

    /// 后续轮：把问题追加到已有对话后面（过长就裁掉中间，保留 system + 最近的几轮）
    static func nextMessages(history: [[String: String]], question: String) -> [[String: String]] {
        var out = history
        let q = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxQuestion))
        out.append(["role": "user", "content": q])
        guard out.count > maxHistory else { return out }
        let sys = out.prefix(1)
        var tail = Array(out.suffix(maxHistory - 1))
        // 裁完开头可能是 assistant ⇒ 一直丢到 user 开头（对话轮次完整）
        while tail.count > 1, tail.first?["role"] != "user" { tail.removeFirst() }
        return Array(sys) + tail
    }
}
