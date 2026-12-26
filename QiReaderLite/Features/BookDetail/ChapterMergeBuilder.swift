import Foundation
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **合并章的正文构建**（2026-12-26「全做」P1 · 章节整理）⭐⭐⭐⭐⭐
//
//   合并章没有自己的 url 可以喂给书源规则 ⇒ 正文必须由宿主先把成员章节**逐章抓下来**
//   ⇒ 按顺序拼成一份 ⇒ 写进柴阅的章节缓存（文件名 = 该章在整张表里的 index + 标题 md5）
//   ⇒ 阅读器打开这一章时 `BookContentService` 直接命中缓存 ⇒ 不再联网
//
//   ⚠️ 必须走柴阅的 `BookContentService`（不是宿主 `SourceService`）：
//      正文的排版（formatKeepImg / 插图地址 / 段评脚本）都在引擎里做
//      ⇒ 走同一条链才不会和普通章排版不一致 ⭐⭐⭐
//
//   ⚠️ 命名纪律：本文件 import ChaiyueReader ⇒ 宿主模型一律写 `QiBook` / `QiChapter` / `QiBookSource` ⭐⭐⭐

@MainActor
enum ChapterMergeBuilder {
    /// 柴阅的章节缓存仓库（与 ChaiyueHostLibrary.chapterStore **同一个目录**）
    static func chapterStore() -> ChapterStore {
        ChapterStore(root: AppPaths.chaiyueDir.appendingPathComponent("Chapters", isDirectory: true))
    }

    /// 这本书里有没有合并章
    static func hasMerged(_ chapters: [QiChapter]) -> Bool {
        chapters.contains { ChapterLayoutOps.isMerged($0) }
    }

    /// 还没写进缓存正文的合并章（整表下标）
    static func pendingMerged(_ chapters: [QiChapter], bookUrl: String) -> [Int] {
        let store = chapterStore()
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl)
        var out: [Int] = []
        for (i, c) in chapters.enumerated() where ChapterLayoutOps.isMerged(c) {
            if store.content(bookUrl: bookUrl, chapter: converted.all[i]) == nil { out.append(i) }
        }
        return out
    }

    /// 把还没缓存的合并章正文补齐：成员逐章抓 → 拼接 → 写缓存
    /// - Returns: (补齐的章数, 没抓成功的章节标题)
    @discardableResult
    static func materialize(chapters: [QiChapter], book: QiBook, source: QiBookSource?) async -> (built: Int, failed: [String]) {
        guard let source, let engineSource = ChaiyueReaderAdapter.source(source) else { return (0, []) }
        let bookUrl = book.cleanBookUrl
        let store = chapterStore()
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl)
        let pending = chapters.indices.filter { i in
            ChapterLayoutOps.isMerged(chapters[i]) && store.content(bookUrl: bookUrl, chapter: converted.all[i]) == nil
        }
        guard !pending.isEmpty else { return (0, []) }
        let engineBook = ChaiyueReaderAdapter.book(book, sourceName: source.name, sourceType: source.bookSourceType)
        let service = BookContentService(source: engineSource,
                                         environment: ChaiyueRuntime.environment,
                                         store: store, localBooks: nil, images: nil)
        var built = 0
        var failed: [String] = []
        for i in pending {
            let members = ChapterLayoutOps.decodeMembers(chapters[i].url)
            guard members.count >= 2 else { continue }
            var parts: [String] = []
            var ok = true
            for (j, m) in members.enumerated() {
                // ⚠️ 成员章的 index 用 900000+ 的合成值：别和真章节的缓存文件撞名
                //    （缓存文件名 = %05d-index + md5(title)；真章节的 index 都在几千以内）
                var mc = QiChapter(url: m.url, title: m.title, index: 900_000 + j)
                mc.isVolume = false
                let member = ChaiyueReaderAdapter.chapter(mc, index: 900_000 + j, bookUrl: bookUrl)
                let next: LegadoEngineHost.ChapterModel?
                if j + 1 < members.count {
                    let nm = members[j + 1]
                    next = ChaiyueReaderAdapter.chapter(QiChapter(url: nm.url, title: nm.title, index: 900_001 + j),
                                                        index: 900_001 + j, bookUrl: bookUrl)
                } else if i + 1 < converted.all.count {
                    next = converted.all[i + 1]
                } else {
                    next = nil
                }
                do {
                    let text = try await service.content(for: engineBook, chapter: member, nextChapter: next, refresh: false)
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { parts.append(t) }
                } catch {
                    ok = false
                    break
                }
            }
            if ok, !parts.isEmpty {
                store.saveContent(parts.joined(separator: "\n\n"), bookUrl: bookUrl, chapter: converted.all[i])
                built += 1
            } else {
                failed.append(chapters[i].title)
            }
        }
        return (built, failed)
    }
}
