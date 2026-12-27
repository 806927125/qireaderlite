import Foundation

// ⭐⭐⭐ 广告模式学习 · 纯逻辑（build 1044 · 2026-12-27「全做」清单 P3 第 7 项）⭐⭐⭐
//
// 一句话：同一本书的多章正文里，**一行话每章都出现** ⇒ 大概率是广告 / 导航语
//   （「请记住本书首发域名」「本章未完，点击下一页继续阅读」「天才一秒记住本站地址」…）
//   ⇒ 学出来存起来 ⇒ 阅读时整行删掉
//
// 口径：
//   · 一行「出现在 ≥ N 章」（默认 3）+ 长度 ≥ 6 才算候选（「1」「。」这种太短的不算）
//   · 同一章里重复出现只算 1 章（去重）
//   · 学出来按「出现章数 → 行长」排，最多 40 条
//   · 清理：整行等于 / 包含模式 ⇒ 删掉整行（段落里的正文不受影响）
//
// 纯 Foundation ⇒ 沙盒能真编真测

enum AdPatternLearner {
    static let defaultMinChapters = 3
    static let defaultMinLength = 6
    static let maxPatterns = 40

    struct Candidate: Hashable {
        let line: String
        let chapters: Int
    }

    /// 归一化：去首尾空白 + 连续空白（含全角空格）压成一个
    static func normalizeLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{3000}" }).joined(separator: " ")
    }

    /// 学：把每章按行拆开，统计「出现在几章」
    static func learn(chapters: [String], minChapters: Int = defaultMinChapters,
                      minLength: Int = defaultMinLength, limit: Int = maxPatterns) -> [Candidate] {
        let need = max(2, minChapters)
        let minLen = max(1, minLength)
        var docCount: [String: Int] = [:]
        for text in chapters {
            var seen = Set<String>()
            for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
                let line = normalizeLine(String(raw))
                guard line.count >= minLen, !seen.contains(line) else { continue }
                seen.insert(line)
            }
            for line in seen { docCount[line, default: 0] += 1 }
        }
        let rows = docCount.filter { $0.value >= need }
            .map { Candidate(line: $0.key, chapters: $0.value) }
            .sorted { ($0.chapters, $0.line.count) > ($1.chapters, $1.line.count) }
        return Array(rows.prefix(max(1, limit)))
    }

    /// 清：整行等于 / 包含模式的行删掉；没模式 ⇒ 原样返回
    static func strip(_ text: String, patterns: [String]) -> String {
        let pats = patterns.map { normalizeLine($0) }.filter { !$0.isEmpty }
        guard !pats.isEmpty else { return text }
        var kept: [String] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = normalizeLine(String(raw))
            let hit = !line.isEmpty && pats.contains { line == $0 || line.contains($0) }
            if !hit { kept.append(String(raw)) }
        }
        return kept.joined(separator: "\n")
    }

    /// 合并去重（新学的排后面），封顶
    static func merge(_ existing: [String], _ learned: [String], limit: Int = maxPatterns) -> [String] {
        var out: [String] = []
        for l in existing + learned {
            let n = normalizeLine(l)
            guard !n.isEmpty, !out.contains(n) else { continue }
            out.append(n)
        }
        return out.count > limit ? Array(out.prefix(limit)) : out
    }

    /// 转义正则元字符（把一行原文变成能塞进正则的字面量）
    static func escapeRegex(_ line: String) -> String {
        var out = ""
        for ch in line {
            if "\\.^$|?*+()[]{}".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// 生成能写进书源 `ruleContent.replaceRegex` 的净化规则：**整行命中 ⇒ 删掉整行**
    static func cleaningRule(patterns: [String]) -> String {
        let parts = patterns.map { escapeRegex(normalizeLine($0)) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return "" }
        return "##(?:^|\\n)(?:" + parts.joined(separator: "|") + ")(?=\\n|$)##"
    }

    /// 落盘（一个来源 / 一本书一份 JSON 数组）
    static func encode(_ patterns: [String]) -> Data {
        (try? JSONEncoder().encode(patterns)) ?? Data()
    }

    static func decode(_ data: Data) -> [String] {
        (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    static func key(_ owner: String) -> String { "adPatterns." + owner }
}

/// 学出来的广告行存哪儿（UserDefaults，按 owner = bookSourceUrl 一份）
enum AdPatternStore {
    static func patterns(for owner: String, defaults: UserDefaults = .standard) -> [String] {
        guard !owner.isEmpty, let data = defaults.data(forKey: AdPatternLearner.key(owner)) else { return [] }
        return AdPatternLearner.decode(data)
    }

    static func save(_ patterns: [String], for owner: String, defaults: UserDefaults = .standard) {
        guard !owner.isEmpty else { return }
        defaults.set(AdPatternLearner.encode(patterns), forKey: AdPatternLearner.key(owner))
    }

    static func removeAll(for owner: String, defaults: UserDefaults = .standard) {
        guard !owner.isEmpty else { return }
        defaults.removeObject(forKey: AdPatternLearner.key(owner))
    }

    static func has(_ pattern: String, for owner: String, defaults: UserDefaults = .standard) -> Bool {
        patterns(for: owner, defaults: defaults).contains(pattern)
    }
}
