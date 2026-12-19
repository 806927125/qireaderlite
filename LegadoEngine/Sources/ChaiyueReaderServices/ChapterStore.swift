import Foundation
import ChaiyueModels

/// 目录与正文的磁盘缓存：每本书一个目录（bookUrl 的 MD5），目录存 `chapters.json`，
/// 正文按 Legado 的命名习惯存为 `{index:05d}-{md5(title) 前 16 位}.txt`
public final class ChapterStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public func directory(for bookUrl: String) -> URL {
        root.appendingPathComponent(Hashing.md5(bookUrl), isDirectory: true)
    }

    public static func fileName(for chapter: BookChapter) -> String {
        String(format: "%05d-", chapter.index) + Hashing.md5(chapter.title).prefix(16) + ".txt"
    }

    // MARK: - 目录

    public func loadChapters(bookUrl: String) -> [BookChapter]? {
        let url = directory(for: bookUrl).appendingPathComponent("chapters.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([BookChapter].self, from: data)
    }

    public func saveChapters(_ chapters: [BookChapter], bookUrl: String) {
        let dir = directory(for: bookUrl)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(chapters) else { return }
        try? data.write(to: dir.appendingPathComponent("chapters.json"), options: .atomic)
    }

    /// 目录脚本写入的 `book.type`（听书、漫画、短剧），随目录缓存，目录走缓存时据此还原
    public func bookType(bookUrl: String) -> Int? {
        let url = directory(for: bookUrl).appendingPathComponent("type")
        return (try? String(contentsOf: url, encoding: .utf8)).flatMap { Int($0) }
    }

    public func saveBookType(_ type: Int, bookUrl: String) {
        let dir = directory(for: bookUrl)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? String(type).write(to: dir.appendingPathComponent("type"), atomically: true, encoding: .utf8)
    }

    // MARK: - 漫画图片比例

    /// 已量到的图片高宽比（`"{章号}#{图号}": 比例`），重开书本时版面不用退回 4:3 占位
    public func loadAspects(bookUrl: String) -> [String: Double] {
        let url = directory(for: bookUrl).appendingPathComponent("aspects.json")
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Double].self, from: data)) ?? [:]
    }

    public func saveAspects(_ aspects: [String: Double], bookUrl: String) {
        let dir = directory(for: bookUrl)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(aspects) else { return }
        try? data.write(to: dir.appendingPathComponent("aspects.json"), options: .atomic)
    }

    // MARK: - 正文

    /// ⭐⭐⭐ **【改造·段评引擎联动】正文缓存的排版格式版本**（2026-12-17 用户：「还是不显示，是书源还是 app 问题」）⭐⭐⭐
    ///   缓存存的是 **formatKeepImg 之后**的正文。build912 修了「formatKeepImg 丢 onClick/onPress」，
    ///   但**旧 build 缓存的章节里点按脚本已被剥掉** ⇒ 重读缓存永远拿不到脚本 ⇒ 「还是不显示」。
    ///   ⇒ 给缓存加格式版本戳：版本不符（含旧缓存无戳）⇒ 视为过期 ⇒ 重新抓取一次（用修好的排版）⇒ 之后正常走缓存 ⭐⭐⭐
    ///   ⚠️ 以后凡改 formatKeepImg/正文排版语义，就 bump 这个版本 ⇒ 旧缓存自动失效 ⭐⭐⭐
    ///   build928：bump 到 "3" ⇒ 强制重抓一次，让三点诊断探针（jsOutputTag/formattedTag）拿到新鲜抓取而非旧缓存 ⭐⭐⭐
    public static let contentFormatVersion = "3"

    private func formatStampURL(for bookUrl: String, chapter: BookChapter) -> URL {
        directory(for: bookUrl).appendingPathComponent(Self.fileName(for: chapter) + ".fmt")
    }

    public func content(bookUrl: String, chapter: BookChapter) -> String? {
        // 格式版本不符（旧缓存无戳）⇒ 过期 ⇒ 让上层重抓（否则旧缓存里被剥掉的点按脚本永远回不来）
        let stamp = (try? String(contentsOf: formatStampURL(for: bookUrl, chapter: chapter), encoding: .utf8)) ?? ""
        guard stamp == Self.contentFormatVersion else { return nil }
        let url = directory(for: bookUrl).appendingPathComponent(Self.fileName(for: chapter))
        return try? String(contentsOf: url, encoding: .utf8)
    }

    public func saveContent(_ content: String, bookUrl: String, chapter: BookChapter) {
        let dir = directory(for: bookUrl)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data(content.utf8).write(to: dir.appendingPathComponent(Self.fileName(for: chapter)), options: .atomic)
        try? Self.contentFormatVersion.write(to: formatStampURL(for: bookUrl, chapter: chapter), atomically: true, encoding: .utf8)
    }

    public func removeContent(bookUrl: String, chapter: BookChapter) {
        try? FileManager.default.removeItem(at: directory(for: bookUrl).appendingPathComponent(Self.fileName(for: chapter)))
        try? FileManager.default.removeItem(at: formatStampURL(for: bookUrl, chapter: chapter))
    }

    public func hasContent(bookUrl: String, chapter: BookChapter) -> Bool {
        FileManager.default.fileExists(atPath: directory(for: bookUrl).appendingPathComponent(Self.fileName(for: chapter)).path)
    }

    /// 已缓存的正文文件名集合，配合 `fileName(for:)` 判断章节是否已缓存
    public func cachedFileNames(bookUrl: String) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory(for: bookUrl).path)) ?? []
        return Set(names.filter { $0.hasSuffix(".txt") })
    }

    // MARK: - 清理

    public func clear(bookUrl: String) {
        try? FileManager.default.removeItem(at: directory(for: bookUrl))
    }

    public func clearAll() {
        let fm = FileManager.default
        for item in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: item)
        }
    }

    public func totalSize() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
