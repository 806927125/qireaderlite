import Foundation

// ⭐⭐⭐ 离线词典（build 1045 · 2026-12-27「全做」清单 P2 余项）⭐⭐⭐
//
// 资源：`QiReaderLite/Resources/OfflineDict.txt`（每行 `词\t拼音\t释义`）
//   · 字：16141 条（拼音 + 释义不超 60 字）
//   · 常用词：20000 条（按词频从高到低挑，释义不超 50 字）
//   数据来自 pwxcoo/chinese-xinhua（MIT）+ fxsjy/jieba 词频表（MIT）
//
// 能力：精确查 / 前缀搜（短的词在前）/ 单字读音
// 纯 Foundation ⇒ 沙盒能真编真测

struct OfflineDictEntry: Hashable {
    let word: String
    let pinyin: String
    let explanation: String
}

enum OfflineDict {
    static let maxSuggestions = 30
    static let fieldSeparator: Character = "\t"

    /// 解析文本（每行 `词\t拼音\t释义`；拼音可以为空）
    static func parse(_ text: String) -> [OfflineDictEntry] {
        var out: [OfflineDictEntry] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(raw)
            if line.isEmpty { continue }
            let parts = line.split(separator: fieldSeparator, maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard let word = parts.first, !word.isEmpty else { continue }
            let pinyin = parts.count > 1 ? parts[1] : ""
            let explanation = parts.count > 2 ? parts[2] : ""
            guard !explanation.isEmpty else { continue }
            out.append(OfflineDictEntry(word: word, pinyin: pinyin, explanation: explanation))
        }
        return out
    }

    static func decode(_ data: Data) -> [OfflineDictEntry] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return parse(text)
    }

    static func loadBundled() -> Data? {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "OfflineDict", withExtension: "txt") else { return nil }
        return try? Data(contentsOf: url)
    }

    /// 全表（懒加载；资源不在 ⇒ 空表，不崩）
    static let table: [String: OfflineDictEntry] = {
        let list = decode(loadBundled() ?? Data())
        return Dictionary(list.map { ($0.word, $0) }, uniquingKeysWith: { first, second in
            second.explanation.count > first.explanation.count ? second : first
        })
    }()

    static var count: Int { table.count }

    static func entry(for word: String) -> OfflineDictEntry? {
        table[word.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    /// 单字读音（词条里带的拼音）
    static func pinyin(for word: String) -> String? {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let e = table[w], !e.pinyin.isEmpty else { return nil }
        return e.pinyin
    }

    /// 前缀搜（给定表，纯函数）：短的词在前，同长度按字序
    static func search(_ keyword: String, in entries: [OfflineDictEntry], limit: Int = maxSuggestions) -> [OfflineDictEntry] {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let hits = entries.filter { $0.word.hasPrefix(q) }
        return Array(hits.sorted { ($0.word.count, $0.word) < ($1.word.count, $1.word) }.prefix(max(1, limit)))
    }

    /// 先精确、再前缀（给定表，纯函数）
    static func lookup(_ keyword: String, in entries: [OfflineDictEntry], limit: Int = maxSuggestions) -> (exact: OfflineDictEntry?, others: [OfflineDictEntry]) {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return (nil, []) }
        let exact = entries.first { $0.word == q }
        let others = search(q, in: entries, limit: limit).filter { $0.word != q }
        return (exact, others)
    }

    // MARK: - 走全表（UI 用）

    static func search(_ keyword: String, limit: Int = maxSuggestions) -> [OfflineDictEntry] {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let hits = table.values.filter { $0.word.hasPrefix(q) }
        return Array(hits.sorted { ($0.word.count, $0.word) < ($1.word.count, $1.word) }.prefix(max(1, limit)))
    }

    static func lookup(_ keyword: String, limit: Int = maxSuggestions) -> (exact: OfflineDictEntry?, others: [OfflineDictEntry]) {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return (nil, []) }
        let exact = table[q]
        let others = search(q, limit: limit).filter { $0.word != q }
        return (exact, others)
    }
}
