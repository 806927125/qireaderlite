import SwiftUI
import LegadoEngine

// ⭐⭐⭐⭐⭐ **书架直开正文的启动器**（2026-12-16 用户：「书架上的书进出都会经过详情页，之前让你改还是经过详情页」）⭐⭐⭐⭐⭐
//
// ⚠️ 上一版（autoOpen 跳板）为什么不行：
//   详情页 push 出来当跳板 ⇒ 阅读器 fullScreenCover 是**透明底**盖在详情页上
//   ⇒ 开书/合书动画期间**详情页一直露在底下** ⇒ 进出都「经过详情页」⭐⭐⭐
//
// 本版：**书架原地开书**，一个页面都不 push：
//   点书 ⇒ 书架上盖一个小 HUD（正在打开…可取消）⇒ 目录到手 ⇒ fullScreenCover 直接开阅读器
//   ⇒ 透明底下面是**书架本身** ⇒ 合书动画把封面飞回书架卡片原位 ⇒ 关掉就是书架 ⭐⭐⭐
//   失败（书源没了/目录空/超时）⇒ Toast 说原因 + 退回详情页（错误要看得见、能诊断）⭐⭐⭐
//
// ⚠️ 命名纪律：本文件只 import LegadoEngine（不 import ChaiyueReader）⇒ Book/Chapter 是宿主自己的 ⭐⭐⭐

/// ⭐⭐⭐ **封面位置盒**：记录封面在窗口里的位置（开书动画的起点）。
///   **故意不是 @Published / @State**：滚动时帧帧写 frame 也不触发任何视图重算 ⇒ 滚动零开销 ⭐⭐⭐
final class CoverFrameBox {
    var frame: CGRect?
}

@MainActor
final class ShelfReaderLauncher: ObservableObject {
    /// 目录到手、可以开书了（fullScreenCover(item:) 的驱动）
    struct Ready: Identifiable {
        let id: String
        let book: Book
        let chapters: [Chapter]
        let start: Chapter
        let isComic: Bool
        /// ⭐⭐⭐ 视频源（2026-12-21）：宿主侧判定（柴阅那一份真相 + **书源类型 4**）⇒ 开宿主自建的播放页
        var isVideo: Bool = false
        /// 开书动画起点（被点那张封面的窗口位置）
        let origin: CGRect?
    }

    /// 正在取目录的书名（nil = 没在开书）⇒ 书架上的小 HUD
    @Published var openingName: String?
    /// 开书（nil = 阅读器没开）
    @Published var ready: Ready?
    /// 开书失败 ⇒ 退回详情页让用户看错误/诊断
    @Published var fallbackBook: Book?

    private var work: Task<Void, Never>?
    private var boxes: [String: CoverFrameBox] = [:]

    /// 每个入口（cabin-/rail-/lib-/priv- + bookId）一个封面位置盒
    func frameBox(for key: String) -> CoverFrameBox {
        if let b = boxes[key] { return b }
        let b = CoverFrameBox()
        boxes[key] = b
        return b
    }

    /// 点书 ⇒ 取目录 ⇒ 开书。key 用来找封面位置（开书动画从那张封面原位开始）
    func open(_ book: Book, key: String, sources: SourceStore, library: LibraryStore) {
        guard openingName == nil, ready == nil else { return }
        // ⭐ 青少年模式（2026-12-26「全做」P2）：今日读满上限 ⇒ 直接拦（不发请求、不开书）
        if let why = TeenMode.blockReason(seconds: ReadingTimeLedger.load(), on: Date()) {
            Toast.show(why)
            return
        }
        openingName = book.name
        let origin = boxes[key]?.frame
        work = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.openingName = nil; self.work = nil }
            // ⭐⭐⭐ 本地书（2026-12-16 本地导入 TXT/EPUB）：不查书源、不联网 ⇒ 直接解析文件取目录 ⭐⭐⭐
            //   失败只 Toast（本地书没有详情页可退 ⇒ 不走 fallbackBook）⭐⭐⭐
            if book.origin == "loc_book" {
                do {
                    let chapters = try LocalBooksBridge.hostChapters(for: book)
                    if Task.isCancelled { return }
                    guard let first = chapters.first else {
                        Toast.show("这本本地书解析不出目录")
                        return
                    }
                    let last = library.item(for: book.id)?.lastChapterIndex ?? 0
                    let start = (last > 0 && last < chapters.count) ? chapters[last] : first
                    self.ready = Ready(id: book.id, book: book, chapters: chapters,
                                       start: start, isComic: false, origin: origin)
                } catch {
                    if Task.isCancelled { return }
                    Toast.show("打开本地书失败：\(error.localizedDescription)")
                }
                return
            }
            guard let source = sources.source(id: book.origin) else {
                self.fail(book, "找不到这本书对应的书源了（可能导入时覆盖过）")
                return
            }
            // ⭐⭐⭐ build 1073：**整本缓存好的书 ⇒ 直接用缓存目录开书**（没网/飞行模式也不联网取目录，不跳详情页）
            //   · 目录缓存 = `ChapterStore.loadChapters`（整本离线下载 / 读过的书都有）
            //   · 只有「每章正文全在盘上」才走这条快路 ⇒ 在线时还能省一次取目录
            if let cached = OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl),
               OfflineCenter.shared.isFullyCached(bookUrl: book.cleanBookUrl, chapters: cached) {
                await self.openFromCache(cached, book: book, source: source, origin: origin, library: library)
                return
            }
            do {
                let res = try await Self.withTimeout(seconds: 60) {
                    try await SourceService.shared.tocDetailed(
                        source: source,
                        tocUrl: book.tocUrl.isEmpty ? book.cleanBookUrl : book.tocUrl,
                        bookUrl: book.cleanBookUrl, book: book)
                }
                if Task.isCancelled { return }
                // ⭐⭐⭐ **章节整理**（2026-12-26「全做」P1）：有整理记录 ⇒ 用整理后的目录
                //   ⚠️ 必须在这里也套一次：柴阅章节缓存是按传入的章表重写的 ⇒ 传原始目录会把整理覆盖掉 ⭐⭐⭐
                let savedLayout = ChapterLayoutStore.load(bookId: book.id)
                let layoutChapters = ChapterLayoutStore.apply(saved: savedLayout, to: res.chapters)
                if ChapterMergeBuilder.hasMerged(layoutChapters) {
                    // 合并章正文：缺的补上（不挡太久；失败也不拦开书，阅读时会报）
                    _ = await ChapterMergeBuilder.materialize(chapters: layoutChapters, book: book, source: source)
                }
                let plain = layoutChapters.filter { !$0.isVolume }
                guard let first = plain.first else {
                    self.fail(book, "目录是空的（站方可能没收录这本书）")
                    return
                }
                // ⭐⭐⭐ 追更徽章清零（与详情页同一套口径：目录到手 = 看到了最新总数）
                //   ⚠️ 用**原始目录**的章数（追更检查拿的是原始目录 ⇒ 两边口径要对上，否则减出假的新章）⭐⭐⭐
                ShelfUpdateCenter.shared.markSeen(bookId: book.id,
                                                  plainCount: res.chapters.filter { !$0.isVolume }.count)
                // ⭐⭐⭐ 接着上次读的章（正章下标；没有记录就从第一章开始）⭐⭐⭐
                let last = library.item(for: book.id)?.lastChapterIndex ?? 0
                let start = (last > 0 && last < plain.count) ? plain[last] : first
                // ⭐⭐⭐ 漫画分流：只用柴阅那一份真相（mediaKind），与详情页同一套 ⭐⭐⭐
                let model = ChaiyueReaderAdapter.book(
                    book, sourceName: source.name,
                    sourceType: source.bookSourceType, contentType: res.bookType ?? 0)
                let isComic = model.mediaKind(sourceType: source.bookSourceType) == .comic
                // ⭐⭐⭐ 视频分流（2026-12-21）：宿主侧判定（**书源类型 4 也算视频**）
                //   ⇒ 黄果这类 `bookSourceType = 4` 的源不再落文字阅读器（英文网页）⇒ 走宿主播放页 ⭐⭐⭐
                let isVideo = ChaiyueReaderAdapter.isVideo(book, sourceType: source.bookSourceType,
                                                            contentType: res.bookType ?? 0)
                self.ready = Ready(id: book.id, book: book, chapters: layoutChapters,
                                   start: start, isComic: isComic, isVideo: isVideo, origin: origin)
            } catch {
                if Task.isCancelled { return }
                // ⭐⭐⭐ build 1073：没网/取目录失败 ⇒ 盘上有目录缓存就用它开书（绝不退回详情页报「目录加载失败」）
                if let cached = OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl) {
                    Toast.show("没网：已用缓存的目录打开《\(book.name)》")
                    await self.openFromCache(cached, book: book, source: source, origin: origin, library: library)
                    return
                }
                self.fail(book, "打开失败：\(error.localizedDescription)")
            }
        }
    }

    /// ⭐⭐⭐ build 1073：**缓存目录开书**（离线兜底）
    ///   目录整理 / 合并章 / 续读章 / 形态分流 与正常开书同一套口径，只是目录来自盘上缓存、不联网。
    private func openFromCache(_ raw: [Chapter], book: Book, source: BookSource,
                               origin: CGRect?, library: LibraryStore) async {
        let savedLayout = ChapterLayoutStore.load(bookId: book.id)
        let layoutChapters = ChapterLayoutStore.apply(saved: savedLayout, to: raw)
        if ChapterMergeBuilder.hasMerged(layoutChapters) {
            _ = await ChapterMergeBuilder.materialize(chapters: layoutChapters, book: book, source: source)
        }
        let plain = layoutChapters.filter { !$0.isVolume }
        guard let first = plain.first else {
            self.fail(book, "缓存里的目录是空的（联网后重新拉一次目录）")
            return
        }
        let last = library.item(for: book.id)?.lastChapterIndex ?? 0
        let start = (last > 0 && last < plain.count) ? plain[last] : first
        let contentType = OfflineCenter.shared.cachedBookType(bookUrl: book.cleanBookUrl)
        let model = ChaiyueReaderAdapter.book(
            book, sourceName: source.name,
            sourceType: source.bookSourceType, contentType: contentType)
        let isComic = model.mediaKind(sourceType: source.bookSourceType) == .comic
        let isVideo = ChaiyueReaderAdapter.isVideo(book, sourceType: source.bookSourceType, contentType: contentType)
        self.ready = Ready(id: book.id, book: book, chapters: layoutChapters,
                           start: start, isComic: isComic, isVideo: isVideo, origin: origin)
    }

    /// HUD 上的「取消」：停掉取目录，留在书架
    func cancel() {
        work?.cancel()
        work = nil
        openingName = nil
    }

    private func fail(_ book: Book, _ reason: String) {
        Toast.show(reason)
        fallbackBook = book
    }

    /// UI 级超时（op 兜底 360 秒，不能让 HUD 一直转；与详情页/换源同一套做法）
    private nonisolated static func withTimeout<T>(seconds: Double,
                                                 _ work: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw CancellationError()
            }
            guard let first = try await group.next() else { throw CancellationError() }
            group.cancelAll()
            return first
        }
    }
}

// MARK: - 书架直开的公共视图件（书架 / 私密书架共用）

extension View {
    /// ⭐⭐⭐ **阅读器直接盖在本页上**（透明底 ⇒ 合书动画把封面飞回本页卡片原位）⭐⭐⭐
    ///   + 失败退回详情页（错误要看得见、能诊断）+ 取目录期间的小 HUD（可取消）⭐⭐⭐
    func shelfDirectReader(_ launcher: ShelfReaderLauncher) -> some View {
        self
            .fullScreenCover(item: Binding(
                get: { launcher.ready },
                set: { launcher.ready = $0 })) { r in
                Group {
                    if r.isVideo {
                        SourceVideoScreen(book: r.book, chapters: r.chapters,
                                          start: r.start, origin: r.origin)
                    } else if r.isComic {
                        ChaiyueComicScreen(book: r.book, chapters: r.chapters,
                                           start: r.start, origin: r.origin)
                    } else {
                        ChaiyueReaderScreen(book: r.book, chapters: r.chapters,
                                            start: r.start, origin: r.origin)
                    }
                }
                .presentationBackground(.clear)
            }
            .navigationDestination(item: Binding(
                get: { launcher.fallbackBook },
                set: { launcher.fallbackBook = $0 })) { b in
                BookDetailView(book: b)
            }
            .overlay {
                if let name = launcher.openingName {
                    ZStack {
                        Color.black.opacity(0.25)
                            .ignoresSafeArea()
                            .onTapGesture { launcher.cancel() }
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在打开《\(name)》…")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Button("取消") { launcher.cancel() }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.sub)
                        }
                        .padding(24)
                        .frame(maxWidth: 280)
                        .glassCard(cornerRadius: 16, strong: true)
                    }
                }
            }
    }
}