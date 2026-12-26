import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **批注本**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 划线批注由阅读器（vendor AnnotationStore）写进 UserDefaults `reader.annotations`
//     ⇒ 结构 = [书 bookUrl: [ReaderAnnotation]]（JSON）
//     ⇒ 这里用**同形结构**读同一份数据（宿主只做：看 / 删 / 改想法 / 导出 Markdown，不渲染高亮）
//   · ⚠️ 字段名必须和 vendor ReaderAnnotation 一模一样（id/chapter/offset/length/text/note/createdAt）
//   · 纯 Foundation ⇒ 沙盒 swiftc 真编真跑（见 test/reader-notes-test.swift）
// =============================================================================

/// 与 vendor `ReaderAnnotation` 同形的批注条目（只读同一份 JSON）
struct ReaderNote: Codable, Identifiable, Equatable {
    var id: UUID
    /// 整表章下标（含卷）
    var chapter: Int
    /// 章内稳定偏移
    var offset: Int
    var length: Int
    var text: String
    var note: String = ""
    var createdAt: Date = Date()
}

enum ReaderNotesStore {
    static let key = "reader.annotations"

    static func loadAll() -> [String: [ReaderNote]] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let all = try? JSONDecoder().decode([String: [ReaderNote]].self, from: data) else { return [:] }
        return all
    }

    static func persist(_ all: [String: [ReaderNote]]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// 一本书的批注：按章、再按章内偏移升序
    static func marks(bookUrl: String) -> [ReaderNote] {
        (loadAll()[bookUrl] ?? []).sorted { a, b in
            a.chapter != b.chapter ? a.chapter < b.chapter : a.offset < b.offset
        }
    }

    static func remove(bookUrl: String, id: UUID) {
        var all = loadAll()
        all[bookUrl]?.removeAll { $0.id == id }
        if all[bookUrl]?.isEmpty == true { all.removeValue(forKey: bookUrl) }
        persist(all)
    }

    static func updateNote(bookUrl: String, id: UUID, note: String) {
        var all = loadAll()
        guard let i = all[bookUrl]?.firstIndex(where: { $0.id == id }) else { return }
        all[bookUrl]?[i].note = note
        persist(all)
    }

    static func clear(bookUrl: String) {
        var all = loadAll()
        all.removeValue(forKey: bookUrl)
        persist(all)
    }

    /// 导出 Markdown（按章分组；章节名没传就写「第 N 章」）
    static func exportMarkdown(book: String, chapterTitles: [String], marks: [ReaderNote]) -> String {
        let title = book.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = "# 《" + (title.isEmpty ? "未命名" : title) + "》批注"
        let sorted = marks.sorted { a, b in
            a.chapter != b.chapter ? a.chapter < b.chapter : a.offset < b.offset
        }
        var current = Int.min
        for m in sorted {
            // ⚠️ 空摘录的条先跳过，再写章标题（否则会留下一个没内容的章标题）⭐⭐⭐
            let excerpt = m.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            guard !excerpt.isEmpty else { continue }
            if m.chapter != current {
                current = m.chapter
                let t = chapterTitles.indices.contains(m.chapter) ? chapterTitles[m.chapter] : ""
                let head = t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "第 \(m.chapter + 1) 章" : t
                out += "\n\n## " + head
            }
            out += "\n\n> " + excerpt
            let note = m.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                out += "\n想法：" + note.replacingOccurrences(of: "\n", with: " ")
            }
        }
        return out + "\n"
    }
}
