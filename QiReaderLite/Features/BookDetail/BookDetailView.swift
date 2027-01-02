import SwiftUI
// ⭐⭐⭐ 漫画分流要用柴阅的 `Book.mediaKind(sourceType:)` ⇒ 需要 `LegadoEngineHost` 别名 ⭐⭐⭐
//   ⚠️ `LegadoEngine` 模块**没有** `@_exported` ⇒ 不会把柴阅的 `Book`/`Chapter` 带进宿主命名空间 ⇒ 不撞名 ⭐⭐⭐
import LegadoEngine

struct BookDetailView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var sources: SourceStore

    @State private var book: Book
    /// ⭐⭐⭐⭐⭐ **站方【目录脚本】写的书级形态**（2026-11-26 · 漫画 B 路）⭐⭐⭐⭐⭐
    ///   聚合站方在目录脚本里按设备写 `book.type`（iOS `2`=图片）⇒ **这是漫画判定的正规渠道**⭐⭐⭐
    ///   ⚠️ 必须是独立 `@State`（不能只改 `book.raw`）⇒ SwiftUI 只在 `@State` 变化时重算 body
    ///   ⇒ 否则「目录回来了、但按钮还没变成『开始看漫画』」⭐⭐⭐
    @State private var contentType: Int = 0
    @State private var chapters: [Chapter] = []
    @State private var tocDiag: String?
    @State private var tocDiagBusy = false
    @State private var loading = false
    @State private var statusText = ""
    /// 目录在**后台**加载（详情页先出来，目录自己补）—— 用户要求「先出详情页再出目录」
    @State private var tocLoading = false
    @State private var showCatalog = false
    @State private var readerChapter: Chapter?
    /// ⭐⭐⭐⭐⭐ **封面在窗口里的位置**（2026-12-06 用户：「详情页进阅读界面加个转场动画」·「打开书本一样的动画」）⭐⭐⭐⭐⭐
    ///   ⇒ 传给阅读器当开书动画的起点（封面绕左边缘翻开 + 正文页从封面放大到全屏）⭐⭐⭐
    @State private var coverFrame: CGRect?
    /// 简介默认截 6 行，栖阅那个「展开全部」就是干这个的
    @State private var showAllIntro = false
    /// ⭐⭐⭐⭐⭐ **阅读形态的手动选择**（2026-12-03 · 用户「把类型这里改成选择小说或者漫画」）⭐⭐⭐⭐⭐
    ///   · `自动` = 跟站方判定走（柴阅 `mediaKind`）⇒ 默认档，行为与改动前**完全一致** ⭐⭐⭐
    ///   · `小说` / `漫画` = **手动盖过**站方判定 ⇒ 「开始阅读」进对应阅读器 ⭐⭐⭐
    ///   ⚠ **只本次**：是 `@State` ⇒ 退出详情页自动回「自动」（**不落盘**）⭐⭐⭐
    @State private var readMode: ReadModeChoice = .auto
    /// ⭐⭐⭐ **一键换源**（2026-12-16 用户拍板）：候选搜索 + 进度迁移在 SourceSwitchSheet ⭐⭐⭐
    @State private var showSourceSwitch = false
    /// 自动换源（推荐）
    @State private var autoPickSwitch = false
    /// 元数据补全（2026-12-26「全做」P1）
    @State private var showMetadata = false
    /// 章节整理（2026-12-26「全做」P1）：排序 / 合并 / 拆分
    @State private var showChapterTools = false
    /// ⭐⭐⭐ 书源给的**原始目录**（未整理）；chapters = 原始目录 + 整理结果（ChapterLayoutStore）
    @State private var rawChapters: [Chapter] = []
    /// 是否处于「反转顺序」的整理状态（刷新目录时新章插到最前）
    @State private var layoutReversed = false
    /// 打开阅读器前正在补合并章正文
    @State private var preparingRead = false
    /// ⭐ 封面取色主题（2026-12-26「全做」P2）：从封面算的主色（取不到 ⇒ nil ⇒ 退回 Theme.accent）
    @State private var coverTone: Color?
    /// 书内搜索 / 离线下载（2026-12-26「全做」P2）
    @State private var showBookSearch = false
    @State private var showOffline = false
    /// AI 整本问答 / 章节摘要时间线（2026-12-26「全做」P2）
    @State private var showAIAsk = false
    @State private var showSummaries = false
    /// 批注本（2026-12-26「全做」P2）
    @State private var showNotes = false
    /// ⭐ P4（build 1046）：传进度二维码 / 导出 EPUB
    @State private var showProgressQR = false
    @State private var showExportEPUB = false
    /// ⭐ P4（build 1047）：Handoff（正在看这本书）
    @State private var handoff: NSUserActivity?

    init(book: Book) {
        _book = State(initialValue: book)
    }

    private var source: BookSource? { sources.source(id: book.origin) }

    /// ⭐ 封面取色主题（2026-12-26「全做」P2）：主按钮用封面色，取不到就退回主题强调色
    private var actionAccent: Color { coverTone ?? Theme.accent }

    // MARK: - 漫画判定（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐

    /// ⭐⭐⭐ **柴阅的书**（轻阅 → 柴阅的转换）⭐⭐⭐
    /// ⚠️ **必须带书源类型**：形态（文字/漫画/听书/短剧）由**书源类型**决定
    ///   （柴阅 `BookSourceType`：0 文字 / 1 音频 / **2 图片（漫画）** / 3 文件）⭐⭐⭐
    ///   ⇒ 柴阅的 `BookParsers` 里也是 `book.type = source.bookSourceType` ⇒ 宿主必须照做 ⭐⭐⭐
    private var chaiyueBook: LegadoEngineHost.BookModel {
        ChaiyueReaderAdapter.book(book, sourceName: source?.name ?? book.sourceName,
                                  sourceType: source?.bookSourceType ?? 0,
                                  contentType: contentType)
    }

    /// ⭐⭐⭐⭐⭐ **站方自动判定出来的形态**（柴阅那一份真相）⭐⭐⭐
    ///   ⇒ **判定只用柴阅那一份真相**（`Book.mediaKind(sourceType:)`：iOS `type=2` / Legado `type&64`）
    ///   ⇒ 宿主**不再自己判一遍** ⇒ 不会与柴阅的规则漂移 ⭐⭐⭐
    private var detectedIsComic: Bool {
        chaiyueBook.mediaKind(sourceType: source?.bookSourceType) == .comic
    }

    /// ⭐⭐⭐ **视频判定**（2026-12-21 · 视频源播放）
    ///   柴阅 `Book.mediaKind(sourceType:)`：iOS `type = 3` 且不是文件源 ⇒ `.video`
    ///   ⇒ 2026-12-31 起视频也参与 `readMode`（用户：「详情页这里加个视频的选项」⇒ 第四档「视频」）
    private var detectedIsVideo: Bool {
        // ⚠️ 宿主侧判定（2026-12-21）：**书源类型 4（视频源）也算视频** ⇒ 黄果这类源不再落文字阅读器
        ChaiyueReaderAdapter.isVideo(book, sourceType: source?.bookSourceType, contentType: contentType)
    }

    /// ⭐⭐⭐⭐⭐ **生效形态**（手动选择盖过站方判定；只有「自动」才跟站方走）⭐⭐⭐
    ///   ⇒ 2026-12-03：站方没标形态时，用户可以在详情页自己选「小说 / 漫画」⭐⭐⭐
    ///   ⇒ 2026-12-31：加第四档「视频」⇒ 选它就进短剧影视播放页 ⭐⭐⭐
    ///   ⇒ build 1089：加第五档「听书」（用户：「类型这里的听书呢」）⇒ 选它就进听书播放页 ⭐⭐⭐
    private var effectiveForm: ReadForm {
        readMode.effective(detectedVideo: detectedIsVideo, detectedComic: detectedIsComic,
                           detectedAudio: detectedIsAudio)
    }
    private var isComicBook: Bool { effectiveForm == .comic }
    private var isVideoBook: Bool { effectiveForm == .video }

    /// ⭐⭐⭐ build 1084：**听书（音频书源）判定** —— 站方目录脚本写 book.type = 1 / 书源类型 1
    private var detectedIsAudio: Bool {
        ChaiyueReaderAdapter.isAudio(book, sourceType: source?.bookSourceType, contentType: contentType)
    }
    /// 走听书播放页：**手动选「听书」**，或「自动 + 站方判成音频」（build 1089）
    private var isAudioBook: Bool {
        return effectiveForm == .audio
    }

    /// 按钮文案（漫画书写「开始看漫画 / 继续看漫画」⇒ 也取柴阅的 `actionTitle(for:)`；视频写「开始观看」）⭐⭐⭐
    private var comicActionTitle: String {
        if isAudioBook { return "开始收听" }
        if isVideoBook { return "开始观看" }
        guard isComicBook else { return "开始阅读" }
        // ⭐ 手动选「漫画」但站方没标形态 ⇒ 站方那一份判不出「看漫画」⇒ 用固定文案
        let detected = chaiyueBook.mediaKind(sourceType: source?.bookSourceType)
        return detected == .comic ? detected.actionTitle(for: chaiyueBook) : "开始看漫画"
    }
    private var inShelf: Bool { library.contains(book) }

    /// ⭐⭐⭐ **接着上次读的那一章**（没有记录才从第一章开始）⭐⭐⭐
    ///
    /// ⚠️ `LibraryItem.lastChapterIndex` 是**正章节下标**（过滤掉卷的那种）
    ///   ⇒ 这里要拿同一口径的章表来换算 ⭐⭐⭐
    private var resumeChapter: Chapter? {
        let plain = chapters.filter { !$0.isVolume }
        guard !plain.isEmpty else { return nil }
        if let last = library.item(for: book.id)?.lastChapterIndex,
           last > 0, last < plain.count {
            return plain[last]
        }
        return plain.first
    }

    private var detailContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                actionBar
                if !book.kind.isEmpty || !book.lastChapter.isEmpty { meta }
                intro
                // ⭐ build 1080（2026-12-31 用户：「目录能不能移到详情页下面，如图」）：简介下面就是目录卡片
                if !chapters.isEmpty { tocCard }
                // ⚠️ 有问题就**一直**显示，不管目录解析出多少章。
                //    原来只在 chapters.isEmpty 时显示，目录有内容但详情解析失败时反而看不见。
                if !statusText.isEmpty {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // ⚠️ 原来只在 1~2 章时显示诊断按钮，**0 章反而不显示** ——
                //    而 0 章恰恰是最需要诊断的情况（toc() 成功返回但一条没解析出来，
                //    不抛错，页面上什么都看不出来）。
                // ⚠️ 目录在后台加载时，给个明确提示（别让人以为页面是空的）
                if tocLoading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("目录加载中…（详情已出，目录随后补上）")
                            .font(.caption).foregroundStyle(Theme.sub)
                    }
                }
                if chapters.count <= 2 || !statusText.isEmpty {
                    HStack(spacing: 6) {
                        Text(chapters.isEmpty ? "目录一章都没解析出来" : "只解析出 \(chapters.count) 章，多半不对")
                            .font(.caption).foregroundStyle(.orange)
                        Button {
                            guard let src = source else { return }
                            tocDiagBusy = true
                            Task {
                                tocDiag = (try? await SourceService.shared.explainToc(
                                    source: src,
                                    tocUrl: book.tocUrl.isEmpty ? book.cleanBookUrl : book.tocUrl,
                                    bookUrl: book.cleanBookUrl,
                                    book: book)) ?? "诊断跑失败了"
                                tocDiagBusy = false
                            }
                        } label: {
                            Text(tocDiagBusy ? "诊断中…" : "点我诊断")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
                // ⭐⭐⭐ **源失效 ⇒ 自动换源**（2026-12-26「全做」P1）：
                //    目录 0 章 / 详情或目录解析失败 ⇒ 这个源多半挂了 ⇒ 直接给一键（搜完自动挑第一候选换）
                if shouldSuggestSwitch {
                    Button {
                        autoPickSwitch = true
                        showSourceSwitch = true
                    } label: {
                        Label("这个源可能失效了 · 自动换源（推荐）", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundStyle(.white)
                            .background(RoundedRectangle(cornerRadius: 999, style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 30)
            }
            .padding(16)
        }
    }

    /// ⭐⭐⭐ 2026-12-16：书架点书已改为**原地开阅读器**（ShelfReaderLauncher），
    ///   不再经过本页 ⇒ 原来的 autoOpen 跳板/「正在打开」占位整套删除 ⭐⭐⭐
    var body: some View {
        detailContent
        .background {
            PageBackdrop()
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if loading {
                // ⭐ build 1084：统一骨架屏（详情页占位：封面 + 操作条 + 简介）
                SkeletonDetail()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { PageBackdrop() }
            }
        }
        .overlay {
            if preparingRead {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在准备合并章节正文…")
                        .font(.footnote)
                        .foregroundStyle(Theme.sub)
                }
                .padding(20)
                .glassCard(cornerRadius: 16, strong: true)
            }
        }
        .task { await loadDetail() }
        // ⭐ 封面取色主题（2026-12-26「全做」P2）：先取上次算好的色（秒出），再后台采样封面
        .task(id: book.cleanCover) {
            coverTone = CoverToneStore.shared.cachedColor(for: book.cleanCover)
            if let c = await CoverToneStore.shared.loadColor(for: book.cleanCover) {
                coverTone = c
            }
        }
        .sheet(isPresented: $showCatalog) {
            CatalogSheet(chapters: chapters, start: readerChapter,
                         bookTitle: book.name.isEmpty ? nil : book.name,
                         sourceLabel: source?.name) { ch in
                showCatalog = false
                // ⭐⭐⭐ 同「立即阅读」：开书前把合并章正文补齐（没有合并章 ⇒ 立刻开）⭐⭐⭐
                startReading(ch)
            }
        }
        // ⭐⭐⭐ **一键换源面板**（2026-12-16）：换完原地落库 + 刷新本页状态 ⭐⭐⭐
        .sheet(isPresented: $showSourceSwitch) {
            SourceSwitchSheet(book: book, chapters: chapters, autoPick: autoPickSwitch) { newBook, newChapters, plainIndex, bookType in
                applySourceSwitch(newBook: newBook, newChapters: newChapters,
                                  plainIndex: plainIndex, bookType: bookType)
            }
        }
        // ⭐⭐⭐ **元数据补全**（2026-12-26「全做」P1）
        .sheet(isPresented: $showMetadata) {
            MetadataSheet(book: book).environmentObject(library)
        }
        // ⭐⭐⭐ **章节整理**（2026-12-26「全做」P1）：排序 / 合并 / 拆分
        .sheet(isPresented: $showChapterTools) {
            ChapterToolsSheet(book: book,
                              original: rawChapters.isEmpty ? chapters : rawChapters,
                              current: chapters, reversed: layoutReversed) { newChapters, newRev in
                applyChapterLayout(newChapters, reversed: newRev)
            }
        }
        // ⭐⭐⭐ **书内搜索 + 离线下载 / 缓存管理**（2026-12-26「全做」P2）
        .sheet(isPresented: $showBookSearch) {
            BookSearchSheet(book: book, chapters: chapters, source: source) { ch in
                showBookSearch = false
                startReading(ch)
            }
        }
        .sheet(isPresented: $showOffline) {
            OfflineSheet(book: book, chapters: chapters, source: source)
        }
        // ⭐⭐⭐ **AI 整本问答 + 章节摘要时间线**（2026-12-26「全做」P2）
        .sheet(isPresented: $showAIAsk) {
            AIAskSheet(book: book, chapters: chapters, source: source)
        }
        .sheet(isPresented: $showSummaries) {
            ChapterSummarySheet(book: book, chapters: chapters) { ch in
                showSummaries = false
                startReading(ch)
            }
        }
        // ⭐ 批注本（2026-12-26「全做」P2）：划线批注列表 / 跳章 / 删 / 导出
        .sheet(isPresented: $showNotes) {
            NotesSheet(book: book, chapters: chapters) { ch in
                showNotes = false
                startReading(ch)
            }
        }
        // ⭐ P4（build 1047）：Handoff —— 在看这本书时把活动挂出去
        .onAppear { startBookHandoff() }
        // ⭐ P4（build 1046）：传进度二维码 / 导出 EPUB
        .sheet(isPresented: $showProgressQR) {
            ProgressQRSheet(book: book, chapterIndex: progressChapterIndex, chapterTitle: progressChapterTitle)
        }
        .sheet(isPresented: $showExportEPUB) {
            ExportEPUBSheet(book: book)
        }
        .fullScreenCover(item: $readerChapter) { ch in
            // ⭐⭐⭐⭐⭐ **柴阅的阅读界面**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
            //   以前这里开的是**我们自己手写**的那套阅读界面（WebView + 自研原生分页/滚动）⭐⭐⭐
            //   ⇒ 本轮**整套删掉**，正文界面全部用柴阅的 ⭐⭐⭐
            //   ⇒ 目录已经在详情页取好了 ⇒ 直接喂给柴阅 ⇒ 阅读器不重复请求站方 ⭐⭐⭐
            // ⭐⭐⭐⭐⭐ **漫画分流**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
            //   站方把 `book.type` 标成图片（iOS 2 / Legado 64）⇒ 这本书是**漫画**
            //   ⇒ 开柴阅的**漫画阅读器**（`ComicReaderScreen`）⇒ 图片一页一张地翻 ⭐⭐⭐
            //   ⇒ 判定**只用柴阅那一份真相**（`Book.mediaKind(sourceType:)`）⇒ 宿主不再自己判一遍 ⭐⭐⭐
            // ⭐⭐⭐⭐⭐ **阅读器【浮在详情页之上】**（2026-12-06 用户：「进入效果应该是打开书本的动效」·「退出是关闭书本的动效」）⭐⭐⭐⭐⭐
            //   ⚠️⚠️⚠️ **上一版错在哪**：fullScreenCover 默认是**不透明黑底**（呈现容器自己有底色）
            //     ⇒ 详情页被整个盖掉 ⇒ 柴阅的开书动画（封面在原位翻开 + 正文页从封面放大）只能在黑底上播
            //     ⇒ 看着像「黑屏滑上来」，不是「书被翻开」⭐⭐⭐
            //   ⇒ 正解：presentationBackground(.clear) ⇒ 详情页**留在下面**，柴阅那层压暗（0.42）盖在上面
            //     ⇒ 封面就在它原本的位置被翻开，合书时页面缩回封面、封面翻回去 ⇒ 才是「打开 / 关闭书本」⭐⭐⭐
            Group {
                if isAudioBook {
                    SourceAudioScreen(book: book, chapters: chapters, start: ch, origin: coverFrame)
                } else if isVideoBook {
                    SourceVideoScreen(book: book, chapters: chapters, start: ch, origin: coverFrame)
                } else if isComicBook {
                    ChaiyueComicScreen(book: book, chapters: chapters, start: ch, origin: coverFrame)
                } else {
                    ChaiyueReaderScreen(book: book, chapters: chapters, start: ch, origin: coverFrame)
                }
            }
            .presentationBackground(.clear)
        }
        .alert("目录诊断", isPresented: Binding(
            get: { tocDiag != nil }, set: { if !$0 { tocDiag = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(tocDiag ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            CoverImage(url: book.cleanCover, width: 104, height: 140)
                // ⭐⭐⭐ 记住封面在窗口里的位置 ⇒ 开书动画的起点（封面翻开 + 正文页从封面放大）⭐⭐⭐
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { coverFrame = geo.frame(in: .global) }
                            .onChange(of: geo.frame(in: .global)) { _, f in coverFrame = f }
                    }
                )
            VStack(alignment: .leading, spacing: 8) {
                Text(book.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                if !book.author.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "person.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                        Text(book.author)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.sub)
                            .lineLimit(1)
                    }
                }

                // 栖阅把字数/分类/状态排成彩色胶囊
                HStack(spacing: 6) {
                    if !book.wordCount.isEmpty {
                        PillTag(text: book.wordCount, color: Theme.tagPink)
                    }
                    if !book.kind.isEmpty {
                        PillTag(text: book.kind, color: Theme.tagGreen)
                    }
                    if !book.lastChapter.isEmpty {
                        PillTag(text: book.lastChapter, color: Theme.tagOrange)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                // ⭐⭐⭐⭐⭐ **「开始阅读」= 接着上次读的位置**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
                //   以前这里固定开**第一章** ⇒ 读到第 50 章再点「开始阅读」还是从第一章开始
                //   ⇒ 柴阅的阅读器是**记住进度**的 ⇒ 这里也改成跟着进度走 ⭐⭐⭐
                // ⭐⭐⭐ **不要模态自己那个「从下往上滑」**（2026-12-06 用户：「进入效果应该是打开书本的动效」）：
                //   滑动的模态会把封面动画的起点**带着走** ⇒ 封面对不上详情页的封面
                //   ⇒ 关掉这次呈现的动画 ⇒ 阅读器**瞬间就位**，然后柴阅的开书动画从原位开始 ⭐⭐⭐
                startReading(resumeChapter)
            } label: {
                // ⭐⭐⭐ 漫画书的按钮写「开始看漫画」（文案取柴阅的 `actionTitle(for:)`）⭐⭐⭐
                Label(comicActionTitle, systemImage: isAudioBook ? "headphones" : (isVideoBook ? "play.rectangle.fill" : (isComicBook ? "photo" : "book")))
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: 999, style: .continuous)
                            .fill(actionAccent)
                    )
            }
            .buttonStyle(.plain)
            .disabled(chapters.isEmpty)
            .opacity(chapters.isEmpty ? 0.5 : 1)

            // 次按钮走玻璃，跟主按钮拉开层次
            Button {
                if inShelf {
                    library.remove(book.id)
                } else {
                    library.add(book)
                }
            } label: {
                Label(inShelf ? "已在书库" : "加入书库",
                      systemImage: inShelf ? "checkmark" : "plus")
                    .font(.system(size: 16, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            .liquidGlass(cornerRadius: 999)

            Button {
                showCatalog = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 50, height: 50)
                    .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            .liquidGlass(cornerRadius: 999)
            .disabled(chapters.isEmpty)
            .opacity(chapters.isEmpty ? 0.5 : 1)

            // ⭐⭐⭐ **一键换源**（2026-12-16）+ 自动换源（2026-12-26「全做」P1）⭐⭐⭐
            Menu {
                Button {
                    autoPickSwitch = false
                    showSourceSwitch = true
                } label: {
                    Label("手动选源", systemImage: "list.bullet")
                }
                Button {
                    autoPickSwitch = true
                    showSourceSwitch = true
                } label: {
                    Label("自动换源（推荐）", systemImage: "wand.and.stars")
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 50, height: 50)
                    .foregroundStyle(Theme.ink)
            }
            .liquidGlass(cornerRadius: 999)
            .accessibilityLabel("一键换源")

            // ⭐⭐⭐ **更多工具**（2026-12-26「全做」P1）：元数据补全 + 章节整理
            //   ⚠️ 合成一个菜单：操作栏已经 5 个按钮 ⇒ 再挤一个 50pt 小屏会放不下 ⭐⭐⭐
            Menu {
                Button {
                    showMetadata = true
                } label: {
                    Label("元数据补全", systemImage: "sparkles")
                }
                Button {
                    showChapterTools = true
                } label: {
                    Label("章节整理（排序 / 合并 / 拆分）", systemImage: "text.badge.checkmark")
                }
                .disabled(chapters.isEmpty)
                Button {
                    showBookSearch = true
                } label: {
                    Label("书内搜索（正文 / 标题）", systemImage: "magnifyingglass")
                }
                .disabled(chapters.isEmpty)
                Button {
                    showOffline = true
                } label: {
                    Label("离线下载 / 缓存管理", systemImage: "arrow.down.circle")
                }
                .disabled(chapters.isEmpty)
                Button {
                    showAIAsk = true
                } label: {
                    Label("AI 整本问答", systemImage: "bubble.left.and.text.bubble.right")
                }
                .disabled(chapters.isEmpty)
                Button {
                    showSummaries = true
                } label: {
                    Label("章节摘要时间线", systemImage: "text.bubble")
                }
                .disabled(chapters.isEmpty)
                Button {
                    showNotes = true
                } label: {
                    Label("批注本（划线 / 想法）", systemImage: "highlighter")
                }
                .disabled(chapters.isEmpty)
                // ⭐ P4（build 1046）：传进度二维码 + 导出 EPUB
                Button {
                    showProgressQR = true
                } label: {
                    Label("传进度二维码", systemImage: "qrcode")
                }
                Button {
                    showExportEPUB = true
                } label: {
                    Label("导出 EPUB（已缓存章节）", systemImage: "book.closed")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 50, height: 50)
                    .foregroundStyle(Theme.ink)
            }
            .liquidGlass(cornerRadius: 999)
            .accessibilityLabel("元数据补全 / 章节整理")
        }
    }

    /// ⭐ P4（build 1047）：Handoff 挂活动（另一台登录同账号的设备能接）
    private func startBookHandoff() {
        let a = NSUserActivity(activityType: "com.qireaderlite.book")
        a.title = book.name
        a.userInfo = ["bookId": book.id]
        a.isEligibleForHandoff = true
        a.becomeCurrent()
        handoff = a
    }

    /// ⭐ P4（build 1046）：传进度二维码用的「现在读到哪」
    private var progressChapterIndex: Int { library.item(for: book.id)?.lastChapterIndex ?? 0 }
    private var progressChapterTitle: String {
        let i = progressChapterIndex
        return (i >= 0 && i < chapters.count) ? chapters[i].title : ""
    }

    /// 栖阅那三列「分组 / 类型 / 更新」——横向分栏，各自带图标
    ///
    /// ⭐⭐⭐⭐⭐ **2026-10-25 真机修**（详情页三格一直显示「未分组 / 文本 / 未加载」）：
    /// ① 「分组」之前是**硬编码 `"未分组"`** ⇒ 站方给了分组也看不见 ⭐⭐⭐
    ///    ⇒ 现在取站方的 `ruleBookInfo.group` / `category`（引擎侧同期新增）⭐⭐⭐
    /// ② 「更新」之前是**章节数**（目录没加载就「未加载」）⇒ 跟站方的「最新章节/更新时间」不是一个东西
    ///    ⇒ 现在优先显示站方的 `lastChapter`（**最新章节 + 更新时间**）⇒ 目录没加载也有值 ⭐⭐⭐
    /// ③ 「类型」站方没给 `kind` ⇒ 仍兜底「文本」（**如实反映站方没给**，不编）⭐
    private var meta: some View {
        HStack(spacing: 0) {
            metaCell("folder.fill", "分组", book.group.isEmpty ? "未分组" : book.group, Theme.tagBlue)
            Divider().frame(height: 34)
            readModeCell
            Divider().frame(height: 34)
            metaCell("bell.fill", "更新", updateText, Theme.tagOrange)
        }
        .padding(.vertical, 14)
        .glassCard(cornerRadius: 16)
    }

    /// ⭐⭐⭐⭐⭐ **「类型」格 = 五段选择器**（2026-12-03 · 用户「把类型这里改成选择小说或者漫画」；
    ///   build 1089 · 用户「类型这里的听书呢」⇒ 加 `听书` 档）⭐⭐⭐⭐⭐
    ///   · `自动` = 跟站方判定走（柴阅 `mediaKind`）⇒ 默认档 ⇒ 行为与改动前完全一致 ⭐⭐⭐
    ///   · `小说` / `漫画` / `视频` / `听书` = **手动盖过**站方判定 ⇒ 各自进对应阅读器/播放页 ⭐⭐⭐
    ///   ⚠ 这一格原来的站方标签（`book.kind`）没了 ⇒ 但**顶部胶囊里本来就有同一份** ⇒ 不丢信息 ⭐⭐⭐
    ///   ⚠ **只本次**：选择是 `@State` ⇒ 退出详情页自动回「自动」（**不落盘**）⭐⭐⭐
    private var readModeCell: some View {
        VStack(spacing: 5) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagPurple)
            Text("类型")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            HStack(spacing: 2) {
                ForEach(ReadModeChoice.allCases, id: \.self) { mode in
                    readModeSegment(mode)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
        }
        .frame(maxWidth: .infinity)
    }

    /// 三段里的一段
    /// ⚠ **抽成独立 View**（不是 ViewBuilder）⇒ 免得编译器在 `ForEach` + `Button` + 多层修饰里推断超时
    ///   （★ CI 45838661911 实证过「链式表达式推断超时」⇒ 这类地方一律拆开）
    private func readModeSegment(_ mode: ReadModeChoice) -> some View {
        let selected = readMode == mode
        return Button {
            readMode = mode
        } label: {
            Text(mode.label)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Theme.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Theme.accent : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    /// ⭐⭐⭐ **「更新」那一格的值**
    ///
    /// ⇒ 优先站方的「最新章节 + 更新时间」（`lastChapter`）⇒ **目录没加载也有值** ⭐⭐⭐
    /// ⇒ 站方没给 ⇒ 退回章节数 ⇒ 还没有 ⇒ 「未加载」
    private var updateText: String {
        let latest = book.lastChapter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !latest.isEmpty { return latest }
        let n = chapters.filter { !$0.isVolume }.count
        return n > 0 ? "\(n) 章" : "未加载"
    }

    private func metaCell(_ icon: String, _ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    /// ⭐ build 1080（2026-12-31 用户：「目录能不能移到详情页下面，如图 2」）：**目录卡片**（简介下面）
    ///   · 头：目录 + 「共 N 章 ›」⇒ 点开完整目录（`CatalogSheet`，原入口一个没删）
    ///   · 首章 / 最新 两行（首章 = 正章第一集，最新 = 正章最后一章）
    ///   · 底：「更新于 …」= 站方给的 `lastChapter`（跟「最新」那行不是同一句时才显示）
    private var tocCard: some View {
        let plain = chapters.filter { !$0.isVolume }
        let firstTitle = plain.first?.title ?? ""
        let lastTitle = plain.last?.title ?? ""
        let latest = lastTitle.isEmpty ? book.lastChapter : lastTitle
        let updated = book.lastChapter.trimmingCharacters(in: .whitespacesAndNewlines)
        return Button {
            showCatalog = true
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                    Text("目录")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text("共 \(plain.count) 章")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accent)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                }
                if !firstTitle.isEmpty { tocRow("首章", firstTitle) }
                if !latest.isEmpty { tocRow("最新", latest) }
                if !updated.isEmpty && updated != latest {
                    HStack(spacing: 5) {
                        Image(systemName: "clock")
                            .font(.system(size: 11))
                        Text("更新于 " + updated)
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.sub)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 16)
    }

    /// 目录卡片里的一行（首章 / 最新）
    private func tocRow(_ tag: String, _ title: String) -> some View {
        HStack(spacing: 8) {
            Text(tag)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.accent.opacity(0.14)))
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                Text("简介")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
            }
            // ⭐⭐⭐ **简介的 HTML 标签转纯文本**（2026-10-25 真机：`<p></p>` 露在界面上）
            //   ⇒ 站方的 `abstract` 带 `<p>` 段落 ⇒ 原样显示很难看 ⭐⭐⭐
            //   ⇒ 清洗放在**显示层** ⇒ 引擎输出不变 ⇒ 沙盒对拍零影响 ⭐⭐⭐
            Text(book.intro.isEmpty ? "（这本书没有简介）" : IntroHTMLCleaner.plainText(book.intro))
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink.opacity(0.85))
                .lineSpacing(5)
                .lineLimit(showAllIntro ? nil : 6)
                .fixedSize(horizontal: false, vertical: true)

            if !book.intro.isEmpty && IntroHTMLCleaner.plainText(book.intro).count > 110 {
                Button {
                    withAnimation { showAllIntro.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(showAllIntro ? "收起" : "展开全部")
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: showAllIntro ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16)
    }

    // MARK: 加载

    /// 详情加载超时
    struct DetailTimeout: LocalizedError {
        var errorDescription: String? {
            "加载超过 25 秒还没出来（可能是线路不通，详情页有 8 条线路的失败兜底）"
        }
    }

    /// 给一个 async 操作加 UI 级超时
    ///
    /// ⚠️ 为什么不能靠 op 的 360 秒超时：那是**兜底**，UI 会一直转圈。
    ///    站方（🍅大灰狼）的详情流程在一条线路不通时会**逐条试 8 条**，
    ///    每条等满请求超时 ⇒ 1~2 分钟起步 ⇒ 用户看到的就是「一直在转圈」。
    private static func withTimeout<T>(seconds: Double,
                                       _ work: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw DetailTimeout()
            }
            guard let first = try await group.next() else { throw DetailTimeout() }
            group.cancelAll()
            return first
        }
    }

    private func loadDetail() async {
        guard let s = source else {
            statusText = "找不到这本书对应的书源了（可能导入时覆盖过）"
            return
        }
        loading = true
        await refreshDetail(s)
        loading = false
        // 目录不拖住详情页：loading 已结束，目录在下面自己补（用户要求「先出详情页再出目录」）
        await loadToc(s)
    }

    /// 1) 详情页
    //
    // ⚠️ 原来是 `if let fresh = try? await …`，**失败被完全吞掉**：
    //    页面上看着"书名作者简介都有"，其实全是**列表页那份数据**，
    //    bookInfo 压根没跑成。tocUrl 因此是空的 → 目录去抓书籍页
    //    → 0 章。而 statusText 紧接着被清空，**屏幕上一点提示都没有**。
    //    这种"静默地错"最难查，必须把错误说出来。
    @MainActor
    private func refreshDetail(_ s: BookSource) async {
        var problems: [String] = []
        do {
            // ⚠️ UI 层超时 25 秒（op 本身的超时是 360 秒 ❗）
            //    站方详情有 **8 条线路的失败兜底**，一条不通就等满请求超时
            //    ⇒ 设备上线路不通时，页面会**一直转圈一两分钟**（用户原话「一直在转圈」）
            //    ⇒ 这里先给 UI 一个明确的上限，超了就报错 + 提示换线路。
            let fresh = try await Self.withTimeout(seconds: 25) {
                try await SourceService.shared.bookInfo(
                    source: s, bookUrl: book.cleanBookUrl, fallback: book)
            }
            book = book.merged(with: fresh)
            if inShelf { library.add(book) }
            if book.tocUrl.isEmpty {
                problems.append("详情没算出 tocUrl（ruleBookInfo.tocUrl 返回空），目录只能退回书籍页")
            }
        } catch {
            problems.append("详情解析失败：\(error.localizedDescription)")
        }

        statusText = problems.joined(separator: "\n")
    }

    /// 2) 目录 —— 详情页先渲染，目录自己补 ✅
    //
    // ⚠️ 用户要求（2026-10-21）：「**先出详情页再出目录**」
    //    目录要跑站方 2000+ 章的 JS（每章一次 URL 计算）⇒ 可能十几秒到一分钟
    //    ⇒ 以前是**串行等它** ⇒ 详情页跟着一起转圈（用户原话「详情页一直在转圈」）❗
    @MainActor
    private func loadToc(_ s: BookSource) async {
        tocLoading = true
        defer { tocLoading = false }
        var errs: [String] = []
        let tocURL = book.tocUrl.isEmpty ? book.cleanBookUrl : book.tocUrl
        do {
            let res = try await SourceService.shared.tocDetailed(
                source: s, tocUrl: tocURL, bookUrl: book.cleanBookUrl, book: book)
            let list = res.chapters
            rawChapters = list
            // ⭐⭐⭐ **章节整理**（2026-12-26「全做」P1）：有整理记录 ⇒ 对齐最新原始目录
            //   （站方加更 ⇒ 新章补进来；失效章剔掉；合并组按还在的成员重算）⭐⭐⭐
            let savedLayout = ChapterLayoutStore.load(bookId: book.id)
            let applied = ChapterLayoutStore.apply(saved: savedLayout, to: list)
            chapters = applied
            layoutReversed = savedLayout?.reversed ?? false
            if let savedLayout, savedLayout.chapters != applied {
                // 原始目录变了 ⇒ 把对齐后的结果写回去（下次直接命中）
                ChapterLayoutStore.save(ChapterLayout(chapters: applied, reversed: savedLayout.reversed), bookId: book.id)
            }
            if ChapterMergeBuilder.hasMerged(applied) {
                // 合并章正文：缺的补上（后台跑，不挡目录显示）
                Task { await ChapterMergeBuilder.materialize(chapters: applied, book: book, source: s) }
            }
            // ⭐⭐⭐⭐⭐ **接住站方目录脚本写的形态**（漫画 B 路）⭐⭐⭐⭐⭐
            //   ⇒ 目录脚本可能把这本书标成图片（漫画）⇒ 这一刻按钮就该变成「开始看漫画」⭐⭐⭐
            //   ⚠️ 柴阅自己会把目录解析出的 type 写进章节缓存（`ChapterStore.saveBookType`）
            //   ⇒ 缓存路径由柴阅负责还原；这里只管**宿主这一侧的分流判断** ⭐⭐⭐
            if let t = res.bookType, t != 0 { contentType = t }
            // ⭐⭐⭐ **追更徽章清零**（2026-12-16）：目录到手 = 用户看到了最新章节总数 ⭐⭐⭐
            ShelfUpdateCenter.shared.markSeen(bookId: book.id,
                                              plainCount: list.filter { !$0.isVolume }.count)
            if list.isEmpty {
                // ⚠️⚠️ **提示要说人话**（2026-10-22 真机「QQ 阅读目录出不来」）：
                //   以前一律报「chapterList 规则没命中」⇒ **误导** ——
                //   大灰狼服务器对**它没抓到章节的书**会返回**一条占位**（title = 书名），
                //   规则其实命中了，是**服务器没有这本书的章节** ⭐
                if res.placeholderFiltered {
                    errs.append("站方服务器只回了这本书的卷信息、**没有章节**（它没抓到这本书）——换个书试试")
                } else if res.rawCount == 0 {
                    errs.append("站方服务器**没有这本书的章节**（/catalog 返回空）——换个书试试")
                } else {
                    errs.append("目录接口通了但一条章节都没解析出来（chapterList 规则没命中）")
                }
            }
            // ⭐⭐⭐ 2026-12-16：书架直开正文已移到 ShelfReaderLauncher（不经过本页）⇒
            //   这里不再自动开书；本页只服务搜索/发现/失败回退的入口 ⭐⭐⭐
        } catch {
            // ⭐⭐⭐ build 1073：没网 / 取目录失败 ⇒ 盘上有目录缓存就用缓存目录（不显示「目录加载失败」+ 换源提示）
            if let cached = OfflineCenter.shared.cachedChapters(bookUrl: book.cleanBookUrl) {
                rawChapters = cached
                let savedLayout = ChapterLayoutStore.load(bookId: book.id)
                let applied = ChapterLayoutStore.apply(saved: savedLayout, to: cached)
                chapters = applied
                layoutReversed = savedLayout?.reversed ?? false
                if contentType == 0 {
                    contentType = OfflineCenter.shared.cachedBookType(bookUrl: book.cleanBookUrl)
                }
                let plainCount = cached.filter { !$0.isVolume }.count
                errs.append("没网：用的是已缓存的目录（\(plainCount) 章）")
            } else {
                errs.append("目录加载失败：\(error.localizedDescription)")
            }
        }
        if !errs.isEmpty {
            statusText = (statusText.isEmpty ? "" : statusText + "\n") + errs.joined(separator: "\n")
        }
    }

    // MARK: - 一键换源（2026-12-16）

    /// 换源落库：书架条目**原地换书**（id 变了但条目还是那条）⇒ 进度迁到新源的正章下标；
    /// 章内偏移表按旧源 URL 记的 ⇒ 新源用不上 ⇒ 清空（章号保住，章内从头，这是换源的合理代价）
    private func applySourceSwitch(newBook: Book, newChapters: [Chapter], plainIndex: Int, bookType: Int?) {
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
        book = newBook
        chapters = newChapters
        // 换源 ⇒ 目录是新的（旧源的整理记录按旧 book.id 存着，不跟过来）
        rawChapters = newChapters
        layoutReversed = false
        contentType = bookType ?? 0
        readerChapter = nil
        statusText = ""
        Toast.show("已换到「\(newBook.sourceName)」· 续读第 \(plainIndex + 1) 章")
        // ⭐⭐⭐ 通知中心（build 1039 · P3-2）：换源成功留一条痕
        NoticeCenter.shared.post(kind: .sourceFailed, title: "已换源",
                                 detail: "《\(newBook.name)》换到「\(newBook.sourceName.isEmpty ? "新源" : newBook.sourceName)」· 续读第 \(plainIndex + 1) 章")
    }

    // MARK: - 章节整理（2026-12-26「全做」P1）

    /// 要不要提示「源失效 ⇒ 自动换源」：目录 0 章（且不在加载）/ 详情或目录解析失败
    private var shouldSuggestSwitch: Bool {
        if loading || tocLoading { return false }
        if chapters.isEmpty { return true }
        if statusText.contains("目录加载失败") || statusText.contains("详情解析失败") { return true }
        return false
    }

    /// 打开阅读器：没有合并章 ⇒ 直接开；有合并章 ⇒ 先把合并正文补齐（缺的才抓）
    private func startReading(_ ch: Chapter?) {
        guard let ch else { return }
        // ⭐ 青少年模式（2026-12-26「全做」P2）：今日读满上限 ⇒ 拦下（提示明天再来）
        if let why = TeenMode.blockReason(seconds: ReadingTimeLedger.load(), on: Date()) {
            Toast.show(why)
            return
        }
        if !ChapterMergeBuilder.hasMerged(chapters) {
            openReader(ch)
            return
        }
        preparingRead = true
        Task {
            await ChapterMergeBuilder.materialize(chapters: chapters, book: book, source: source)
            preparingRead = false
            openReader(ch)
        }
    }

    /// 开阅读器（关掉模态自己的上滑，让柴阅的开书动画从封面原位开始）
    private func openReader(_ ch: Chapter) {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { readerChapter = ch }
    }

    /// 应用章节整理结果：更新本页目录 + 落盘 + 进度迁移 + 后台补合并章正文
    private func applyChapterLayout(_ newChapters: [Chapter], reversed: Bool) {
        let old = chapters
        let oldPlainIndex = library.item(for: book.id)?.lastChapterIndex ?? 0
        let mapped = ChapterLayoutOps.remapPlainIndex(from: old, to: newChapters, oldPlainIndex: oldPlainIndex)
        let original = rawChapters
        // 和原始目录一模一样（且没反转）⇒ 就是「恢复原始目录」⇒ 清掉整理记录
        if newChapters.map({ $0.url }) == original.map({ $0.url }), !reversed {
            ChapterLayoutStore.clear(bookId: book.id)
        } else {
            ChapterLayoutStore.save(ChapterLayout(chapters: newChapters, reversed: reversed), bookId: book.id)
        }
        chapters = newChapters
        layoutReversed = reversed
        // 进度跟到原来读的那一章（被并进合并章 ⇒ 跟到合并章）
        // ⚠️ 追更徽章的基准是**原始目录章数**（ShelfUpdateCenter 拿原始目录比）⇒ 不能写成整理后的章数
        //    （否则合并 3 章就减出「更新 2 章」假徽章）⭐⭐⭐
        if library.contains(book) {
            let seenCount = rawChapters.filter { !$0.isVolume }.count
            library.update(book.id) { item in
                item.lastChapterIndex = mapped
                if seenCount > 0 {
                    item.knownChapterCount = seenCount
                    item.seenChapterCount = seenCount
                }
            }
        }
        // 合并章正文：缺的补上（后台跑；失败会提示，点开始阅读时还会再试一次）
        guard ChapterMergeBuilder.hasMerged(newChapters) else { return }
        Task {
            let res = await ChapterMergeBuilder.materialize(chapters: newChapters, book: book, source: source)
            if !res.failed.isEmpty {
                Toast.show("合并章正文没抓全：\(res.failed.prefix(2).joined(separator: "、"))（点开始阅读时会再试）")
            }
        }
    }
}

/// 目录面板 —— 照栖阅 `ReaderChapterListView.swift` 重做。
///
/// 从栖阅二进制里挖到的结构（strings）：
/// ```
/// /ReaderChapterListView.swift          目录视图本体
/// ChapterCacheService(Protocol)         章节缓存服务 → 已缓存章打云图标
/// _sortAscending / sortAscending        正倒序切换
/// VolumeButtonPageTurn*                 卷分组（isVolume）
/// ReaderSearchView / chapterListEmpty   目录内搜索 / 空态
/// ```
///
/// 视觉照栖阅截图：partial sheet + **系统玻璃**（iOS 26 的 `.glassEffect()`
/// 由 `LiquidGlass` 统一处理），顶部一行
/// 「胶囊按钮组 + 书名/副标题 + 关闭圆钮」，底部一个玻璃胶囊搜索框。
///
/// ⚠️ sheet 背景**不能**自己设 `presentationBackground` —— 那会把系统玻璃盖掉，
///    栖阅那种「透出后面正文」的效果就没了（设置面板已经踩过一次）。
struct CatalogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let chapters: [Chapter]
    let start: Chapter?
    /// 顶部那一行的大字标题 —— **书名**（栖阅就显示书名，不是「目录 (N)」）
    var bookTitle: String? = nil
    /// 副标题 —— 书源名（栖阅是「🍎大灰狼聚合 5.9.30(vip完全版)」）
    /// ⚠️ 千万别把 `book.origin`（书源 **URL**）直接怼上去，
    ///    真机效果是 `https://cxb-pro.cread.com@通知` 这种没法看的东西。
    var sourceLabel: String? = nil
    /// 已预载到内存的章号集合。栖阅那边是 `ChapterCacheService` 的磁盘缓存，
    /// 轻阅还没做磁盘缓存，所以只标「内存里已有」——不假装成离线可读。
    var preloaded: Set<Int> = []
    /// 磁盘缓存还没实现 → 按钮置灰，不做假动作。
    var cacheEnabled: Bool = false
    /// 换源还没实现 → 同样置灰
    var switchSourceEnabled: Bool = false
    /// 胶囊第一个按钮：跳到全书最后一章
    var onJumpToEnd: (() -> Void)? = nil
    /// 胶囊第二个按钮：重新拉一次目录
    var onRefreshCatalog: (() -> Void)? = nil
    let onPick: (Chapter) -> Void

    @State private var filter = ""
    /// 正倒序。入口**暂时没挂** —— 栖阅那个胶囊位是「缓存 / 换源」，
    /// 自作主张塞个排序按钮进去位置就对不上了。数据层先留着，以后有地方再接。
    @State private var sortAscending = true
    /// 当前停在哪个 detent（`.medium` 对应 0.62，`.large` 是拖满屏）
    @State private var detent: PresentationDetent = .fraction(0.55)

    var body: some View {
        VStack(spacing: 0) {
            header
            list
            searchBar
        }
        // partial sheet + 系统玻璃：不设 presentationBackground，
        // 让 iOS 26 的 glass 自己透出后面的正文。
        //
        // ⚠️ detent 列表要**保留 .large** —— 栖阅那边按住顶部横线上滑是会变大的，
        //    不是定死的。变的触发方式由 iOS 默认行为决定：
        //    **只有按住 grabber 上滑**才在 detent 之间切，拖列表内容是滚列表。
        //
        // ⚠️ 但**绝对不能开** `.presentationBackgroundInteraction(
        //        .enabled(upThrough: .fraction(0.62)))`。
        //    那个修饰符的语义就是「sheet 的背景区域也接管手势」——
        //    开了以后**随便在空白处一拖**整个 sheet 就跟着变形，
        //    用户看到的正是「目录拉一下直接变大窗口」。
        //    这就是前两轮改来改去没改对的那一个。
        .presentationDetents([.fraction(0.55), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(.clear)
        // 目录上滑 = 滚目录，页面尺寸不动。
        // SwiftUI 没这个开关（`prefersScrollingExpandsWhenScrolledToEdge` 默认 true），
        // 走 UIKit 设成 false。少了这行，用户往目录顶部上滑就会把 sheet 撑大。
        .background(NoScrollExpand())
    }

    // MARK: 顶部行

    private var header: some View {
        HStack(spacing: 10) {
            // 左：胶囊按钮组。**图标和顺序照栖阅截图**：
            // 第一个是「↓ 缓存全书」，第二个是「⟳ 换源」，中间一条竖分隔线。
            //
            // ⚠️ 别自作主张往里塞「正序/倒序」这种栖阅没有的按钮 —— 位置对了、
            //    图标不对，一样跟栖阅对不上。
            //    排序功能保留在代码里（sortAscending），但入口不占这个位置。
            HStack(spacing: 0) {
                // ↓ = 跳到全书最后一章（栖阅那个胶囊的语义对齐后的实际功能）
                iconInCapsule(systemName: "arrow.down", enabled: onJumpToEnd != nil) {
                    onJumpToEnd?()
                }
                Rectangle().fill(Theme.ink.opacity(0.18))
                    .frame(width: 1, height: 20)
                // ⟳ = 重新拉一次目录
                iconInCapsule(systemName: "arrow.triangle.2.circlepath",
                              enabled: onRefreshCatalog != nil) {
                    onRefreshCatalog?()
                }
            }
            // ⚠️ 只能有一层玻璃。LiquidGlass 在 iOS 26 内部就走系统 glassEffect，
            //    后面再跟一个 .glassEffectShape(.capsule) 就是玻璃套玻璃，
            //    折射叠描边 → 真机上一坨发灰的糊状物。
            .glassCapsule()

            // 中：书名 + 副标题
            VStack(alignment: .leading, spacing: 1) {
                Text(titleText)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let sourceLabel, !sourceLabel.isEmpty {
                    Text(sourceLabel)
                        .font(.caption)
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 右：关闭
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .glassCircle()
            .accessibilityLabel("关闭目录")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// 栖阅这里显示的是**书名**，不是「目录 (N)」。
    /// 没传书名时才退回章节数（总得有标题）。
    private var titleText: String {
        if let t = bookTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !t.isEmpty { return t }
        let n = chapters.filter { !$0.isVolume }.count
        return "目录 (\(n.formatted()))"
    }

    private func iconInCapsule(systemName: String, enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button { if enabled { action() } } label: {
            Image(systemName: systemName)
                .font(.footnote.weight(.semibold))
                // ⚠️ 未实现的功能置灰：半透明 + 弱化色，
                //    一眼能看出点不动，而不是点了给个假反馈。
                .foregroundStyle(enabled ? Theme.ink : Theme.ink.opacity(0.28))
                .frame(width: 44, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 列表

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(ordered) { c in
                        row(c)
                        if c.id != ordered.last?.id {
                            Rectangle().fill(Theme.ink.opacity(0.07))
                                .frame(height: 0.5)
                                .padding(.leading, 24)
                        }
                    }
                    if ordered.isEmpty {
                        Text("没有匹配的章节")
                            .font(.subheadline)
                            .foregroundStyle(Theme.ink.opacity(0.5))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    }
                }
            }
            // ⚠️ 这两个都是 **ScrollView** 的修饰符，不能挂在外面的 VStack 上
            //    （挂错位置编译直接报 no member 'xxx'）。
            //    .basedOnSize = 内容不够高时才允许 bounce。
            .scrollBounceBehavior(.basedOnSize)
            // 栖阅目录右侧有那根细滚动条，SwiftUI 默认不画，得显式开
            .scrollIndicators(.visible)
            .onAppear {
                // 打开就停在当前章（栖阅也是这么做的）
                if let cur = start {
                    DispatchQueue.main.async {
                        proxy.scrollTo(cur.id, anchor: .center)
                    }
                }
            }
            // 搜索变了要把「当前章高亮」重新滚进视野
            .onChange(of: filter) { _, _ in resyncCurrent(proxy) }
        }
    }

    private func resyncCurrent(_ proxy: ScrollViewProxy) {
        guard let cur = start else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo(cur.id, anchor: .center)
        }
    }

    private func row(_ c: Chapter) -> some View {
        let isCurrent = c.url == start?.url
        return Button {
            onPick(c)
        } label: {
            HStack(spacing: 10) {
                // 已预载标记（栖阅是云图标 = 磁盘缓存，这里是内存预载）
                if preloaded.contains(c.index) && !isCurrent {
                    Image(systemName: "arrow.down.circle")
                        .font(.caption2)
                        .foregroundStyle(Theme.ink.opacity(0.35))
                }
                Text(c.title)
                    .font(c.isVolume ? .subheadline.weight(.bold) : .subheadline)
                    .foregroundStyle(isCurrent ? Theme.accent : (c.isVolume ? Theme.accent : Theme.ink))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isCurrent {
                    Image(systemName: "location.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            // 当前章：浅色圆角底 + 蓝色文字（栖阅截图就是这样，不是整行填充）
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isCurrent ? Theme.accent.opacity(0.12) : .clear)
                    .padding(.horizontal, 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(c.id)
    }

    // MARK: 底部搜索

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(Theme.ink.opacity(0.55))
            TextField("搜索章节名", text: $filter)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !filter.isEmpty {
                Button { filter = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        // ⭐⭐⭐⭐⭐ **无 Material 版**（2026-12-07 用户：「搜索框有bug，打字会自动断掉」）⭐⭐⭐⭐⭐
        .glassCapsule(noMaterial: true)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: 数据

    private var ordered: [Chapter] {
        let base = filter.isEmpty
            ? chapters
            : chapters.filter { $0.title.localizedCaseInsensitiveContains(filter) }
        return sortAscending ? base : base.reversed()
    }
}
