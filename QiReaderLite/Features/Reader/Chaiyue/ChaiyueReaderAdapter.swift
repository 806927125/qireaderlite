import Foundation
import LegadoEngine

// ⚠️⚠️⚠️ **本文件【故意不 import ChaiyueReader】** ⭐⭐⭐：
//   `import ChaiyueReader` 会把柴阅的 `Book` / `BookSource` 一起带进来，
//   而宿主 App 侧**同名**（`Core/Book.swift`）⇒ 两个模块都有 ⇒ 裸写类型名就可能「ambiguous」⭐⭐⭐
//   ⇒ 所以：**需要柴阅类型的地方一律用 `LegadoEngineHost.*` 别名**（`LegadoEngine` 模块再导出一次）
//     ⇒ 需要引用**我们自己的** `Book` / `Chapter` / `BookSource` 的文件（要 import ChaiyueReader 的那些）
//     ⇒ 用下面这三个别名（定义在本文件 ⇒ 本文件不 import ChaiyueReader ⇒ 解析到的一定是宿主自己的）⭐⭐⭐

/// 宿主自己的书（`Core/Book.swift`）
typealias QiBook = Book
/// 宿主自己的章（`Core/Book.swift`）
typealias QiChapter = Chapter
/// 宿主自己的书源（`Core/BookSource.swift`）
typealias QiBookSource = BookSource

// ⭐⭐⭐⭐⭐ **轻阅 → 柴阅 的模型适配层**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么必须有这一层** ⭐⭐⭐：
//   轻阅的模型（`Core/Book.swift`）与柴阅的模型（`ChaiyueModels`）**同源但不是同一个类型**：
//     · 我们的 `Book`       ⇒ 柴阅 `ChaiyueModels.Book`
//     · 我们的 `Chapter`    ⇒ 柴阅 `ChaiyueModels.BookChapter`
//     · 我们的 `BookSource` ⇒ 柴阅 `ChaiyueModels.BookSource`
//   ⇒ 老阅读器（`Features/Reader/Paging/` 那一整套 + WebView 阅读页）是**自己排版、自己拉正文**的，
//     所以它只认我们自己的模型；
//   ⇒ 柴阅阅读器（`ChaiyueReader`）走的是柴阅的权威链路：
//       `BookContentService` → `ContentProcessor` → `ReaderSession` → `ReaderModel` → `ReaderKit` 排版
//     ⇒ **必须把我们的模型翻译成柴阅的模型**，否则接不上 ⭐⭐⭐
//
// ⭐⭐⭐ **命名纪律（血坑预防）** ⭐⭐⭐：
//   轻阅 App 侧已经有 `Book` / `Chapter` / `BookSource` 三个类型，
//   而 `import ChaiyueReader` 会把柴阅的**同名类型**也带进来（`@_exported import`）
//   ⇒ 两个模块都导出 `Book` ⇒ **裸写 `Book` 会「ambiguous for type lookup」编译错** ⭐⭐⭐
//   ⇒ 所以这里**一律用 `LegadoEngineHost.*` 这组别名**（`LegadoEngine` 模块把柴阅模型再导出了一次）
//     ⇒ 名字唯一 ⇒ 永远不会撞 ⭐⭐⭐
enum ChaiyueReaderAdapter {

    // MARK: - 形态判定（2026-12-21 · 视频源）

    /// ⭐⭐⭐⭐⭐ **这本书是不是视频**（宿主侧判定）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么要在宿主补这一条** ⭐⭐⭐⭐⭐：
    ///   柴阅的 `Book.mediaKind(sourceType:)` 的 `switch type` 只认 **1 音频 / 2 图片 / 3 视频**，
    ///   **没有 4** ⇒ **视频书源（`bookSourceType = 4`）会落 `.text`** ⇒ 走**文字阅读器**
    ///   ⇒ 表现为「进正文是站方网页（英文）」+「点视频链接跳系统浏览器」⭐⭐⭐
    ///   ⇒ 禁漫/黄果当年正是因此**故意写 `book.type = 4` 绕开**（源改造说明原文，见 docs/视频源适配手册.md）⭐⭐⭐
    /// ⇒ 现在有了内置视频播放页 ⇒ **可以在宿主侧把这层绕过撤销** ⭐⭐⭐
    static func isVideo(_ book: Book, sourceType: Int?, contentType: Int = 0) -> Bool {
        let model = Self.book(book, sourceName: "", sourceType: sourceType ?? 0, contentType: contentType)
        let kind = model.mediaKind(sourceType: sourceType)
        if kind == .text, sourceType == 4 { return true }   // 视频书源（书源类型 4）
        return kind == .video
    }

    /// ⭐⭐⭐ build 1084：**这本书是不是听书（音频书源）**（宿主侧判定）
    ///   来源两路：① 站方目录脚本按设备写 `book.type = 1`（大灰狼「听书」tab：iOS ⇒ 1 音频）
    ///            ② 书源类型 = 1（音频书源）
    ///   ⇒ 只会走宿主自建的听书播放页（SourceAudioScreen）⭐⭐⭐
    static func isAudio(_ book: Book, sourceType: Int?, contentType: Int = 0) -> Bool {
        let model = Self.book(book, sourceName: "", sourceType: sourceType ?? 0, contentType: contentType)
        return model.mediaKind(sourceType: sourceType) == .audio
    }

    // MARK: - 书籍

    /// ⭐⭐⭐ **我们的书 → 柴阅的书** ⭐⭐⭐
    ///
    /// ⚠️ **`bookUrl` 必须用 `cleanBookUrl`**（规范化过）：
    ///   柴阅的 `Book.id` 就是 `bookUrl`，而章��缓存（`ChapterStore`）也是按 `bookUrl` 分目录的
    ///   ⇒ 详情页拿到的原始 URL 与规范化后的 URL 不一致 ⇒ 缓存会分叉 ⇒ 每章都重新下载 ⭐⭐⭐
    ///
    /// - Parameters:
    ///   - b: 轻阅的书
    ///   - sourceName: 书源名（我们的 `Book.sourceName` 常常是空的 ⇒ 用源仓里的名字兜底）
    ///   - chapterIndex: 起始章号（-1 = 不知道 ⇒ 用 0）
    static func book(_ b: Book, sourceName: String = "", chapterIndex: Int = -1,
                     sourceType: Int = 0, contentType: Int = 0) -> LegadoEngineHost.BookModel {
        // ⭐⭐⭐ **柴阅的 `Book` 没有无参 init**（它的 designated init 第一个参数是 `bookUrl`）
        //   ⇒ `BookModel()` 会报「missing argument for parameter 'bookUrl'」（CI28 实锤）⭐⭐⭐
        var book = LegadoEngineHost.BookModel(bookUrl: b.cleanBookUrl.isEmpty ? b.bookUrl : b.cleanBookUrl)
        book.bookUrl = b.cleanBookUrl.isEmpty ? b.bookUrl : b.cleanBookUrl
        book.origin = b.origin
        book.originName = sourceName.isEmpty ? b.sourceName : sourceName
        book.name = b.name
        book.author = b.author
        book.kind = empty(b.kind)
        book.intro = empty(b.intro)
        book.coverUrl = empty(b.cleanCover)
        book.tocUrl = b.tocUrl
        book.wordCount = empty(b.wordCount)
        book.latestChapterTitle = empty(b.lastChapter)
        // ⭐⭐⭐⭐⭐ **【新增】内容形态（漫画判定用）**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
        //   ⚠️ **形态由【书源类型】决定，不是站方标的 type** ⭐⭐⭐
        //     柴阅的 `BookParsers.swift` 里明明白白写着 `book.type = source.bookSourceType`
        //     （解析详情时就把 `type` 设成书源类型）⇒ 而 `BookSourceType` 是
        //       **0 文字 / 1 音频 / 2 图片（漫画）/ 3 文件**（柴阅 `ChaiyueModels/BookSource.swift`）⭐⭐⭐
        //   ⇒ 所以宿主这边也要**把书源类型搬进柴阅的 `Book.type`** ⇒
        //     `Book.mediaKind(sourceType:)` 才会判成 `.comic` ⇒ **判定只剩柴阅那一份真相** ⭐⭐⭐
        //   ⇒ ⚠️ 以前这个字段在宿主↔引擎的往返里被丢了 ⇒ 柴阅永远以为是文字书 ⇒ 漫画打不开 ⭐⭐⭐
        // ⭐⭐⭐⭐⭐ **形态三路取一**（2026-11-26 · 漫画 A 路 + B 路）⭐⭐⭐⭐⭐
        //   ① `contentType` 站方**目录脚本**写的 `book.type`（聚合源按设备写形态的正规渠道）⭐⭐⭐
        //   ② `sourceType`  **书源类型**（`BookSourceType`：0文字/1音频/**2图片**/3文件）⭐⭐⭐
        //   ③ `b.mediaType` 宿主书里已有的形态（书架里存过的书 ⇒ 兜底）⭐⭐⭐
        book.type = contentType != 0 ? contentType : (sourceType != 0 ? sourceType : b.mediaType)
        if chapterIndex >= 0 {
            book.durChapterIndex = chapterIndex
        }
        return book
    }

    /// ⭐⭐⭐⭐⭐ 柴阅的书 → 轻阅的书（build 1036 · 阅读器内换源面板用）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 只搬**阅读器能看到/用到的字段**（书名/作者/源/封面/字数/目录地址…）
    ///   不搬 raw（那是站方原始字段，只有详情/目录请求用；换源面板只需要「比书名作者」）
    static func qiBook(_ b: LegadoEngineHost.BookModel) -> Book {
        var book = Book(origin: b.origin, bookUrl: b.bookUrl, name: b.name)
        book.author = b.author
        book.intro = b.intro ?? ""
        book.kind = b.kind ?? ""
        book.coverUrl = b.coverUrl ?? ""
        book.wordCount = b.wordCount ?? ""
        book.lastChapter = b.latestChapterTitle ?? ""
        book.tocUrl = b.tocUrl
        book.sourceName = b.originName
        book.detailLoaded = true
        return book
    }

    /// ⭐⭐⭐ **我们的章 → 柴阅的章** ⭐⭐⭐
    ///
    /// ⚠️ **`index` 必须是「全书连续序号」**（含卷）—— 柴阅的 `ReaderSession` 用它当数组下标
    ///   ⇒ 我们的 `Chapter.index` 来自目录解析（**可能带卷**）⇒ 直接搬会错位 ⇒
    ///   ⇒ 这里**重排一遍**：按顺序给每一章（含卷）编号 ⭐⭐⭐
    static func chapter(_ c: Chapter, index: Int, bookUrl: String) -> LegadoEngineHost.ChapterModel {
        var chapter = LegadoEngineHost.ChapterModel()
        chapter.url = c.url
        chapter.title = c.title
        chapter.index = index
        chapter.isVolume = c.isVolume
        chapter.isVip = c.isVip
        chapter.isPay = c.isPay
        chapter.tag = empty(c.tag)
        chapter.bookUrl = bookUrl
        return chapter
    }

    /// ⚠️ **柴阅的 `nilIfEmpty` 是 internal** ⇒ 宿主看不到 ⇒ 这里自己写一个 ⭐⭐⭐
    private static func empty(_ s: String) -> String? {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : s
    }

    /// ⭐⭐⭐ **柴阅的目录 → 我们的目录**（build 1073 · 离线开书兜底）⭐⭐⭐
    ///
    /// 盘上的目录缓存（`ChapterStore.loadChapters`）存的是柴阅的 `BookChapter` ⇒ 转回宿主 `Chapter`。
    /// 下标口径：缓存里的 `index` 就是整表下标（含卷）⇒ 原样搬回。
    static func qiChapters(_ list: [LegadoEngineHost.ChapterModel]) -> [Chapter] {
        list.map { c in
            var chapter = Chapter(url: c.url, title: c.title, index: c.index)
            chapter.isVolume = c.isVolume
            chapter.isVip = c.isVip
            chapter.isPay = c.isPay
            chapter.tag = c.tag ?? ""
            return chapter
        }
    }

    /// ⭐⭐⭐ **我们的整张目录 → 柴阅的目录** ⭐⭐⭐
    ///
    /// ⚠️⚠️ **章号必须连续且从 0 开始**（含卷章）⭐⭐⭐：
    ///   柴阅的 `ReaderSession.chapters` 是**数组**，`position.chapterIndex` 是**下标**
    ///   ⇒ 我们的 `BookCatalog.plain`（过滤掉卷）**不能直接用** ⇒ 会整体错位 ⭐⭐⭐
    ///
    /// ⚠️ **两套下标口径**（换算必须走这里，否则进度会错位）⭐⭐⭐：
    ///   宿主 `LibraryItem.lastChapterIndex` = **正章节下标**（老阅读器存的）
    ///   柴阅 `Book.durChapterIndex` / `session.position.chapterIndex` = **整表下标**（含卷）
    ///
    /// - Returns: (整表, 正章节 → 整表 的下标表)
    static func chapters(_ list: [Chapter], bookUrl: String) -> (all: [LegadoEngineHost.ChapterModel], plainIndexes: [Int]) {
        var all: [LegadoEngineHost.ChapterModel] = []
        var plainIndexes: [Int] = []
        for (i, c) in list.enumerated() {
            all.append(chapter(c, index: i, bookUrl: bookUrl))
            if !c.isVolume { plainIndexes.append(i) }
        }
        return (all, plainIndexes)
    }

    // MARK: - 书源

    /// ⭐⭐⭐⭐⭐ **我们的书源 → 柴阅的书源** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **必须复用引擎那套 JSON 往返，别自己写字段映射** ⭐⭐⭐：
    ///   轻阅的 `BookSource` 与柴阅的 `BookSource` **字段名一一对应**（都是 Legado 语义）
    ///   ⇒ 用 `JSONEncoder` / `JSONDecoder` 往返一次就是**逐字一致**的转换 ⭐⭐⭐
    ///   ⇒ 而手写映射 = 几十个字段 = 漏一个字段就少一条规则 ⇒ 站方行为跟柴阅不一致 ⇒ **不能这么干** ⭐⭐⭐
    ///   ⇒ 引擎侧 `LegadoEngineBackend.parseSource` 用的就是这个往返 ⇒ **同一个语义** ⭐⭐⭐
    ///
    /// ⚠️ **必须先剥掉 `__` 前缀的内部键**（`__variables` / `__variable` / `__loginInfo` …）：
    ///   那是宿主注入引擎的内部通道，柴阅的模型不认识 ⇒ 解码会失败 ⭐⭐⭐
    static func source(_ s: BookSource) -> LegadoEngineHost.Source? {
        // ① 走宿主模型自身的 JSON（源仓里已用 `SourceRawArchive` 补过 loginUi / jsLib）
        if let data = try? AppEncoder.encode(s),
           let parsed = try? JSONDecoder().decode(LegadoEngineHost.Source.self, from: data) {
            return parsed
        }
        // ② 兜底：直接从原始 JSON 存档解（宿主模型的某些字段可能编不回去）
        if let raw = SourceRawArchive.raw(for: s.bookSourceUrl) {
            var clean: [String: Any] = [:]
            for (k, v) in raw where !k.hasPrefix("__") { clean[k] = v }
            if JSONSerialization.isValidJSONObject(clean),
               let data = try? JSONSerialization.data(withJSONObject: clean),
               let parsed = try? JSONDecoder().decode(LegadoEngineHost.Source.self, from: data) {
                return parsed
            }
        }
        return nil
    }
}
