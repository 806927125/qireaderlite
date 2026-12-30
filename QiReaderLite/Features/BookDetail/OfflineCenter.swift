import Foundation
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **整本离线下载 + 缓存管理**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 用引擎自带的 `CacheDownloadManager`（多本排队 / 并发 4 / 已缓存跳过 / 失败重试 2 次 / 暂停继续）
//     ⇒ 这里只做三件事：
//       ① 按书取源 → BookContentService（下载用的 service）
//       ② 把**整理后的目录**写进章节缓存（否则引擎按原始目录下载 ⇒ 与阅读器的章号/标题口径对不上）
//       ③ 统计已缓存章数 / 缓存占用 / 清理
//
//   ⚠️ 正文下载走柴阅 `BookContentService.content(for:...)` ⇒ 和阅读器读的是**同一份缓存、同一种排版**
//      （formatKeepImg / 插图地址 / 段评脚本全一致）
//   ⚠️ 命名纪律：本文件 import ChaiyueReader ⇒ 宿主模型一律 `QiBook` / `QiChapter` / `QiBookSource` ⭐⭐⭐

@MainActor
final class OfflineCenter {
    static let shared = OfflineCenter()

    /// 柴阅的章节缓存仓库（与 ChaiyueHostLibrary.chapterStore 同一个目录）
    let chapterStore: ChapterStore
    /// 引擎的整本缓存队列
    let manager: CacheDownloadManager

    /// 引擎书（bookUrl）→ 已转换的书源
    /// ⚠️ 用普通 class 盒子（不是 self 捕获）：makeService 闭包在 init 里就要交出去 ⭐⭐⭐
    private final class SourceBox { var converted: [String: LegadoEngineHost.Source] = [:] }
    private let box: SourceBox

    init() {
        let store = ChapterStore(root: AppPaths.chaiyueDir.appendingPathComponent("Chapters", isDirectory: true))
        let box = SourceBox()
        self.chapterStore = store
        self.box = box
        manager = CacheDownloadManager(store: store) { (engineBook: LegadoEngineHost.BookModel) -> BookContentService in
            BookContentService(source: box.converted[engineBook.bookUrl],
                               environment: ChaiyueRuntime.environment,
                               store: store, localBooks: nil, images: nil)
        }
    }

    /// 正在跑 / 排队的任务数
    var activeCount: Int {
        manager.tasks.filter { $0.state == .waiting || $0.state == .downloading }.count
    }

    /// 整本离线下载入队：先把整理后的目录写进章节缓存（章号/标题/合并章都和阅读器一致）
    /// - Returns: false = 这本书不需要缓存（本地书直接读文件）
    @discardableResult
    func enqueue(book: QiBook, chapters: [QiChapter], source: QiBookSource?) -> Bool {
        let engineBook = ChaiyueReaderAdapter.book(book, sourceName: source?.name ?? book.sourceName,
                                                   sourceType: source?.bookSourceType ?? 0)
        if let source, let converted = ChaiyueReaderAdapter.source(source) {
            box.converted[engineBook.bookUrl] = converted
        }
        let convertedChapters = ChaiyueReaderAdapter.chapters(chapters, bookUrl: engineBook.bookUrl)
        if !convertedChapters.all.isEmpty {
            chapterStore.saveChapters(convertedChapters.all, bookUrl: engineBook.bookUrl)
        }
        return manager.enqueue(engineBook)
    }

    /// 已缓存章数 / 正文章数（按传入目录口径；格式版本过期的旧缓存不算已缓存）
    func cachedStats(chapters: [QiChapter], bookUrl: String) -> (cached: Int, total: Int) {
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl)
        var total = 0
        var cached = 0
        for (i, c) in chapters.enumerated() where !c.isVolume {
            total += 1
            if chapterStore.content(bookUrl: bookUrl, chapter: converted.all[i]) != nil { cached += 1 }
        }
        return (cached, total)
    }

    /// 一本书的缓存占用（字节）
    func bookCacheSize(bookUrl: String) -> Int64 {
        let dir = chapterStore.directory(for: bookUrl)
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    /// 全部书的缓存占用（字节）
    var totalCacheSize: Int64 { chapterStore.totalSize() }

    /// 清理一本书的缓存（顺带把下载任务停掉）
    func clearBookCache(bookUrl: String) {
        manager.remove(bookUrl)
        chapterStore.clear(bookUrl: bookUrl)
    }

    /// 清空全部缓存（所有下载任务先移除）
    func clearAllCache() {
        for t in manager.tasks { manager.remove(t.bookUrl) }
        chapterStore.clearAll()
    }

    // MARK: - 离线开书兜底（build 1073 · 用户：「缓存好的书籍，没有网络的情况下会跳转到详情页提示详情页目录获取失败」）

    /// 盘上的目录缓存（`chapters.json`）⇒ 宿主目录表；nil = 这本书没缓存过目录
    func cachedChapters(bookUrl: String) -> [QiChapter]? {
        guard !bookUrl.isEmpty, let cached = chapterStore.loadChapters(bookUrl: bookUrl), !cached.isEmpty else { return nil }
        let host = ChaiyueReaderAdapter.qiChapters(cached)
        return host.isEmpty ? nil : host
    }

    /// 整本都已缓存好（每一章正文都在盘上）⇒ 没网也能从头看到尾，开书不用联网
    func isFullyCached(bookUrl: String, chapters: [QiChapter]) -> Bool {
        let stats = cachedStats(chapters: chapters, bookUrl: bookUrl)
        return stats.total > 0 && stats.cached >= stats.total
    }

    /// 目录脚本写的书级形态（缓存里存着 bookType）⇒ 没联网也能分流漫画 / 视频
    func cachedBookType(bookUrl: String) -> Int {
        chapterStore.bookType(bookUrl: bookUrl) ?? 0
    }

    // MARK: - 离线镜像快照（2026-12-26「全做」P2）

    /// 导出这本书的离线镜像（已缓存的章 → JSON 文件）；nil = 一章都还没缓存
    func exportMirror(book: QiBook, chapters: [QiChapter]) -> URL? {
        let bookUrl = book.cleanBookUrl
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl)
        var rows: [(title: String, index: Int, text: String)] = []
        for (i, c) in chapters.enumerated() where !c.isVolume {
            if let text = chapterStore.content(bookUrl: bookUrl, chapter: converted.all[i]) {
                rows.append((c.title, i, text))
            }
        }
        guard !rows.isEmpty else { return nil }
        let mirror = OfflineMirrorCodec.make(bookUrl: bookUrl, bookName: book.name, chapters: rows)
        guard let data = OfflineMirrorCodec.encode(mirror) else { return nil }
        let dir = AppPaths.documents.appendingPathComponent("OfflineMirrors", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = book.name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let file = dir.appendingPathComponent((safe.isEmpty ? "book" : safe) + "-离线镜像.json")
        do {
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// 导入离线镜像：解码 → 按当前目录对齐 → 写回章节缓存
    /// - Returns: nil = 文件不是离线镜像；否则（导入章数, 跳过章数）
    func importMirror(data: Data, book: QiBook, chapters: [QiChapter]) -> (imported: Int, skipped: Int)? {
        guard let mirror = OfflineMirrorCodec.decode(data) else { return nil }
        let bookUrl = book.cleanBookUrl
        let current: [(index: Int, title: String)] = chapters.enumerated()
            .filter { !$0.element.isVolume }
            .map { (index: $0.offset, title: $0.element.title) }
        let matched = OfflineMirrorCodec.match(mirror: mirror.chapters, current: current)
        var imported = 0
        for m in matched {
            let c = chapters[m.wholeIndex]
            var hc = QiChapter(url: c.url, title: c.title, index: m.wholeIndex)
            hc.isVolume = false
            let engine = ChaiyueReaderAdapter.chapter(hc, index: m.wholeIndex, bookUrl: bookUrl)
            chapterStore.saveContent(m.text, bookUrl: bookUrl, chapter: engine)
            imported += 1
        }
        return (imported, mirror.chapters.count - imported)
    }
}
