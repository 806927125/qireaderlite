import Foundation

// MARK: - 书籍

struct Book: Codable, Identifiable, Hashable {
    /// 全局唯一：`来源URL::书籍URL`
    /// ⚠️ 列表渲染靠它做 ForEach 的 id，重复会直接让 SwiftUI 抛异常闪退。
    /// 只用 origin+bookUrl 不够：规则没抽到 bookUrl 时整页书的 id 全一样。
    var id: String { "\(origin)??\(bookUrl)??\(name)??\(author)" }

    var origin: String          // 来自哪个书源（bookSourceUrl）
    var bookUrl: String
    var name: String
    var author: String = ""
    var intro: String = ""
    var kind: String = ""
    /// ⭐⭐⭐ **分组**（站方的 `ruleBookInfo.group` / `category`）
    /// ⚠️ 2026-10-25 真机：详情页那格「分组」之前**硬编码「未分组」** ⇒ 现在取站方真值 ⭐⭐⭐
    var group: String = ""
    var lastChapter: String = ""
    var coverUrl: String = ""
    var wordCount: String = ""
    var tocUrl: String = ""
    var sourceName: String = ""
    /// ⭐⭐⭐ **列表项的【原始字段】**（2026-10-22 真机）
    ///   站方 jsLib 生成 `data:;base64,<载荷>` 时要读 **book.book_id** 之类
    ///   ⇒ 宿主原先只送 name/author/… ⇒ 站方拿不到 ⇒ 载荷缺 book_id
    ///      ⇒ 详情/目录请求全是 book_id=undefined ⇒ 服务器回「illegal base64」⇒ 整本书崩 ⭐
    var raw: [String: String] = [:]

    /// ⭐⭐⭐⭐⭐ **站方标的「内容形态」**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么是 computed 而不是存一个字段** ⭐⭐⭐：
    ///   `Book` 是 `Codable`（合成）⇒ **Swift 不会用属性默认值兜底** ⇒ 加一个 `var type: Int = 0`
    ///   ⇒ **旧书架数据解码直接失败**（整库读不出来）⇒ 这就是记忆里那条「Codable 不给默认值兜底」的坑 ⭐⭐⭐
    ///   ⇒ 而站方的 `type` 本来就**原样存在 `raw` 里**（`BookDTO.raw` 是站方返回的原始字段全留）⇒
    ///   **现算即可，零持久化风险** ⭐⭐⭐
    ///
    /// ⚠️ **取值口径**（与柴阅 `Book.mediaKind(sourceType:)` 同一套规则）：
    ///   **书源类型**：0 文字、1 音频、**2 图片（漫画）**、3 文件（柴阅 `BookSourceType`）⭐⭐⭐
    ///   ⇒ 形态**由书源类型决定**（柴阅 `BookParsers` 里 `book.type = source.bookSourceType`）
    ///   ⇒ `raw["bookSourceType"]` 是引擎回传的**书源类型**（权威）⭐⭐⭐
    ///   ⇒ `raw["type"]` 是**站方自己标的** type（iOS 2=图片 / Legado 64=图片）⇒ **后备** ⭐⭐⭐
    var mediaType: Int {
        // ⭐⭐⭐⭐⭐ **读顺序（形态有两条路，2026-11-26）**⭐⭐⭐⭐⭐
        //   ① `contentType` —— **站方目录脚本写的 `book.type`**（iOS `2`=图片）
        //      ⇒ 聚合站方按设备写形态的正规渠道（柴阅 `ChapterStore.saveBookType` 的注释原文）⭐⭐⭐
        //   ② `bookSourceType` —— **书源类型**（0文字/1音频/**2图片**/3文件）
        //      ⇒ 柴阅 `BookParsers` 里 `book.type = source.bookSourceType` ⇒ 「漫画源」走这条 ⭐⭐⭐
        //   ③ `type` —— 站方自己标的原始 type（后备）⭐⭐⭐
        for key in ["contentType", "bookSourceType", "type", "bookType", "mediaType"] {
            if let rawValue = raw[key], let value = Int(rawValue) { return value }
        }
        return 0
    }

    /// 搜索结果还没跑过详情页时为 true，点进书架后补齐
    var detailLoaded: Bool = false

    var cleanCover: String { Self.normalizeURL(coverUrl) }
    var cleanBookUrl: String { Self.normalizeURL(bookUrl) }

    /// 详情接口失败时，用列表页已经拿到的字段兜底，绝不让整本书变空白页
    func merged(with info: Book) -> Book {
        var b = self
        func pick(_ a: String, _ c: String) -> String {
            let t = a.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? c : t
        }
        b.name     = pick(info.name, name)
        b.author   = pick(info.author, author)
        b.intro    = pick(info.intro, intro)
        b.kind     = pick(info.kind, kind)
        b.group    = pick(info.group, group)
        b.lastChapter = pick(info.lastChapter, lastChapter)
        b.coverUrl = pick(info.coverUrl, coverUrl)
        b.wordCount = pick(info.wordCount, wordCount)
        b.tocUrl   = pick(info.tocUrl, tocUrl)
        b.detailLoaded = true
        return b
    }

    static func normalizeURL(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        // ⚠️⚠️ **data: / blob: / 自定义 scheme 必须原样返回**（2026-10-21 真机栽在这）
        //   聚合源（🍅大灰狼）的书籍 URL 是 `data:;base64,<载荷>,{"type":"qingtian"}`，
        //   而 `URL(string:).absoluteString` 会把那个 `{"type":…}` **百分号编码**成
        //   `%7B%22type%22%3A%22qingtian%22%7D` ⇒ 引擎的 `,{` 后缀剥离**失效**
        //   ⇒ 载荷被污染 → 站方 `JSON.parse(java.hexDecodeToString(result))` 炸
        //   → 「JSON Parse error: Unable to parse JSON string」→ 详情页整条规则静默失效。
        //
        //   ⚠️ 沙盒测不到：我的活体测试传的是**原始** bookUrl，
        //      而 App 传的是 `cleanBookUrl`（规范化后的）—— 两边走的不是同一条路！
        //   ⇒ 引擎侧还有一道防御（dataUrlContent 也能剥百分号编码的后缀）。
        let lower = s.lowercased()
        if lower.hasPrefix("data:") || lower.hasPrefix("blob:") || lower.hasPrefix("qireaderlite:") {
            return s
        }
        // ⭐⭐⭐⭐⭐ **本地文件路径必须原样返回**（2026-12-16 真机「未能打开文件 “%E5%A4%9C…”」）⭐⭐⭐⭐⭐
        //   本地书 bookUrl = 沙盒**文件路径**（常含中文文件名）⇒ 走下面的 `URL(string:).absoluteString`
        //   会把中文**百分号编码**（%E5%A4%9C…）⇒ LocalBookStore 拿编码串找文件
        //   ⇒ 原路径不在、按「编码文件名」回 root 兜底也不在 ⇒ 正文出不来 ⭐⭐⭐
        //   ⇒ 文件路径不是 URL ⇒ `/` 开头原样返回（相对封面路径同理，下游自己绝对化）⭐⭐⭐
        if s.hasPrefix("/") { return s }
        // ⭐⭐⭐⭐⭐ **带 `,{…}` 后缀的 URL：先拆 → 绝对化 URL 部分 → 再把后缀拼回去**
        //   ⇒ 不拆就绝对化 ⇒ `URL(string:).absoluteString` 会把 `{` **百分号编码**成 `%7B`
        //   ⇒ 后缀就**废了** ⇒ 后面拆不出请求头 ⇒ 图片请求 403/404 ⇒ **封面全是占位图**
        //   （2026-10-29 真机：改了下游的请求层还是占位图 ⇒ 真凶在上游这一步）⭐⭐⭐
        let (urlPart, optionsJSON) = AnalyzeUrl.splitOptionsRaw(s)
        if !optionsJSON.isEmpty {
            let abs = URL(string: urlPart)?.absoluteString ?? urlPart
            return abs + "," + optionsJSON
        }
        guard let u = URL(string: s) else { return s }
        return u.absoluteString
    }
}

// MARK: - 章节

struct Chapter: Codable, Identifiable, Hashable {
    var id: String { "\(url)??\(index)" }

    var url: String
    var title: String
    var index: Int
    var isVolume: Bool = false
    var isVip: Bool = false
    var isPay: Bool = false
    var updateTime: String = ""
    /// 阅读器里显示的小字，Legado 用 tag，栖阅也用它
    var tag: String = ""
    /// 正文缓存（离线阅读用）
    var content: String? = nil
}

struct BookCatalog: Codable, Hashable {
    var bookId: String
    var chapters: [Chapter] = []
    /// 目录翻页到第几页（有些站目录要串行抓多页）
    var pagesFetched: Int = 0

    var plain: [Chapter] { chapters.filter { !$0.isVolume } }
}

// MARK: - 书架条目

struct LibraryItem: Codable, Identifiable, Hashable {
    var id: String { book.id }

    var book: Book
    var addedAt: Date = Date()
    var lastReadAt: Date? = nil
    /// 上次读到第几章（全局下标，不是卷序号）
    var lastChapterIndex: Int = 0
    var readChapters: [String: Int] = [:]   // chapter.url -> 读完的行位置，用于滚动续读
    /// ⭐ build 1061：网页主题「章内页码」（chapter.url -> 页号，1 起，页脚 page / pages 的 page）
    ///   ⚠️ 必须 Optional：LibraryItem 是合成 Codable ⇒ 非可选新字段会让旧 library.json 整库解码失败
    var readPages: [String: Int]? = nil
    var finished: Bool = false
    /// ⭐⭐⭐ **追更：最近一次检查拉到的正章节总数**（2026-12-16 书架追更通知）
    /// ⚠️ 必须是 **Optional**：`LibraryItem` 是合成 Codable ⇒ 非可选新字段会让
    ///   **旧 library.json 整库解码失败**（Book.mediaType 那条注释同款坑）⇒ 可选字段缺键时解成 nil ⭐⭐⭐
    var knownChapterCount: Int? = nil
    /// ⭐⭐⭐ **追更：用户上次打开这本书时的正章节总数**（差值 = 没看的新章节）
    var seenChapterCount: Int? = nil

    /// 没看的新章节数（还没检查过 / 没增量 ⇒ 0）
    var pendingUpdates: Int {
        guard let known = knownChapterCount, let seen = seenChapterCount else { return 0 }
        return max(0, known - seen)
    }

    /// ⭐⭐⭐ **私密书架**（2026-12-16 用户拍板）：移进去的书不在普通书架/驾驶舱/最近阅读里露脸，
    ///   进私密书架要过 Face ID/密码。⚠️ 必须 Optional（合成 Codable，非可选新字段会炸旧 library.json）⭐⭐⭐
    var isPrivate: Bool? = nil
    var inPrivateShelf: Bool { isPrivate == true }

    /// ⭐⭐⭐ **书架分组**（2026-12-16 用户拍板：「书架分组/标签」）：nil = 未分组。
    ///   ⚠️ 必须 Optional（合成 Codable，非可选新字段会炸旧 library.json —— isPrivate 同款坑）⭐⭐⭐
    var shelfGroup: String? = nil

    /// 开始读过没有（读完第 1 章退出也算读过 ⇒ 不能只看 lastChapterIndex > 0）
    var hasStartedReading: Bool { lastReadAt != nil || lastChapterIndex > 0 }

    /// ⭐⭐⭐ **真实阅读进度**（2026-12-16 用户：「书架上的书阅读进度不会动」）
    ///   ⇒ 以前书架卡的百分比是**写死的 0** ⇒ 读多久都不动 ⭐⭐⭐
    ///   ⇒ 现在有 `knownChapterCount`（追更检查/打开书时记下的总章数）⇒ 能算真比例：
    ///     (读到章 + 1) / 总章数；**没有总章数就保持 0**（诚实原则：不编假百分比）⭐⭐⭐
    var readingProgress: Double {
        if finished { return 1 }
        guard hasStartedReading, let known = knownChapterCount, known > 0 else { return 0 }
        return min(1, Double(lastChapterIndex + 1) / Double(known))
    }
}

// MARK: - 搜索/发现结果

struct BookLite: Codable, Identifiable, Hashable {
    var id: String { book.id }

    var book: Book
    /// 列表页给的 bookUrl 有时是相对地址，JS 侧已补全
    var fromSearch: Bool = true
}
