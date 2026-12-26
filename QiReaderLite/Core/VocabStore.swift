import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **生词本**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 阅读器划词菜单「加入生词本」→ 宿主 `VocabStore.add(word:book:chapter:)`
//   · 词条规整：空白压单空格；太长（划了一整段）只取前面 24 字当词条
//   · 同词去重（英文不区分大小写）：已存在 ⇒ 更新时间并挪到最前
//   · 上限 500 条（超了丢最旧）；计数写到 `vocab.count`（设置页行尾小字用 @AppStorage 盯）
//   · 纯 Foundation（UserDefaults + JSON）⇒ 沙盒 swiftc 真编真跑
// =============================================================================

struct VocabItem: Codable, Equatable {
    var word: String
    var book: String
    var chapter: String
    var time: Double
}

enum VocabStore {
    static let limit = 500
    static let itemsKey = "vocab.items.v1"
    static let countKey = "vocab.count"
    static let maxWordLength = 24

    /// 词条规整：空白压单空格、去首尾；超长只取前 `maxLen` 字
    static func normalize(_ raw: String, maxLen: Int = maxWordLength) -> String {
        var out = ""
        var lastSpace = true
        for ch in raw {
            if ch.isWhitespace {
                if !lastSpace { out.append(" "); lastSpace = true }
            } else {
                out.append(ch)
                lastSpace = false
            }
        }
        let s = out.trimmingCharacters(in: .whitespacesAndNewlines)
        let cap = max(1, maxLen)
        return s.count > cap ? String(s.prefix(cap)) : s
    }

    /// 全部词条（新 → 旧）
    static func load() -> [VocabItem] {
        guard let data = UserDefaults.standard.data(forKey: itemsKey),
              let list = try? JSONDecoder().decode([VocabItem].self, from: data) else { return [] }
        return list
    }

    private static func persist(_ list: [VocabItem]) {
        var items = list
        if items.count > limit { items = Array(items.prefix(limit)) }
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: itemsKey)
        }
        UserDefaults.standard.set(items.count, forKey: countKey)
    }

    private static func sameWord(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive]) == .orderedSame
    }

    /// 加一条（已存在 ⇒ 更新时间并挪到最前）；词条为空 ⇒ false
    @discardableResult
    static func add(word: String, book: String = "", chapter: String = "", time: Double = Date().timeIntervalSince1970) -> Bool {
        let w = normalize(word)
        guard !w.isEmpty else { return false }
        var list = load()
        list.removeAll { sameWord($0.word, w) }
        list.insert(VocabItem(word: w, book: book.trimmingCharacters(in: .whitespacesAndNewlines),
                              chapter: chapter.trimmingCharacters(in: .whitespacesAndNewlines), time: time), at: 0)
        persist(list)
        return true
    }

    static func contains(_ word: String) -> Bool {
        let w = normalize(word)
        guard !w.isEmpty else { return false }
        return load().contains { sameWord($0.word, w) }
    }

    static func remove(word: String) {
        let w = normalize(word)
        var list = load()
        list.removeAll { sameWord($0.word, w) }
        persist(list)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: itemsKey)
        UserDefaults.standard.set(0, forKey: countKey)
    }

    /// 导出全部词条（一行一条）：词条 ——《书名》 · 章节
    static func exportText() -> String {
        load().map { it in
            var s = it.word
            var tail: [String] = []
            if !it.book.isEmpty { tail.append("《" + it.book + "》") }
            if !it.chapter.isEmpty { tail.append(it.chapter) }
            if !tail.isEmpty { s += " ——" + tail.joined(separator: " · ") }
            return s
        }.joined(separator: "\n")
    }
}
