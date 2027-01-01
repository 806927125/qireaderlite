import Foundation
import SwiftUI


// MARK: - 书源仓库

@MainActor
final class SourceStore: ObservableObject {
    @Published private(set) var sources: [BookSource] = []
    /// 异步加载完成前为 false ⇒ 视图别把「还没读到盘」当成「一个源都没有」
    @Published private(set) var isLoaded = false
    /// ⭐ build 1087：**当前活着的 store** —— 合并源路由要按 URL 找子源（SourceService 拿不到 EnvironmentObject）
    static weak var current: SourceStore?

    private let queue = DispatchQueue(label: "qr.sources.io", qos: .utility)
    /// 加载完成前用户就改过（启动即 openURL 导入 / 删除等）⇒ 收尾时要合并，不能拿盘上旧值盖掉
    private var mutatedBeforeLoad = false

    init() {
        // ⭐ build 1087：合并源路由要按 URL 找子源（注册自己）
        SourceStore.current = self
        loadAsync()
    }

    var enabled: [BookSource] { sources.filter { $0.enabled } }

    /// 目录面板「刷新目录」要真发一次请求，所以这里挂一个 service。
    /// 放 store 上是图省事（调用方拿得到 EnvironmentObject 就行），
    /// 纯读路径（列源 / 搜索）不需要它。
    /// ⚠️ SourceService 是单例（`private init()`），不能直接 `SourceService()`，
    ///    编译器报 'initializer is inaccessible due to private protection level'。
    var service: SourceService { .shared }

    /// 限速与反爬（build 1044 · P3-4）：给全部书源写并发率
    /// （引擎按它在该源的两次请求之间等 n 毫秒；0 = 不限）
    @discardableResult
    func applyConcurrentRate(ms: Int) -> Int {
        guard !sources.isEmpty else { return 0 }
        noteMutation()
        let rate = RateLimitPolicy.concurrentRate(forIntervalMs: ms)
        for i in sources.indices { sources[i].concurrentRate = rate }
        SourceDictCache.invalidate()
        persist()
        return sources.count
    }

    /// 广告模式学习（build 1044 · P3-7）：把学到的行写成书源的净化规则
    /// （追加在原有 replaceRegex 后面，不冲掉用户原来的规则）
    @discardableResult
    func appendContentCleaningRule(_ rule: String, for id: String) -> Bool {
        guard !rule.isEmpty, let i = sources.firstIndex(where: { $0.bookSourceUrl == id }) else { return false }
        noteMutation()
        let old = sources[i].ruleContent.replaceRegex.raw ?? ""
        sources[i].ruleContent.replaceRegex = .text(old.isEmpty ? rule : old + "\n" + rule)
        SourceDictCache.invalidate()
        persist()
        return true
    }

    func source(id: String) -> BookSource? { sources.first { $0.bookSourceUrl == id } }

    func replaceAll(_ list: [BookSource]) {
        noteMutation()
        sources = list.sorted { $0.name < $1.name }
        // ⭐⭐⭐ 源变了 ⇒ **源字典缓存要清**（否则引擎会拿到旧的源）
        SourceDictCache.invalidate()
        persist()
    }

    /// ⭐⭐⭐⭐⭐ **导入书源：新增 / 更新 / 未变，三种结果分开算**（2026-11-23 真机反馈）
    ///
    /// ⚠️⚠️ **用户原话**：「同个要看**有没有变化**，**有变化就是要更新书源**，
    ///   现在是**有书源的情况下导不进去**」⭐⭐⭐
    ///
    /// ⭐⭐⭐ **旧实现为什么让用户以为「导不进去」**：
    ///   旧版只返回**「新增条数」** ⇒ 已有同 URL 书源时返回 **0**
    ///   ⇒ Toast 显示「**导入 0 个书源**」⇒ **但源其实已经被替换了** ⇒ **用户以为没生效** ⭐⭐⭐
    ///
    /// ⭐⭐⭐ **现在的语义**：
    ///   - **新增**：这个 `bookSourceUrl` 之前没有
    ///   - **更新**：之前有 ⇒ **内容有变化**（拿「上次导入存档的原始 JSON」比）⇒ ⇒ 覆盖
    ///   - **未变**：之前有 ⇒ **内容一样** ⇒ ⇒ **不动它**（保留用户在 App 里的改动）⭐⭐⭐
    ///
    /// ⚠️⚠️ **「有没有变化」的基准 = 上次导入时的原始 JSON 存档**（`SourceRawArchive`）⭐⭐⭐
    ///   ⇒ ⇒ **导入流程必须「先比后存」** ⇒ 所以调用方要用
    ///     `BookSourceParser.parse(data, archive: false)` ⇒ 别在解析时就覆盖存档 ⭐⭐⭐
    ///
    /// - Parameters:
    ///   - list: 解析出来的源
    ///   - raws: 按 `bookSourceUrl` 索引的**原始 JSON**（比较基准 + 更新后的存档内容）
    @discardableResult
    func importSources(_ list: [BookSource], raws: [String: [String: Any]] = [:]) -> SourceImportDiff.Stats {
        noteMutation()
        // ⭐⭐⭐ **用「导入时的原始 JSON 存档」把模型缺的字段补上**
        //   （`loginUi` 是 build153 才加的 ⇒ 老版本存下来的源缺它 ⇒ 登录界面整没了）
        let list = list.map { SourceRawArchive.patch($0) }
        // ⭐⭐⭐⭐⭐ **判定逻辑放在 `SourceImportDiff`（纯 Foundation）** ⭐⭐⭐
        //   ⇒ `Store.swift` import SwiftUI ⇒ **沙盒编不到** ⇒ 逻辑放这儿**门禁才验得到** ⭐⭐⭐
        let incoming: [(source: BookSource, raw: [String: Any]?)] = list.map {
            (source: $0, raw: raws[$0.bookSourceUrl])
        }
        let plan = SourceImportDiff.plan(existing: sources, incoming: incoming) { url in
            SourceRawArchive.raw(for: url)
        }
        // ⭐⭐⭐ **应用决策**：新增 + 更新 ⇒ 覆盖；未变 ⇒ **不动** ⭐⭐⭐
        var index = Dictionary(sources.map { ($0.bookSourceUrl, $0) }, uniquingKeysWith: { _, last in last })
        for s in plan.added + plan.updated { index[s.bookSourceUrl] = s }
        // ⭐⭐⭐ **「先比后存」** ⇒ 判定完之后才更新存档 ⇒ ⇒ 下次导入才判得出「未变」⭐⭐⭐
        // ⚠️⚠️⚠️ build 1059：只给**真正落库的源**（新增 + 更新）写存档 ⭐⭐⭐
        //   ⇒ 「未变」的源**不写** ⇒ 存档始终对应「App 里这个源的内容」
        //   ⇒ ⇒ 存档不会再被「没落库的新内容」污染（污染 ⇒ 后续永远判「未变」⇒ 覆盖不了）⭐⭐⭐
        for s in plan.added + plan.updated {
            if let newRaw = raws[s.bookSourceUrl] {
                SourceRawArchive.save(newRaw, for: s.bookSourceUrl)
            }
        }
        sources = index.values.sorted { $0.name < $1.name }
        // ⭐⭐⭐ 源变了 ⇒ 缓存要清
        SourceDictCache.invalidate()
        persist()
        return plan.stats
    }

    func remove(ids: Set<String>) {
        noteMutation()
        sources.removeAll { ids.contains($0.bookSourceUrl) }
        // ⭐ build 1087：删掉的源如果被某个合并源引用 ⇒ 从它的子源列表里摘掉（不然之后一直报「子源不见了」）
        for i in sources.indices where sources[i].mergeChildren != nil {
            sources[i].mergeChildren = sources[i].mergeChildren?.filter { !ids.contains($0) }
        }
        SourceDictCache.invalidate()
        persist()
    }

    /// ⭐⭐⭐⭐⭐ build 1087：**新建合并源**（把选中的几个子源合成一个入口；发现页筛选里用「平台」切换）
    ///   - 子源不能是合并源（禁止套娃）、不能重复、必须还在库里；去重后 ≥ 2 个才建
    ///   - 返回新建的合并源（nil = 条件不满足）
    @discardableResult
    func addAggregate(name: String, childURLs: [String]) -> BookSource? {
        var seen = Set<String>()
        let kids = childURLs.filter { url in
            guard !AggregateSource.isAggregate(url), !seen.contains(url) else { return false }
            guard sources.contains(where: { $0.bookSourceUrl == url }) else { return false }
            seen.insert(url)
            return true
        }
        guard kids.count >= 2 else { return nil }
        noteMutation()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = AggregateSource.defaultName(kids.map { source(id: $0)?.name ?? $0 })
        var agg = BookSource()
        agg.bookSourceUrl = AggregateSource.makeURL()
        agg.bookSourceName = clean.isEmpty ? fallback : clean
        agg.bookSourceGroup = AggregateSource.defaultGroup
        agg.enabled = true
        agg.enabledExplore = true
        agg.mergeChildren = kids
        sources.append(agg)
        sources.sort { $0.name < $1.name }
        SourceDictCache.invalidate()
        persist()
        return agg
    }

    func setEnabled(_ on: Bool, for id: String) {
        guard let i = sources.firstIndex(where: { $0.bookSourceUrl == id }) else { return }
        noteMutation()
        sources[i].enabled = on
        persist()
    }

    /// ⭐⭐⭐⭐⭐ **发现开关**（Legado 的 `enabledExplore`）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **以前没有这个方法** ⇒ 柴阅书源详情面板里的「发现」行**接不上** ⭐⭐⭐
    ///   ⇒ 轻阅的源虽然存着 `enabledExplore`（`BookSource.swift`）⇒ **但没人能改它** ⭐⭐⭐
    ///   ⇒ 2026-12-01 搬柴阅详情面板 ⇒ 「搜索」开关管 `enabled`、
    ///     「发现」开关管 `enabledExplore`（两个开关**各管各的**，跟 Legado 一致）⭐⭐⭐
    func setExploreEnabled(_ on: Bool, for id: String) {
        guard let i = sources.firstIndex(where: { $0.bookSourceUrl == id }) else { return }
        noteMutation()
        sources[i].enabledExplore = on
        persist()
    }

    /// ⭐⭐⭐ **改分组**（柴阅详情面板的「分组」行）⭐⭐⭐
    func setGroup(_ name: String, for id: String) {
        guard let i = sources.firstIndex(where: { $0.bookSourceUrl == id }) else { return }
        noteMutation()
        sources[i].bookSourceGroup = name
        persist()
    }

    /// 磁盘那段在后台读 + 解码；主线程只等结果（启动不再被大 JSON 卡住）
    private func loadAsync() {
        queue.async { [weak self] in
            // ⚠️ 后台线程不走 `AppDecoder.shared`（JSONDecoder 非线程安全，别的路径可能同时在用）
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var loaded: [BookSource] = []
            if let d = try? Data(contentsOf: AppPaths.sourcesFile),
               let decoded = try? decoder.decode([BookSource].self, from: d) {
                // ⭐⭐⭐ **用「原始 JSON 存档」把缺的字段补上**（2026-10-24 真机：「登录界面没了」）
                //   老版本存下来的源缺 `loginUi` / `jsLib` / `loginUrl` ⇒ 登录面板空、站方 JS 跑不起来
                //   ⇒ 存档是**导入时留的原始 JSON**（权威）⇒ 补得回来，**不用重新导入** ⭐
                loaded = decoded.map { SourceRawArchive.patch($0) }.sorted { $0.name < $1.name }
            }
            Task { @MainActor [weak self] in
                self?.finishLoad(loaded)
            }
        }
    }

    private func finishLoad(_ loaded: [BookSource]) {
        let hadPendingWrite = mutatedBeforeLoad
        if hadPendingWrite {
            // 加载完成前内存里的改动优先；盘上的旧数据只补缺（别把刚导入的源冲掉）
            let ids = Set(sources.map(\.bookSourceUrl))
            sources += loaded.filter { !ids.contains($0.bookSourceUrl) }
            sources.sort { $0.name < $1.name }
        } else {
            sources = loaded
        }
        mutatedBeforeLoad = false
        isLoaded = true
        // 加载期间被推迟的那次落盘，合并完立刻补上
        if hadPendingWrite { persist() }
    }

    private func noteMutation() {
        if !isLoaded { mutatedBeforeLoad = true }
    }

    private func persist() {
        // 加载完成前不写盘：否则空快照会把磁盘上的源清掉
        guard isLoaded else { return }
        let snapshot = sources
        queue.async {
            guard let d = try? AppEncoder.encode(snapshot) else { return }
            try? d.write(to: AppPaths.sourcesFile, options: .atomic)
        }
    }
}

// MARK: - 书架

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [LibraryItem] = []
    /// 异步加载完成前为 false ⇒ 书架别闪「书库还是空的」
    @Published private(set) var isLoaded = false

    private let queue = DispatchQueue(label: "qr.library.io", qos: .utility)
    /// 加载完成前就改过（加书 / 存进度）⇒ 收尾时合并，别拿盘上旧值盖掉
    private var mutatedBeforeLoad = false

    init() { loadAsync() }

    func item(for bookId: String) -> LibraryItem? { items.first { $0.book.id == bookId } }

    /// 存阅读进度（章索引 + 章内比例）。WebView 阅读界面每次滚动都会调。
    func saveProgress(bookID: String, chapterIndex: Int, ratio: Double,
                      chapterTitle: String, chapterPos: Int = 0, chapterURL: String = "", chapterPage: Int = 0) {
        guard items.contains(where: { $0.book.id == bookID }) else { return }
        update(bookID) { item in
            // ⚠️⚠️ **不要 max()**（2026-12-12 真机：「上次退出来是哪里，下次就要在哪里」）⭐⭐⭐
            //   ⇒ 以前只增不减 ⇒ 用户**重读前面的章节** ⇒ 指针还停在最远那章 ⇒ 「不在我退出的地方」⭐⭐⭐
            // ⚠️⚠️ **0 也是真实位置**（2026-12-13 真机「保存的位置不对」）⭐⭐⭐
            //   ⇒ 唯一调用方是退出回写 `writeBackProgress`（章号/位置都来自会话实时值，恒 ≥ 0）
            //   ⇒ 以前 `> 0` 才写 ⇒ **退回第 1 章 / 章首退出**时旧进度不清 ⇒ 重进跳到旧位置 ⭐⭐⭐
            if chapterIndex >= 0 { item.lastChapterIndex = chapterIndex }
            item.lastReadAt = Date()
            if !chapterTitle.isEmpty, item.book.lastChapter.isEmpty {
                item.book.lastChapter = chapterTitle
            }
            // ⭐⭐⭐ **章内位置也要存**（漫画=图片序号 / 文字=章内偏移）⭐⭐⭐
            //   ⇒ 复用已有的 `readChapters`（chapter.url -> 位置）⇒ **不改数据格式**（老书库照样能解）⭐⭐⭐
            //   ⇒ **0（章首）也要写**：不写的话旧偏移留在表里 ⇒ 重进恢复到旧页而不是章首 ⭐⭐⭐
            if !chapterURL.isEmpty {
                item.readChapters[chapterURL] = chapterPos
                // ⭐ build 1061：网页主题页码（1 起）也存 —— 退出记住第几章第几页、重进直接翻到那一页
                //   chapterPage = 0（普通主题 / 不知道）⇒ 清掉旧页号，别拿上一轮的页去锚
                if chapterPage > 0 {
                    var pages = item.readPages ?? [:]
                    pages[chapterURL] = chapterPage
                    item.readPages = pages
                } else if item.readPages != nil {
                    item.readPages?[chapterURL] = nil
                }
            }
        }
    }

    /// 取上次读到的位置，给阅读界面 setInitial 用
    func progress(bookID: String) -> (chapterIndex: Int, scrollRatio: Double)? {
        guard let it = items.first(where: { $0.book.id == bookID }),
              it.lastReadAt != nil || it.lastChapterIndex > 0 else { return nil }
        return (it.lastChapterIndex, 0)
    }
    func contains(_ book: Book) -> Bool { items.contains { $0.book.id == book.id } }

    @discardableResult
    func add(_ book: Book) -> LibraryItem {
        noteMutation()
        if let exist = items.first(where: { $0.book.id == book.id }) {
            update(exist.id) { $0.book = $0.book.merged(with: book) }
            return items.first { $0.book.id == book.id }!
        }
        let it = LibraryItem(book: book)
        items.insert(it, at: 0)
        persist()
        return it
    }

    func remove(_ bookId: String) {
        noteMutation()
        items.removeAll { $0.book.id == bookId }
        ContentCache.shared.remove(bookId)
        persist()
    }

    func update(_ bookId: String, _ mutate: (inout LibraryItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.book.id == bookId }) else { return }
        noteMutation()
        mutate(&items[i])
        persist()
    }

    /// 磁盘那段在后台读 + 解码；主线程只等结果
    private func loadAsync() {
        queue.async { [weak self] in
            // ⚠️ 后台线程不走 `AppDecoder.shared`（JSONDecoder 非线程安全）
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var loaded: [LibraryItem] = []
            if let d = try? Data(contentsOf: AppPaths.libraryFile),
               let decoded = try? decoder.decode([LibraryItem].self, from: d) {
                loaded = decoded
            }
            Task { @MainActor [weak self] in
                self?.finishLoad(loaded)
            }
        }
    }

    private func finishLoad(_ loaded: [LibraryItem]) {
        let hadPendingWrite = mutatedBeforeLoad
        if hadPendingWrite {
            // 加载完成前内存里的改动优先；盘上的老书只补缺
            let ids = Set(items.map(\.id))
            items += loaded.filter { !ids.contains($0.id) }
        } else {
            items = loaded
        }
        mutatedBeforeLoad = false
        isLoaded = true
        if hadPendingWrite { persist() }
        // ⭐ 桌面小组件：加载完成先喂一次快照（QiReaderLiteWidget 读 App Group）
        WidgetSnapshot.update(items: items)
    }

    private func noteMutation() {
        if !isLoaded { mutatedBeforeLoad = true }
    }

    private func persist() {
        // 加载完成前不写盘：否则空快照会把磁盘上的书库清掉
        guard isLoaded else { return }
        let snapshot = items
        queue.async {
            guard let d = try? AppEncoder.encode(snapshot) else { return }
            try? d.write(to: AppPaths.libraryFile, options: .atomic)
        }
        // ⭐ 桌面小组件：每次书架落盘同步快照 + 重载时间线
        WidgetSnapshot.update(items: snapshot)
    }
}

// MARK: - 正文缓存

/// 章正文按 URL 分片存磁盘，内存只留索引。
/// Legado 正文动辄几百 KB，攒在内存里几十本就能把 App 干退。
final class ContentCache {
    static let shared = ContentCache()

    private let dir = AppPaths.cacheDir
    private var index: [String: String] = [:]   // 绝对URL -> 文件路径
    private let io = DispatchQueue(label: "qr.cache.io", qos: .utility)
    private let lock = NSLock()

    private func key(_ url: String) -> String {
        // ⭐⭐⭐ **必须用稳定哈希**：`url.hashValue` 每进程随机种子 ⇒ 重启后缓存文件永远对不上
        return "\(StableHash.fileToken(url)).txt"
    }

    func get(_ url: String) -> String? {
        lock.lock(); let p = index[url]; lock.unlock()
        guard let p else { return nil }
        return try? String(contentsOf: URL(fileURLWithPath: p), encoding: .utf8)
    }

    func put(_ url: String, _ text: String) {
        io.async { [dir] in
            let p = dir.appendingPathComponent(self.key(url))
            guard let d = text.data(using: .utf8) else { return }
            try? d.write(to: p, options: .atomic)
            self.lock.lock(); self.index[url] = p.path; self.lock.unlock()
        }
    }

    /// ⭐⭐⭐ **清空全部缓存**（柴阅的 CacheScreen 有这按钮，轻阅补上）
    func clearAll() {
        io.async { [dir] in
            let files = (try? FileManager.default.contentsOfDirectory(at: dir,
                                                                     includingPropertiesForKeys: nil)) ?? []
            for f in files { try? FileManager.default.removeItem(at: f) }
            self.lock.lock(); self.index.removeAll(); self.lock.unlock()
        }
    }

    func remove(_ bookId: String) {
        io.async { [dir] in
            let prefix = String(bookId.prefix(24))
            let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            for f in files {
                // 缓存文件名是 hash，删书时靠 BookCatalog 记录的 URL 清理，见 removeURLs
                if f.hasPrefix(prefix) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
            }
        }
    }

    func removeURLs(_ urls: [String]) {
        lock.lock()
        let paths = urls.compactMap { index[$0] }
        urls.forEach { index[$0] = nil }
        lock.unlock()
        io.async {
            for p in paths { try? FileManager.default.removeItem(atPath: p) }
        }
    }
}

// MARK: - 小工具

extension Optional where Wrapped == String {
    /// 空串也当「没有」。规则字段经常是 "" 而不是 null。
    var isNil: Bool {
        guard let v = self else { return true }
        return v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// MARK: - 编解码

enum AppEncoder {
    static let shared: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static func encode<T: Encodable>(_ v: T) throws -> Data { try shared.encode(v) }
}

enum AppDecoder {
    static let shared: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
    static func decode<T: Decodable>(_ t: T.Type, from data: Data) throws -> T { try shared.decode(t, from: data) }
}
