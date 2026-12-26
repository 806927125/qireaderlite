import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **离线镜像快照**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 把一本书**已经缓存好的正文**打成一个 JSON 镜像（格式头 + 版本 + 章节表）⇒ 导出分享 / 备份
//   · 导入时按当前目录对齐：先认 index+title，再认标题（对不上的跳过）
//   · 纯 Foundation ⇒ 沙盒 swiftc 真编真跑（见 test/mirror-tone-test.swift）
// =============================================================================

struct OfflineMirrorChapter: Codable, Equatable {
    var title: String
    /// 整表下标（含卷）—— 导出时这本书的目录口径
    var index: Int
    var text: String
}

struct OfflineMirror: Codable, Equatable {
    var format: String = OfflineMirrorCodec.formatName
    var version: Int = OfflineMirrorCodec.currentVersion
    var bookUrl: String
    var bookName: String
    var createdAt: Double
    var chapters: [OfflineMirrorChapter]
}

enum OfflineMirrorCodec {
    static let formatName = "qireaderlite-offline-mirror"
    static let currentVersion = 1

    /// 组一份镜像：去掉空正文、按整表下标排序
    static func make(bookUrl: String, bookName: String,
                     chapters: [(title: String, index: Int, text: String)],
                     createdAt: Double = Date().timeIntervalSince1970) -> OfflineMirror {
        let rows: [OfflineMirrorChapter] = chapters
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.index < $1.index }
            .map { OfflineMirrorChapter(title: $0.title, index: $0.index, text: $0.text) }
        return OfflineMirror(bookUrl: bookUrl, bookName: bookName, createdAt: createdAt, chapters: rows)
    }

    /// 编码（键序固定 ⇒ 同一份镜像字节稳定，方便对拍/去重）
    static func encode(_ mirror: OfflineMirror) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try? enc.encode(mirror)
    }

    /// 解码 + 格式校验（格式头 / 版本 / 至少要有一章）
    static func decode(_ data: Data) -> OfflineMirror? {
        guard let m = try? JSONDecoder().decode(OfflineMirror.self, from: data) else { return nil }
        guard m.format == formatName, m.version == currentVersion else { return nil }
        guard !m.chapters.isEmpty else { return nil }
        return m
    }

    /// 把镜像章节对到**当前目录**的整表下标：
    ///   · 先看 index 对不对得上（同 index 且标题一样）
    ///   · 否则按标题找（第一次出现）
    ///   · 都对不上 ⇒ 跳过（换源/改名过的章）
    static func match(mirror: [OfflineMirrorChapter],
                      current: [(index: Int, title: String)]) -> [(wholeIndex: Int, title: String, text: String)] {
        var titleByIdx: [Int: String] = [:]
        var idxByTitle: [String: Int] = [:]
        for c in current {
            titleByIdx[c.index] = c.title
            if idxByTitle[c.title] == nil { idxByTitle[c.title] = c.index }
        }
        var out: [(wholeIndex: Int, title: String, text: String)] = []
        var used = Set<Int>()
        for m in mirror {
            var target: Int?
            if let t = titleByIdx[m.index], t == m.title {
                target = m.index
            } else if let t = idxByTitle[m.title] {
                target = t
            }
            guard let idx = target, !used.contains(idx) else { continue }
            used.insert(idx)
            out.append((idx, m.title, m.text))
        }
        return out
    }
}
