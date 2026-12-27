import Foundation

// ⭐⭐⭐ 从阅读 / Legado 备份迁移（build 1046 · 2026-12-27「全做」清单 P4 第 1 项）⭐⭐⭐
//
// 吃阅读（Legado）备份 JSON（整库：{ bookSource, bookshelf, bookmark, readRecord … }
//   或单文件：只有书源数组 / 只有书架数组）
// ⇒ 产出：书源原始 JSON 数组 + 书架（书名/作者/书号/源/读到的章号）
//
// 纯 Foundation（只做解析，不碰磁盘）⇒ 沙盒能真编真测
// 导入动作（写进轻阅的源仓 / 书架）在 Features/Settings/MigrationSheet.swift

struct MigratedBook: Hashable {
    let name: String
    let author: String
    let bookUrl: String
    let origin: String
    let chapterTitle: String
    let chapterIndex: Int
}

struct MigrationPlan: Hashable {
    let sourcesJSON: [[String: Any]]
    let shelf: [MigratedBook]
    let bookmarkCount: Int
    let readRecordCount: Int

    static func == (a: MigrationPlan, b: MigrationPlan) -> Bool {
        a.shelf == b.shelf && a.bookmarkCount == b.bookmarkCount && a.readRecordCount == b.readRecordCount
            && a.sourcesJSON.count == b.sourcesJSON.count
    }
    func hash(into hasher: inout Hasher) { hasher.combine(shelf); hasher.combine(sourcesJSON.count) }
}

enum MigrationImport {
    /// 解析备份（认三种形状：整库对象 / 书源数组 / 书架数组）
    static func parse(_ data: Data) -> MigrationPlan? {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        var sources: [[String: Any]] = []
        var shelf: [MigratedBook] = []
        var bookmarks = 0
        var records = 0

        if let arr = root as? [[String: Any]] {
            for d in arr {
                if d["bookSourceUrl"] != nil {
                    sources.append(d)
                } else if let b = book(d) {
                    shelf.append(b)
                }
            }
        } else if let dict = root as? [String: Any] {
            for key in ["bookSource", "bookSources", "sources"] {
                collectSources(dict[key], into: &sources)
            }
            if let bs = dict["bookshelf"] as? [[String: Any]] {
                shelf += bs.compactMap(book)
            }
            bookmarks = (dict["bookmark"] as? [Any])?.count ?? 0
            records = (dict["readRecord"] as? [Any])?.count ?? 0
        }
        guard !sources.isEmpty || !shelf.isEmpty else { return nil }
        return MigrationPlan(sourcesJSON: sources, shelf: shelf, bookmarkCount: bookmarks, readRecordCount: records)
    }

    private static func collectSources(_ v: Any?, into out: inout [[String: Any]]) {
        if let a = v as? [[String: Any]] {
            out += a.filter { $0["bookSourceUrl"] != nil }
        } else if let d = v as? [String: Any], d["bookSourceUrl"] != nil {
            out.append(d)
        }
    }

    /// 一本书（阅读的字段：name / author / bookUrl / origin / durChapterIndex / durChapterTitle）
    static func book(_ d: [String: Any]) -> MigratedBook? {
        let name = (d["name"] as? String) ?? ""
        let url = (d["bookUrl"] as? String) ?? ""
        guard !name.isEmpty, !url.isEmpty else { return nil }
        var idx = 0
        for key in ["durChapterIndex", "chapterIndex", "lastChapterIndex"] {
            if let n = d[key] as? NSNumber { idx = n.intValue; break }
            if let s = d[key] as? String, let n = Int(s) { idx = n; break }
        }
        let title = (d["durChapterTitle"] as? String) ?? (d["lastChapterTitle"] as? String) ?? ""
        return MigratedBook(name: name, author: (d["author"] as? String) ?? "", bookUrl: url,
                            origin: (d["origin"] as? String) ?? (d["bookSourceUrl"] as? String) ?? "",
                            chapterTitle: title, chapterIndex: max(0, idx))
    }

    static func summary(sources: Int, shelf: Int) -> String {
        "迁移完成：书源 \(sources) 个 · 书架 \(shelf) 本（进度按章号带过来）"
    }
}
