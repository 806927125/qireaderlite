import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **宿主侧的柴阅「功能层」**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么 shim 放在我们 App 侧（而不是包里）** ⭐⭐⭐：
//   柴阅自己的 `LibraryServices` 管着「书源仓 / 书架仓 / 替换规则 / 本地书 / 备份」，
//   而**轻阅的数据全在轻阅自己的 Store 里**（`SourceStore` / `LibraryStore`）
//   ⇒ 如果用柴阅的 `LibraryServices`，轻阅就变成「两套书库 + 两套书源」⇒ 用户看到的东西会打架 ⭐⭐⭐
//   ⇒ 所以：**包侧只留一个门面协议 `ChaiyueReaderLibrary`，实现放宿主** ⭐⭐⭐
//   ⇒ 阅读器（`ChaiyueReader`）只通过这个门面拿「书架 / 书源 / 会话」⇒ **不用改柴阅一行逻辑** ⭐⭐⭐
//
// ⚠️ **命名纪律** ⚠️：
//   本文件 `import ChaiyueReader` ⇒ 柴阅的 `Book` / `BookSource` 进了命名空间，
//   而宿主 App 侧**同名** ⇒ 所以：
//     · 柴阅的模型 ⇒ 一律写 `LegadoEngineHost.BookModel` / `.ChapterModel` / `.Source`（别名，唯一）⭐⭐⭐
//     · 宿主的模型 ⇒ 一律写 `QiBook` / `QiChapter` / `QiBookSource`（本地别名，唯一）⭐⭐⭐

// MARK: - 门面实现

/// ⭐⭐⭐⭐⭐ **宿主侧的书架 / 书源 / 会话仓** ⭐⭐⭐⭐⭐
///
/// 这就是任务书 B.2 说的「shim 放我们 App 侧」：
/// 柴阅的 `AppModel` 拿着它，阅读器要目录、要正文、要书签、要书源登录态，全都从这里来 ⭐⭐⭐
@MainActor
final class ChaiyueHostLibrary: ChaiyueReaderLibrary {

    /// 柴阅的书架仓：进度 / 书签 / 分组（阅读页的目录面板要读它）
    let shelf: BookshelfRepository
    /// 柴阅的书源仓：阅读页的「登录」按钮要在这儿查源（`source(for:)`）
    let sources: SourceRepository
    /// 在线朗读源：轻阅没有 ⇒ 空仓（阅读页的「朗读」面板会读它）
    let httpTTS: HttpTTSRepository
    /// 朗读音频加载器（柴阅的 `SpeechAudioLoader`）⭐⭐⭐
    let speechLoader: SpeechAudioLoader
    /// 章节缓存（目录 + 正文）：轻阅复用柴阅的磁盘缓存 ⇒ 同一本书第二次打开**不重复下载** ⭐⭐⭐
    let chapterStore: ChapterStore
    /// 阅读记录：不在书架的书也记进度（下次打开接着读）
    let readingRecords: ReadingRecordStore
    /// ⭐⭐⭐ **图片缓存（封面 / 正文插图）**：与柴阅 `LibraryServices.images` 同构 ⭐⭐⭐
    /// （柴阅原版：`ImageCache(directory:environment:)`，放在 `Images` 目录下）⭐⭐⭐
    private let images: ImageCache

    /// 向后预缓存的章数（跟柴阅 `ReaderSettings.preloadCount` 同源）
    var preloadCount = 3
    /// ⭐⭐⭐ 【改造】替换规则：接上净化规则仓（2026-12-16 用户拍板：「正文净化」）⭐⭐⭐
    ///   以前恒 [] ⇒ ContentProcessor 的净化能力被闲置 ⇒ 现在读 PurifyRuleStore 的生效规则 ⭐⭐⭐
    var replaceRules: [ReplaceRule] { PurifyRuleStore.shared.enabledRules }

    /// ⭐⭐⭐⭐⭐ **会话缓存：一本书一个会话** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **为什么必须缓存**（不然进度会分叉）⭐⭐⭐：
    ///   柴阅的 `ReaderContainer` 启动时会调 `app.library.readerSession(for: launch.book)`
    ///   ⇒ 宿主侧如果每次都**新建**一个会话 ⇒ 界面用的会话与宿主手里的是**两个对象**
    ///   ⇒ 界面里翻到的位置写在 A 会话上，宿主回写进度时读的是 B 会话 ⇒ **进度永远是 0** ⭐⭐⭐
    ///   ⇒ 所以：**同一本书永远返回同一个会话** ⭐⭐⭐
    private var sessions: [String: ReaderSession] = [:]
    /// ⭐⭐⭐ **漫画会话缓存**（2026-11-26 · 漫画阅读器）⭐⭐⭐
    ///   与 `sessions` 同理：同一本书 ⇒ 同一个会话 ⇒ 漫画页与宿主共享进度 ⭐⭐⭐
    private var mediaSessions: [String: MediaSession] = [:]

    init(directory: URL = AppPaths.chaiyueDir) {
        shelf = BookshelfRepository(fileURL: directory.appendingPathComponent("bookshelf.json"))
        sources = SourceRepository(fileURL: directory.appendingPathComponent("sources.json"))
        // ⭐⭐⭐⭐⭐ **在线朗读源仓：全 App 共用一份**（2026-12-06 用户：「tts 语音这个版还没好」）⭐⭐⭐⭐⭐
        //   ⇒ 原来每次打开阅读器都新建一个 ⇒ 设置页改的是另一个实例 ⇒ 阅读页「声音」面板读不到
        //   ⚠️ directory 默认就是 AppPaths.chaiyueDir（与 SpeechSourceStore 同一个文件）
        httpTTS = SpeechSourceStore.shared.repo
        speechLoader = SpeechAudioLoader(environment: ChaiyueRuntime.environment)
        chapterStore = ChapterStore(root: directory.appendingPathComponent("Chapters", isDirectory: true))
        readingRecords = ReadingRecordStore(fileURL: directory.appendingPathComponent("readingRecords.json"))
        images = ImageCache(directory: directory.appendingPathComponent("Images", isDirectory: true),
                            environment: ChaiyueRuntime.environment)
    }

    // MARK: - 图片（封面 / 正文插图）

    /// ⭐⭐⭐⭐⭐ **图片数据：走书源的请求头 + 解密脚本** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **这就是柴阅 `LibraryServices.imageData(_:for:)` 的等价实现**：
    ///   柴阅那份在 `Packages/ReaderCore/Sources/ReaderServices/LibraryServices.swift`：
    ///   ```swift
    ///   public func imageData(_ url: String, for book: Book? = nil) async throws -> Data {
    ///       if LocalBookStore.handles(url) { …本地书… }
    ///       return try await images.data(for: url, source: book.flatMap(source(for:)))
    ///   }
    ///   ```
    ///   轻阅没有本地书（`LocalBookStore.handles` 恒 false）⇒ 只剩网络书那一支 ⭐⭐⭐
    ///   ⇒ **行为一致，数据源不同**：柴阅用它自己的书源仓，轻阅用自己的 `sources` ⭐⭐⭐
    func imageData(_ url: String, for book: LegadoEngineHost.BookModel?) async throws -> Data {
        let source = book.flatMap { sources.source(for: $0.origin) }
        return try await images.data(for: url, source: source)
    }

    // MARK: - 柴阅的阅读会话

    /// ⭐⭐⭐⭐⭐ **给这本书造一个柴阅的阅读会话** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **这里就是柴阅 `LibraryServices.readerSession(for:)` 的等价实现**
    ///   （柴阅那份在 `Packages/ReaderCore/Sources/ReaderServices/LibraryServices.swift`）
    ///   —— 差别只有一个：**柴阅那份用它的 `LibraryServices` 造 service/processor，
    ///   我们这份用宿主自己的源与规则** ⇒ 行为一致，数据源不同 ⭐⭐⭐
    ///
    /// - Parameter book: **柴阅的书**（`ReaderContainer` 传进来的 `launch.book`）
    func readerSession(for book: LegadoEngineHost.BookModel) -> ReaderSession {
        // ⭐⭐⭐ 同一本书 ⇒ 同一个会话（否则界面与宿主的进度会分叉）⭐⭐⭐
        if let existing = sessions[book.bookUrl] { return existing }
        // ① 正文服务：源（从柴阅的书源仓里取）+ 引擎环境（宿主与引擎共享的那一个）+ 章节缓存
        let source = sources.source(for: book.origin)
        // ⭐⭐⭐⭐⭐ **必须传 `images:`**（2026-11-26 · 真机「漫画图片出不来」实证）⭐⭐⭐⭐⭐
        //   柴阅的 `BookContentService.imageData(_:book:chapter:)` 第一句就是
        //   `guard let images else { throw URLError(.resourceUnavailable) }` ⭐⭐⭐
        //   ⇒ `images` 是**可选参数、默认 nil** ⇒ 宿主不传 ⇒ **取图直接抛错** ⇒
        //     漫画页一直转圈、**文字阅读器的正文插图也一样出不来** ⭐⭐⭐⭐⭐
        //   ⇒ 柴阅上游的 `LibraryServices.contentService(for:)` 是**传了** `images: images` 的
        //     ⇒ 我们把 `LibraryServices` 拆成门面协议时**把这个依赖丢了** ⭐⭐⭐
        // ⭐⭐⭐ 【改造】本地导入（2026-12-16 用户拍板）：接上本地书仓 ⇒ isLocal 的书走文件解析 ⭐⭐⭐
        let service = BookContentService(source: source,
                                         environment: ChaiyueRuntime.environment,
                                         store: chapterStore,
                                         localBooks: LocalBooksBridge.store,
                                         images: images)
        // ② 正文处理器：替换规则 + 简繁转换
        // ⭐⭐⭐ 【改造】2026-12-16 用户拍板「繁简转换」：以前这里写死 .none ⇒ 设置存了也白存 ⭐⭐⭐
        //   ⇒ 读 ReaderSettings 持久化的同一个键（reader.conversion）⇒ 重开书也保持上次的选择 ⭐⭐⭐
        let conversion = ChineseConversion(rawValue: UserDefaults.standard.integer(forKey: "reader.conversion")) ?? .none
        let processor = ContentProcessor(rules: replaceRules, conversion: conversion)
        // ③ 会话
        let session = ReaderSession(book: book, shelf: shelf, service: service,
                                    processor: processor, preloadCount: preloadCount)
        session.readingRecords = readingRecords
        session.autoAddToShelf = { true }
        sessions[book.bookUrl] = session
        return session
    }

    /// ⭐⭐⭐⭐⭐ **给这本书造一个【漫画会话】**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **柴阅的 `ComicReaderScreen` 就是这么拿数据的**：
    ///   `ComicModel(session: app.library.mediaSession(for: launch.book))` ⇒
    ///   **这个成员缺了 ⇒ 漫画阅读器连编都编不过** ⭐⭐⭐
    ///
    /// ⚠️ **与 `readerSession(for:)` 的差别只有一个**：会话类型不同（`MediaSession` vs `ReaderSession`）
    ///   ⇒ service / processor / shelf 全部复用 ⇒ **正文与目录走同一条链**（不重复请求站方）⭐⭐⭐
    func mediaSession(for book: LegadoEngineHost.BookModel) -> MediaSession {
        // ⭐⭐⭐ 同一本书 ⇒ 同一个会话（漫画页与宿主共享进度 ⇒ 不分叉）⭐⭐⭐
        if let existing = mediaSessions[book.bookUrl] { return existing }
        let source = sources.source(for: book.origin)
        // ⚠️⭐⭐⭐ **同样必须传 `images:`**（漫画的图走这里取 ⇒ 不传就永远转圈）⭐⭐⭐⭐⭐
        // ⭐⭐⭐ 【改造】本地书仓与文字会话同一份（2026-12-16 本地导入）⭐⭐⭐
        let service = BookContentService(source: source,
                                         environment: ChaiyueRuntime.environment,
                                         store: chapterStore,
                                         localBooks: LocalBooksBridge.store,
                                         images: images)
        let processor = ContentProcessor(rules: replaceRules, conversion: .none)
        let session = MediaSession(book: book, shelf: shelf, service: service, processor: processor)
        session.readingRecords = readingRecords
        session.autoAddToShelf = { true }
        mediaSessions[book.bookUrl] = session
        return session
    }

    /// 书源事件回调（`startRead` / `endRead` / 点击自定义按钮…）
    ///
    /// ⚠️ 柴阅里只有开了 `eventListener` 的源才会走到这里；
    ///   轻阅没有这条通道 ⇒ **只记一条日志**（不假装支持）⭐⭐⭐
    func callBack(_ event: SourceCallBackEvent, book: LegadoEngineHost.BookModel, chapter: LegadoEngineHost.ChapterModel?) {
        engineLog("[流光阅读器] 书源事件 \(event.rawValue) · 《\(book.name)》")
    }
}

// MARK: - 宿主

/// ⭐⭐⭐⭐⭐ **一次阅读会话的宿主对象** ⭐⭐⭐⭐⭐
///
/// 负责三件事：
///   ① 把轻阅的「书 / 目录 / 书源 / 书架进度」**镜像**进柴阅的仓（阅读器只认柴阅的仓）⭐⭐⭐
///   ② 造柴阅的 `AppModel`（= `ReaderContainer` 需要的 `@Environment(AppModel.self)`）⭐⭐⭐
///   ③ 退出时把进度**回写**回轻阅的书架（轻阅的书库才是主数据）⭐⭐⭐
@MainActor
final class ChaiyueReaderHost {

    /// 宿主侧的门面实现
    let library: ChaiyueHostLibrary
    /// 柴阅的 `AppModel`（阅读器的环境对象）
    let app: AppModel
    /// 柴阅的「打开阅读器」请求（**漫画模式没有它** ⇒ optional）⭐⭐⭐
    let launch: ReaderLaunch?
    /// ⭐⭐⭐⭐⭐ **这次开的是文字阅读器还是漫画阅读器**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
    ///   柴阅的两种页面走不同的 launch：文字走 `app.reader`、漫画走 `app.media` ⇒ 不能混 ⭐⭐⭐
    enum Mode {
        case text
        case comic
    }
    let mode: Mode
    /// 柴阅的书（漫画的 `MediaLaunch` 也要用它）
    let chaiyueBook: LegadoEngineHost.BookModel
    /// ⭐⭐⭐ **柴阅的阅读会话**（界面与宿主共用这一份 ⇒ 进度不分叉）⭐⭐⭐
    /// ⚠️ **漫画模式是 nil**（2026-11-26 · 漫画阅读器）⇒ 漫画用**另一个会话类型**
    ///   （柴阅的 `MediaSession`，由 `ComicReaderScreen` 通过 `app.library.mediaSession(for:)` 拿）⭐⭐⭐
    ///   ⇒ 两种模式的会话**不是一回事** ⇒ 不能共用一个非 optional 属性 ⭐⭐⭐
    let session: ReaderSession?
    // ⭐⭐⭐ **不再单独持 `ReaderModel`**（2026-11-26 · CI28 实证）⭐⭐⭐
    //   柴阅的 `ReaderModel` 是**包内 internal 类型** ⇒ 宿主看不见 ⇒ 报
    //   `cannot find type 'ReaderModel' in scope` ⭐⭐⭐
    //   ⇒ 而宿主要它只是为了读「当前读到第几章」⇒ **柴阅的 `ReaderModel` 每次翻页都会
    //     `session.updatePosition(...)`** ⇒ **直接读 `session.position` 就是实时的** ⭐⭐⭐
    //   ⇒ 少一个跨模块类型、少一份状态 ⇒ 更稳 ⭐⭐⭐

    /// 轻阅侧的书（用于回写进度）
    private let qiBook: QiBook
    /// 轻阅侧的章表（用于回写章名）
    private let qiChapters: [QiChapter]
    /// ⭐⭐⭐ **正章节下标 → 整表下标**（轻阅口径 → 柴阅口径）⭐⭐⭐
    private let plainToWhole: [Int]
    /// ⭐⭐⭐ **整表下标 → 正章节下标**（柴阅口径 → 轻阅口径）⭐⭐⭐
    private let wholeToPlain: [Int: Int]

    init(book: QiBook,
         chapters: [QiChapter],
         start: QiChapter?,
         source: QiBookSource?,
         libraryItems: [LibraryItem],
         progressIndex: Int,
         origin: CGRect? = nil,
         mode: Mode = .text) {
        self.mode = mode
        self.qiBook = book
        self.qiChapters = chapters
        // ⭐⭐⭐⭐⭐ **注入包内日志出口**（2026-11-28 · 真机「点开始阅读闪退」取证）⭐⭐⭐⭐⭐
        //   ⇒ 包内（柴阅阅读器）打的日志 ⇒ 落到宿主的「引擎日志」面板 ⇒ **App 内就能看**
        //     ⇒ 不需要用户去导 .ips ⇒ 下一轮就能定位到崩在哪一步 ⭐⭐⭐
        ChaiyueLogBridge.sink = { message in
            engineLog("[流光阅读器] \(message)")
        }
        engineLog("[流光阅读器] 准备 host · 书=\(book.name) · 目录=\(chapters.count) 章 · 模式=\(mode) · 轻阅进度=\(progressIndex)")
        self.library = ChaiyueHostLibrary()
        engineLog("[流光阅读器] host 的仓已建（书架/书源/章节缓存/图片缓存）")

        // ── ① 书源：轻阅的源 → 柴阅的源（写进柴阅的书源仓）─────────────
        //    ⚠️ 必须先写进去 ⇒ 阅读页的「登录」按钮（`sources.source(for:)`）才认得这个源 ⭐⭐⭐
        if let source, let converted = ChaiyueReaderAdapter.source(source) {
            library.sources.importSources([converted])
        }

        // ── ② 目录：轻阅的目录 → 柴阅的目录（预写进章节缓存）─────────────
        //    ⚠️ **为什么要预写**：柴阅的 `ReaderSession.open()` 会自己去取目录
        //      （`service.chapters(for:refresh:false)` ⇒ 缓存优先）
        //      ⇒ 轻阅详情页**已经取过一次**了 ⇒ 预写进缓存 ⇒ 阅读器直接命中缓存
        //      ⇒ **不重复请求站方**（省一次流量，也避免两次目录不一致）⭐⭐⭐
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: book.cleanBookUrl)
        if !converted.all.isEmpty {
            library.chapterStore.saveChapters(converted.all, bookUrl: book.cleanBookUrl)
        }
        // ⭐⭐⭐ 两套下标口径的换算表（轻阅正章节 ↔ 柴阅整表）⭐⭐⭐
        plainToWhole = converted.plainIndexes
        var inverse: [Int: Int] = [:]
        for (plain, whole) in converted.plainIndexes.enumerated() { inverse[whole] = plain }
        wholeToPlain = inverse

        // ── ③ 书架镜像：轻阅书库 → 柴阅书架仓（阅读器要读进度 / 书签）──
        //    ⚠️⚠️ **已存在的条目不许覆盖它的进度** ⭐⭐⭐：
        //      柴阅阅读时把进度写进**柴阅的**书架仓 ⇒ 万一 App 被杀（没回写）
        //      ⇒ 柴阅那份更新、App 那份旧 ⇒ 这次镜像若用 App 的旧值覆盖 ⇒ **用户的阅读位置丢了** ⭐⭐⭐
        //      ⇒ 所以：**书架仓里已有的进度优先** ⇒ 只有新书才用轻阅的进度播种 ⭐⭐⭐
        for item in libraryItems {
            // ⚠️ 轻阅的 `lastChapterIndex` 是**正章节下标** ⇒ 换算成柴阅的整表下标 ⭐⭐⭐
            // ⚠️⭐⭐⭐ **[改造] 换算失败一律回 0，绝不落原值**（2026-11-28）⭐⭐⭐
            //   ⇒ 柴阅的书架仓是**持久化到磁盘**的 ⇒ 一个越界章号落进去 ⇒
            //     ⇒ 下次打开这本书时 `startIndex` 直接越界 ⇒ **反复毒化** ⇒ 每次点都崩 ⭐⭐⭐
            //   ⇒ 兜底 0 = 回到第一章（安全）⇒ 比「越界 ⇒ 空白页/崩」好得多 ⭐⭐⭐
            let whole = plainToWhole[safe: item.lastChapterIndex] ?? 0
            // ⚠️ 书架镜像只为了**进度**，形态用不上 ⇒ `sourceType` 传 0（拿不到那本书的书源对象）⭐⭐⭐
            var mirrored = ChaiyueReaderAdapter.book(item.book, sourceName: item.book.sourceName,
                                                      chapterIndex: whole)
            // ⚠️ **轻阅的 `Book` 模型没有「总章节数」字段**（CI28：`has no member 'totalChapterNum'`）
            //   ⇒ 柴阅的 `totalChapterNum` 留 0 ⇒ 柴阅自己拉完目录会填 ⭐⭐⭐
            if let stored = library.shelf.book(mirrored.bookUrl) {
                // ⚠️ 保留书架仓里的进度（可能是上次没写回 App 的新进度）⭐⭐⭐
                mirrored.durChapterIndex = stored.durChapterIndex
                mirrored.durChapterPos = stored.durChapterPos
                mirrored.durChapterPage = stored.durChapterPage
                mirrored.durChapterTitle = stored.durChapterTitle
            }
            library.shelf.add(mirrored)
        }

        // ── ④ 起始章号 ────────────────────────────────────────────────
        //    ⚠️ 柴阅的 `durChapterIndex` 是**整表（含卷）的下标** ⭐⭐⭐
        //      ⇒ 我们传的 `start` 是「正文章」⇒ 要换算成整表下标 ⇒ 不能直接用 ✗⭐⭐⭐
        var startIndex = -1
        if let start {
            // 显式选了某一章（详情页目录里点的）⇒ 以它为准 ⭐⭐⭐
            let plainList = chapters.filter { !$0.isVolume }
            if let plainIndex = plainList.firstIndex(where: { $0.url == start.url }),
               let wholeIndex = converted.plainIndexes[safe: plainIndex] {
                startIndex = wholeIndex
            }
        }
        if startIndex < 0 {
            // ⚠️⭐⭐⭐ **[改造] 轻阅自己的进度优先**（2026-11-28）⭐⭐⭐
            //   ⇒ 轻阅的书库才是**主数据**（柴阅的进度每次退出阅读器都会写回轻阅）
            //   ⇒ 而柴阅书架仓里那份是**镜像/旧值** ⇒ 优先用它 ⇒ 「开始阅读」会停在错误的章 ⭐⭐⭐
            //   ⇒ 轻阅的 `lastChapterIndex` 是「正章节下标」⇒ 必须换算成整表下标 ⭐⭐⭐
            startIndex = plainToWhole[safe: progressIndex] ?? -1
        }
        if startIndex < 0 {
            // 没显式选、也没轻阅进度 ⇒ 用**书架仓里的**（崩溃保护：上次没写回 App 也不丢位置）⭐⭐⭐
            // ⚠️⭐⭐⭐ **必须夹紧**（2026-11-28）⭐⭐⭐
            //   ⇒ 柴阅书架仓是**持久化**的 ⇒ 里面可能是**越界/脏**章号（换源后目录变短、旧版遗留）
            //   ⇒ 越界 ⇒ `durChapterIndex` 越界 ⇒ 柴阅那边指针越界 ⇒ **空白页甚至崩** ⭐⭐⭐
            let stored = library.shelf.book(book.cleanBookUrl)?.durChapterIndex ?? -1
            startIndex = chapters.indices.contains(stored) ? stored : -1
        }
        // ⚠️ 最后一道夹紧：起始章号必须在合法范围内（2026-11-28）
        if !chapters.indices.contains(startIndex) { startIndex = chapters.isEmpty ? -1 : 0 }
        engineLog("[流光阅读器] 起始章号 = \(startIndex)（整表口径，共 \(chapters.count) 章）")

        // ── ⑤ 书：轻阅的书 → 柴阅的书（带上进度）──────────────────────
        //    ⚠️ **必须是 `var`**：下面还要写 `totalChapterNum` / `durChapterTitle`（CI28 实锤）⭐⭐⭐
        // ⚠️⭐⭐⭐ **形态（文字/漫画/听书/短剧）由【书源类型】决定**（柴阅 `BookParsers`：`book.type = source.bookSourceType`）
        //   ⇒ 这里把**书源类型**一起搬进柴阅的书 ⇒ 柴阅的 `mediaKind(sourceType:)` 才判得出漫画 ⭐⭐⭐
        var chaiyueBook = ChaiyueReaderAdapter.book(book, sourceName: source?.bookSourceName ?? book.sourceName,
                                                     chapterIndex: startIndex,
                                                     sourceType: source?.bookSourceType ?? 0)
        chaiyueBook.totalChapterNum = chapters.filter { !$0.isVolume }.count
        if startIndex >= 0, startIndex < chapters.count {
            chaiyueBook.durChapterTitle = chapters[startIndex].title
        }
        // ⚠️⚠️⚠️ **别把【章内位置】抹掉**（2026-12-12 真机「书架的书不保存阅读进度」）⭐⭐⭐
        //   ⇒ `chaiyueBook` 是**新建**的对象 ⇒ `durChapterPos`（漫画=图片序号 / 文字=章内偏移）= 0
        //   ⇒ 盖上去 ⇒ **漫画每次都回到那一话第 1 张图、文字每次回到章首** ⇒ 「不保存进度」⭐⭐⭐⭐⭐
        //   ⇒ 只有**章变了**才清零（换了章 ⇒ 章内位置本就没有意义）⭐⭐⭐
        //   ⇒ 柴阅的 `durChapterPos` 就是它自己恢复位置用的那个量 ⇒ 沿用它最准 ⭐⭐⭐
        // ⚠️⚠️⚠️ **章内位置：优先用【我们自己书库】存的那份**（2026-12-13 真机「文字还是只能存到第几章」）⭐⭐⭐⚠️
        //   ⇒ 我们退出时把「章号 + 章内位置」**一起**写进 `readChapters[chapter.url]` ⭐⭐⭐
        //   ⇒ 而柴阅那份（`durChapterPos`）在 **App 被杀 / 没走完退出流程** 时是旧的
        //     ⇒ 章号对不上 ⇒ 位置被丢掉 ⇒ 「章对了、位置没了」⭐⭐⭐⭐⭐
        //   ⇒ 所以：**先取我们自己的**，没有再取柴阅的（且章号要一致）⭐⭐⭐
        //   ⇒ ⚠️ 漫画那边柴阅自己写图序号 ⇒ 一样能用（用户实测漫画已能续上）⭐⭐⭐
        var restoredPos = 0
        var haveOwnPos = false
        if startIndex >= 0 {
            let startURL = qiChapters[safe: startIndex]?.url ?? ""
            if !startURL.isEmpty,
               let mine = libraryItems.first(where: { $0.book.id == book.id })?.readChapters[startURL] {
                restoredPos = mine
                haveOwnPos = true
            }
        }
        // ⚠️⚠️ **只有【没记录】才退回柴阅那份**（2026-12-13 真机「保存的位置不对」）⭐⭐⭐
        //   ⇒ 我们显式存了 0（上次就在章首退出）也是有效记录 ⇒ 不许被柴阅的旧偏移盖回去 ⭐⭐⭐
        if !haveOwnPos, restoredPos <= 0,
           let stored = library.shelf.book(chaiyueBook.bookUrl), stored.durChapterIndex == startIndex {
            restoredPos = stored.durChapterPos
        }
        if restoredPos > 0 { chaiyueBook.durChapterPos = restoredPos }
        engineLog("[流光阅读器] 恢复位置 · 起始章=\(startIndex) · 章内偏移=\(restoredPos) · 有自己的记录=\(haveOwnPos)")
        // ⭐⭐⭐⭐⭐ **网页主题页码：退出记住「第几章第几页」⇒ 重进直接翻到那一页**（build 1061）⭐⭐⭐
        //   · 和章内偏移一样：**优先用我们自己书库**的 readPages（chapter.url -> 页号，1 起）
        //   · 没有记录才退回柴阅书架仓的 durChapterPage（且章号要一致）
        var restoredPage = 0
        if startIndex >= 0 {
            let pageURL = qiChapters[safe: startIndex]?.url ?? ""
            if !pageURL.isEmpty,
               let page = libraryItems.first(where: { $0.book.id == book.id })?.readPages?[pageURL], page > 0 {
                restoredPage = page
            }
        }
        if restoredPage <= 0, let stored = library.shelf.book(chaiyueBook.bookUrl),
           stored.durChapterIndex == startIndex, stored.durChapterPage > 0 {
            restoredPage = stored.durChapterPage
        }
        if restoredPage > 0 { chaiyueBook.durChapterPage = restoredPage }
        engineLog("[流光阅读器] 恢复页码 · 首页码=\(restoredPage)")
        // ⚠️ 这一本要**盖掉**镜像值（它带着刚算出来的起始章号）⭐⭐⭐
        library.shelf.add(chaiyueBook)

        // ── ⑥ 柴阅的 AppModel（阅读器的环境）────────────────────────────
        // ⚠️⭐⭐⭐ **这里曾经是 build335 闪退的现场**（真机 .ips）：`AppModel.init` 的默认参数
        //   会构造 `LocalVoiceStore()` ⇒ 语音包下载器 ⇒ 它的后台队列上的隔离擦除 thunk 炸 ⭐⭐⭐
        // ⇒ **build337 已把它改成懒加载**（`app.voiceStore` 第一次用到才造）⭐⭐⭐
        // ⇒ 这两条日志是为了**万一还崩**，能一眼看出崩在不在 AppModel 构造里 ⭐⭐⭐
        engineLog("[流光阅读器] 造 AppModel（默认参数里已不含语音包下载器）…")
        app = AppModel(library: library)
        engineLog("[流光阅读器] AppModel 已建")
        self.chaiyueBook = chaiyueBook
        // ⚠️ 用柴阅的 `openReader` 而不是自己造 `ReaderLaunch`：
        //   · 它会按**书架里的最新记录**取书（带进度）⇒ 不会丢掉「读到哪了」⭐⭐⭐
        //   · 它把 `app.reader` 置位 ⇒ 宿主靠 `app.reader == nil` 感知「阅读器被关掉了」
        //     （柴阅的 `ReaderContainer.close()` 调 `app.closeReader()` ⇒ 置 nil）⭐⭐⭐
        // ⚠️⭐⭐⭐ **漫画模式走另一条 launch**（`app.media`，不是 `app.reader`）⭐⭐⭐⭐⭐
        //   柴阅的听书/漫画/短剧是**独立的媒体页**（`MediaLayer` 观察 `app.media`）⇒
        //   ⇒ 漫画模式**不能**置 `app.reader`（那是文字阅读器的信号）⭐⭐⭐
        switch mode {
        case .text:
            app.openReader(chaiyueBook)
            // ⭐⭐⭐⭐⭐ **把详情页封面的位置喂给柴阅的开书动画**（2026-12-06 用户：「打开书本一样的动画」）⭐⭐⭐⭐⭐
            //   柴阅的 ReaderContainer.start() 用 launch.origin 播「封面绕左边缘翻开 + 正文页从封面放大到全屏」
            //   ⚠️ 以前这里 origin 恒为 nil ⇒ 只播 0.38 秒淡入 ⇒ 看着像「闪一下就进去了」⭐⭐⭐
            //   ⚠️ coverKey 不给：app.coverFrames 是包内 internal（宿主写不了）⇒ 合书时 close() 回退用 launch.origin ⭐⭐⭐
            if let origin {
                app.reader = ReaderLaunch(book: app.reader?.book ?? chaiyueBook, origin: origin, coverKey: nil)
            }
            launch = app.reader ?? ReaderLaunch(book: chaiyueBook, origin: nil, coverKey: nil)
        case .comic:
            app.media = MediaLaunch(book: chaiyueBook, kind: .comic, origin: origin)
            launch = nil
        }

        // ── ⑦ 会话 ───────────────────────────────────────────────────
        //    ⭐⭐⭐ **会话必须先由宿主建好**（`readerSession(for:)` 内部会缓存）
        //      ⇒ 柴阅的 `ReaderContainer` 随后调 `app.library.readerSession(for:)` 拿到的
        //        **就是这一份** ⇒ 界面与宿主共用一个会话 ⇒ 进度不分叉 ⭐⭐⭐
        //      ⇒ 宿主不再另造 `ReaderModel`（包内 internal ⇒ 宿主看不见；而且位置本来就在会话里）⭐⭐⭐
        // ⚠️⭐⭐⭐ **按模式造会话**（CI 45836279240 实锤：`launch` 是 optional ⇒ 漫画模式取不到）⭐⭐⭐
        //   · 文字模式 ⇒ `ReaderSession`（柴阅的 `ReaderContainer` 会通过
        //     `app.library.readerSession(for:)` 拿**同一份** ⇒ 进度不分叉）⭐⭐⭐
        //   · 漫画模式 ⇒ **不造** ⇒ 漫画页自己走 `mediaSession(for:)`（柴阅原版就是那么做的）⭐⭐⭐
        switch mode {
        case .text: session = library.readerSession(for: chaiyueBook)
        case .comic: session = nil
        }
    }

    // MARK: - AI 本章小结（2026-12-24 用户：「等的时间把后续的功能也做了」）

    /// 「更多 → AI 本章小结」点下来 ⇒ 取**当前章**正文交给 `AISummaryCenter` 弹面板
    /// ⚠️ 取不到（漫画模式 / 目录没就绪 / 本章还在加载 / 没正文）⇒ 面板只提示一句（**不到 AI**），不弹空请求 ⭐⭐⭐
    @MainActor
    func requestChapterSummary() {
        guard let session else {
            AISummaryCenter.shared.notice("漫画没有本章小结")
            return
        }
        let index = session.position.chapterIndex
        guard session.chapters.indices.contains(index) else {
            AISummaryCenter.shared.notice("目录还没就绪，稍后再试")
            return
        }
        guard let text = session.text(of: index) else {
            AISummaryCenter.shared.notice("本章还在加载，稍后再试")
            return
        }
        let plain = text.plainContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plain.isEmpty else {
            AISummaryCenter.shared.notice("本章没有正文可总结")
            return
        }
        let chapterTitle = session.chapters[index].title
        engineLog("[AI 小结] 请求 · 《\(session.book.name)》· \(chapterTitle) · \(plain.count) 字")
        // ⭐ 章节摘要时间线（2026-12-26「全做」P2）：告诉面板这本书的 bookUrl ⇒ 生成成功会存进时间线
        AISummaryCenter.shared.bookUrl = session.book.bookUrl
        AISummaryCenter.shared.request(book: session.book.name, chapter: chapterTitle, text: plain)
    }

    // MARK: - 回写

    /// ⭐⭐⭐ **退出阅读：把进度回写回轻阅的书架** ⭐⭐⭐
    ///
    /// ⚠️ 柴阅把进度写进了**它自己的**书架仓 ⇒ 轻阅的书库看不到 ⇒ 必须搬回来 ⭐⭐⭐
    /// - Returns: 读到的章下标（**正章节下标**，轻阅口径；-1 = 没读到）
    @discardableResult
    func writeBackProgress(to libraryStore: LibraryStore?) -> Int {
        guard let libraryStore else { return -1 }
        let stored = library.shelf.book(qiBook.cleanBookUrl)
        // ⚠️ 位置以**会话里的实时位置**为准（界面翻到哪就是哪）
        //   ⇒ 柴阅的 `ReaderModel` 每次翻页都调 `session.updatePosition(...)` ⇒ 会话位置就是实时的 ⭐⭐⭐
        //   ⇒ 书架仓那份是 `ReaderSession.saveProgress()` 写的副本，做兜底 ⭐⭐⭐
        // ⚠️⭐⭐⭐ **漫画模式另算**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
        //   漫画的进度由柴阅的 **`MediaSession.save()`** 直接写进**书架仓**
        //   （`shelf.saveProgress(bookUrl:chapterIndex:chapterPos:…)`）⇒ **读书架仓就是实时的** ⭐⭐⭐
        //   ⇒ 而且漫画的 `position` 是**图片序号**、不是章号 ⇒ 绝不能用它当章下标 ⭐⭐⭐
        let live: Int
        switch mode {
        case .text: live = session?.position.chapterIndex ?? -1
        case .comic: live = stored?.durChapterIndex ?? -1
        }
        let whole = live >= 0 ? live : (stored?.durChapterIndex ?? -1)
        guard whole >= 0 else { return whole }
        // ⚠️⚠️ **口径换算**：柴阅给的是「整表下标（含卷）」，轻阅的 `lastChapterIndex`
        //   是「正章节下标」（老阅读器存的）⇒ 不换算 ⇒ 书架上会显示成错乱的章号 ⭐⭐⭐
        let plain = wholeToPlain[whole] ?? whole
        let title = stored?.durChapterTitle ?? qiChapters[safe: whole]?.title ?? ""
        // ⭐⭐⭐⭐⭐ **章内位置也搬回轻阅的书库**（2026-12-12 / 13）⭐⭐⭐⭐⭐
        //   文字 = **会话里的实时偏移**（`session.position.offset`）⇒ 最准（柴阅那份可能在被杀时没写回）⭐⭐⭐
        //   漫画 = **图序号**（柴阅的 `MediaSession` 实时写进它的书架仓 ⇒ 读它那份）⭐⭐⭐
        let pos: Int
        switch mode {
        case .text: pos = session?.position.offset ?? stored?.durChapterPos ?? 0
        case .comic: pos = stored?.durChapterPos ?? 0
        }
        // ⭐ build 1061：网页主题的「左下角页码」（普通主题 nil ⇒ 0 ⇒ 清掉旧页号）
        let page: Int
        switch mode {
        case .text: page = session?.position.page ?? 0
        case .comic: page = 0
        }
        let url = qiChapters[safe: whole]?.url ?? ""
        engineLog("[流光阅读器] 回写进度 · 章=\(plain)(整表\(whole)) · 章内偏移=\(pos) · 页码=\(page) · 模式=\(mode)")
        libraryStore.saveProgress(bookID: qiBook.id, chapterIndex: plain, ratio: 0, chapterTitle: title,
                                  chapterPos: pos, chapterURL: url, chapterPage: page)
        return plain
    }
}

// MARK: - 小工具

/// ⚠️ **文件私有**（不给整个 App 加扩展 ⇒ 以后别的模块想加同名扩展也不会撞）⭐⭐⭐
private extension Array {
    /// 安全下标（柴阅的目录是「整表（含卷）」，轻阅的章表口径不同 ⇒ 换算时越界很常见）⭐⭐⭐
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
