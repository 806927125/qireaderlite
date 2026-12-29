import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐ 阅读器内换源（build 1036）⭐⭐⭐
//
// 链路：阅读器「更多 → 换源」⇒ vendor 的 ChangeSourceSheet 走 `ReaderAIAction.changeSource` 钩子
//   ⇒ 这里给宿主自己的 `SourceSwitchSheet`（一键换源，2026-12-16 那套）
//   ⇒ 换源成功：① 书架条目原地换书 + 进度对齐（跟详情页 applySourceSwitch 同一套）
//                ② 新书转成柴阅模型（章号换算走整表下标）⇒ 回调 vendor 的 onChanged
//                    ⇒ vendor 提交旧位置、关旧会话、app.openReader(新书) ⇒ 宿主 onChange 接住重新开
//
// ⚠️ 命名纪律：本文件 import ChaiyueReader ⇒ 柴阅的 Book 也进了命名空间
//   ⇒ 宿主模型一律写 QiBook / QiChapter（见 ChaiyueReaderAdapter）；柴阅的书写 LegadoEngineHost.BookModel
// ⚠️ 下标口径：currentChapter 是 **整表下标**（vendor 的 app.readerPage.chapter）；书架进度是 **正章节下标**
//   ⇒ 两边都过 ChaiyueReaderAdapter.chapters 的换算表，不许混
struct ReaderChangeSourceSheet: View {
    /// vendor 给的当前书（柴阅模型）
    let sourceBook: LegadoEngineHost.BookModel
    /// 阅读器现在停在第几章（**整表下标**）
    let currentChapter: Int
    /// 换完回调（vendor 的 ReaderChrome 里那个）
    let onChanged: (LegadoEngineHost.BookModel) -> Void

    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var library: LibraryStore

    @State private var book: QiBook
    @State private var chapters: [QiChapter] = []
    @State private var ready = false

    init(sourceBook: LegadoEngineHost.BookModel, currentChapter: Int,
         onChanged: @escaping (LegadoEngineHost.BookModel) -> Void) {
        self.sourceBook = sourceBook
        self.currentChapter = currentChapter
        self.onChanged = onChanged
        _book = State(initialValue: ChaiyueReaderAdapter.qiBook(sourceBook))
    }

    var body: some View {
        Group {
            if ready {
                SourceSwitchSheet(book: book, chapters: chapters) { newBook, newChapters, plainIndex, bookType in
                    apply(newBook: newBook, chapters: newChapters, plainIndex: plainIndex, bookType: bookType)
                }
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在读当前目录…")
                        .font(.footnote)
                        .foregroundStyle(Theme.sub)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await prepare() }
    }

    /// 先拿当前目录（换源面板要旧章名对比，进度才迁得准）+ 把「读到哪一章」同步进书架
    private func prepare() async {
        guard !ready else { return }
        let source = sources.source(id: book.origin)
        if let source {
            do {
                let res = try await SourceService.shared.tocDetailed(
                    source: source,
                    tocUrl: book.tocUrl.isEmpty ? book.cleanBookUrl : book.tocUrl,
                    bookUrl: book.cleanBookUrl, book: book)
                chapters = res.chapters
            } catch {
                // 目录拿不到也能换（SourceSwitchSheet 本来就允许空表）
                chapters = []
            }
        }
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: book.cleanBookUrl)
        if let plain = converted.plainIndexes.firstIndex(of: currentChapter), library.contains(book) {
            library.update(book.id) { $0.lastChapterIndex = plain }
        }
        ready = true
    }

    /// 换源成功：书架原地换书 + 进度对齐 ⇒ 新书转成柴阅模型交给 vendor 重开阅读器
    private func apply(newBook: QiBook, chapters newChapters: [QiChapter], plainIndex: Int, bookType: Int?) {
        let oldId = book.id
        let plainCount = newChapters.filter { !$0.isVolume }.count
        if library.contains(book) {
            library.update(oldId) { item in
                item.book = newBook
                item.lastChapterIndex = plainIndex
                item.readChapters = [:]
                item.readPages = nil   // ⭐ build 1061：换源 ⇒ 旧源的网页页码也不能跟过来
                item.knownChapterCount = plainCount
                item.seenChapterCount = plainCount
            }
        }
        let converted = ChaiyueReaderAdapter.chapters(newChapters, bookUrl: newBook.cleanBookUrl)
        let whole = converted.plainIndexes.indices.contains(plainIndex) ? converted.plainIndexes[plainIndex] : plainIndex
        let source = sources.source(id: newBook.origin)
        var next = ChaiyueReaderAdapter.book(
            newBook,
            sourceName: newBook.sourceName.isEmpty ? (source?.name ?? "") : newBook.sourceName,
            chapterIndex: whole,
            sourceType: source?.bookSourceType ?? 0,
            contentType: bookType ?? 0)
        next.totalChapterNum = plainCount
        if newChapters.indices.contains(whole) { next.durChapterTitle = newChapters[whole].title }
        onChanged(next)
    }
}
