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
}
