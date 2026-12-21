#if os(iOS)
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Media/Comic/ComicModel.swift 搬运**（2026-11-26 · 柴阅漫画阅读器 vendor）⭐⭐⭐⭐⭐
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
// 原文件：App/Sources/Media/Comic/ComicModel.swift
//
// ⚠️⚠️ **与上游的 diff**（只有这些，其余一字未改）⭐⭐⭐：
//   ① `import ReaderModels` → `import ChaiyueModels`、`import ReaderServices` → `import ChaiyueReaderServices`
//      （模块改名，与本仓库其它 vendor 文件一致）⭐⭐⭐
//   ② 整文件包进 `#if os(iOS)`（漫画阅读器用满 UIKit ⇒ macOS/Linux 编不到 ⇒ 与本仓库其它 iOS 界面件一致）⭐⭐⭐
//   ③ `MediaKindStyle.swift` 里 `BookMediaKind` 的三个成员升 public（宿主要用「漫画」角标与「开始看漫画」文案）⭐⭐⭐
//   ④ ⭐⭐⭐ **2026-12-21 掉帧续修（图片引擎 ①）：解码像素预算改为【按屏宽推】**⭐⭐⭐
//      以前固定 **10M 像素** ⇒ 一张长条漫画 ≈ 40MB ⇒ 180MB 缓存**只装得下 4 张**
//      ⇒ 而预取窗口要看 12 张 ⇒ **必然反复重下载 + 重解码** ⇒ 滑动中掉帧 ⭐⭐⭐
//      ⇒ 现在 `decodePixelBudget(forPixelWidth:)` = 屏宽px² × 3（1179px ⇒ 4.17M ≈ 16MB）
//        ⇒ 缓存能装十几张 ⇒ **预取窗口与缓存对得上** ⭐⭐⭐
//      ⇒ 极端长条会被降采样（略糊）；普通页（2000~4000px 高）**完全不受影响** ⭐⭐⭐
import ImageIO
import ChaiyueModels
import ChaiyueReaderServices
import SwiftUI
import UIKit

/// 一张图在书里的位置：第几章的第几张
nonisolated struct ComicPage: Hashable, Sendable {
    var chapter: Int
    var page: Int
}

enum ComicMode: String {
    case strip, pager
}

enum ComicChapter {
    case loading
    case failed(String)
    case ready([String])
}

/// 漫画阅读状态：各章图片列表、当前图、模式与菜单。阅读视图（UIKit）通过回调接收章节与图片的变化
@Observable
final class ComicModel {
    let session: MediaSession
    private(set) var chapters: [Int: ComicChapter] = [:]
    private(set) var current = ComicPage(chapter: 0, page: 0)
    /// 换章、刷新后递增，阅读视图按它重建
    private(set) var generation = 0
    var mode: ComicMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
    }
    var menuVisible = false

    @ObservationIgnored let images: ComicImageStore
    @ObservationIgnored var onChapterChange: ((Int) -> Void)?
    @ObservationIgnored var onSeek: ((ComicPage) -> Void)?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let modeKey = "comic.mode"

    init(session: MediaSession) {
        self.session = session
        images = ComicImageStore(session: session)
        mode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(ComicMode.init(rawValue:)) ?? .strip
    }

    var book: Book { session.book }

    /// 当前章已就绪，可以显示阅读视图
    var isReady: Bool {
        guard generation > 0, case .ready = chapters[current.chapter] else { return false }
        return true
    }

    func start() async {
        if session.chapters.isEmpty || session.tocState != .ready { await session.open() }
        guard session.tocState == .ready, !session.chapters.isEmpty else { return }
        current = ComicPage(chapter: session.index, page: session.position)
        await load(current.chapter)
        clampCurrent()
        generation += 1
    }

    func retryToc() async {
        await session.refreshToc()
        guard session.tocState == .ready, !session.chapters.isEmpty else { return }
        current = ComicPage(chapter: session.index, page: session.position)
        await load(current.chapter, retry: true)
        clampCurrent()
        generation += 1
    }

    // MARK: - 章节

    func sources(_ chapter: Int) -> [String]? {
        guard case .ready(let list) = chapters[chapter] else { return nil }
        return list
    }

    func source(_ page: ComicPage) -> String? {
        guard let list = sources(page.chapter), list.indices.contains(page.page) else { return nil }
        return list[page.page]
    }

    func pageCount(_ chapter: Int) -> Int? { sources(chapter)?.count }

    func title(_ chapter: Int) -> String {
        session.chapters.indices.contains(chapter) ? session.chapters[chapter].title.withoutEmoji : ""
    }

    /// 前后相邻的正文章（跳过卷名）
    func neighbor(_ chapter: Int, _ step: Int) -> Int? {
        var index = chapter + step
        while session.chapters.indices.contains(index) {
            if !session.chapters[index].isVolume { return index }
            index += step
        }
        return nil
    }

    /// 只在没取过时加载；失败过的不自动重试（书源匿名额度有限）
    func request(_ chapter: Int) {
        guard session.chapters.indices.contains(chapter), chapters[chapter] == nil else { return }
        Task { await load(chapter) }
    }

    func retry(_ chapter: Int) {
        Task { await load(chapter, retry: true) }
    }

    func load(_ chapter: Int, retry: Bool = false, refresh: Bool = false) async {
        guard session.chapters.indices.contains(chapter) else { return }
        switch chapters[chapter] {
        case .loading: return
        case .ready where !refresh: return
        case .failed where !retry && !refresh: return
        default: break
        }
        chapters[chapter] = .loading
        onChapterChange?(chapter)
        do {
            let list = try await session.images(at: chapter, refresh: refresh)
            chapters[chapter] = .ready(list)
        } catch {
            chapters[chapter] = .failed(error.localizedDescription)
        }
        onChapterChange?(chapter)
    }

    // MARK: - 跳转

    func jump(chapter: Int, page: Int = 0) {
        guard session.chapters.indices.contains(chapter) else { return }
        if chapter == current.chapter, isReady {
            seek(page)
            return
        }
        current = ComicPage(chapter: chapter, page: max(0, page))
        commit()
        Task {
            await load(chapter, retry: true)
            guard current.chapter == chapter, sources(chapter) != nil else { return }
            clampCurrent()
            generation += 1
        }
    }

    /// 本章内跳到第 `page` 张
    func seek(_ page: Int) {
        guard let count = pageCount(current.chapter), count > 0 else { return }
        onSeek?(ComicPage(chapter: current.chapter, page: min(max(0, page), count - 1)))
    }

    func refreshCurrent() {
        let chapter = current.chapter
        Task {
            images.forget(chapter: chapter)
            await load(chapter, refresh: true)
            guard current.chapter == chapter else { return }
            clampCurrent()
            generation += 1
        }
    }

    /// 重建阅读视图（切换模式）
    func rebuild() {
        generation += 1
    }

    private func clampCurrent() {
        guard let count = pageCount(current.chapter) else { return }
        current.page = min(max(0, current.page), max(0, count - 1))
    }

    // MARK: - 进度

    func didView(_ page: ComicPage) {
        guard page != current else { return }
        let changed = page.chapter != current.chapter
        current = page
        saveTask?.cancel()
        if changed {
            commit()
            return
        }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.commit()
        }
    }

    func commit() {
        saveTask?.cancel()
        saveTask = nil
        session.update(index: current.chapter, position: current.page, length: pageCount(current.chapter))
    }

    func close() {
        if isReady { commit() }
        images.cancelAll()
        onChapterChange = nil
        onSeek = nil
    }
}

// MARK: - 图片

/// 按优先级排队取图：最多 3 张同时进行，后台降采样解码，内存按字节数限额
final class ComicImageStore {
    private struct Request {
        let page: ComicPage
        let src: String
        let hot: Bool
    }

    private let session: MediaSession
    private let cache = NSCache<NSString, UIImage>()
    private var cachedKeys: Set<ComicPage> = []
    /// 图片高宽比，图片被内存回收后仍保留，版面不会变回占位比例
    private var aspects: [ComicPage: CGFloat] = [:]
    private var failures: Set<ComicPage> = []
    private var tasks: [ComicPage: Task<Void, Never>] = [:]
    /// 每个任务的身份 ⇒ 旧任务被取消后即使晚到，也不许清掉/覆盖同页的新任务
    private var tokens: [ComicPage: UUID] = [:]
    private var queue: [Request] = []
    /// ⭐⭐⭐ 上一次的请求（用来判断「要不要重建队列」）（2026-12-08）⭐⭐⭐
    private var lastRequest: [(ComicPage, String)] = []
    private var aspectsSaveTask: Task<Void, Never>?

    /// ⭐⭐⭐ **请求列表是否一样**（⚠️ 元组不是 Equatable ⇒ 只能逐项比）
    private func sameRequest(_ a: [(ComicPage, String)], _ b: [(ComicPage, String)]) -> Bool {
        guard a.count == b.count else { return false }
        for i in a.indices {
            if a[i].0 != b[i].0 || a[i].1 != b[i].1 { return false }
        }
        return true
    }
    private let limit = 3

    /// 超长图（高宽比 ≥ 4）解码串行，最多 1 张同时进行
    private static let longAspectRatio: CGFloat = 4

    /// 解码目标宽度（像素）
    var pixelWidth: CGFloat = 1290
    var onUpdate: ((ComicPage) -> Void)?

    init(session: MediaSession) {
        self.session = session
        cache.totalCostLimit = 180 * 1024 * 1024
        // 重开书本时沿用上次量到的比例 ⇒ 版面一上来就是对的，不再先排 4:3 再改
        for (key, value) in session.service.store.loadAspects(bookUrl: session.book.bookUrl) {
            let parts = key.split(separator: "#")
            guard parts.count == 2, let chapter = Int(parts[0]), let page = Int(parts[1]), value > 0 else { continue }
            aspects[ComicPage(chapter: chapter, page: page)] = CGFloat(value)
        }
    }

    func image(_ page: ComicPage) -> UIImage? {
        cache.object(forKey: Self.key(page))
    }

    func aspect(_ page: ComicPage) -> CGFloat? { aspects[page] }
    func failed(_ page: ComicPage) -> Bool { failures.contains(page) }

    /// 替换等待队列：按传入顺序取，`hotCount` 以内的（可见页）用高优先级解码
    func want(_ list: [(ComicPage, String)], hotCount: Int = 0) {
        // ⚠️⚠️ **条漫每帧都会调 want** ⇒ 请求没变就**别重建队列**（省掉每帧的数组分配与队列替换）⭐⭐⭐
        //   ⚠️⚠️⚠️ **元组不是 Equatable** ⇒ 不能写 list == lastRequest（CI 实锤：binary operator '==' cannot be applied）
        //   ⇒ 自己逐项比 ⭐⭐⭐
        if sameRequest(list, lastRequest) { pump(); return }
        lastRequest = list
        // 滚动中列表会不断变窄：不在新列表里的在途任务直接取消并让位
        // （旧任务即使晚到，也因 token 不匹配而不会覆盖同页的新任务）
        let wanted = Set(list.map { $0.0 })
        let stale = tasks.keys.filter { !wanted.contains($0) }
        for page in stale {
            tasks[page]?.cancel()
            tasks[page] = nil
            tokens[page] = nil
        }
        queue = list.enumerated().compactMap { index, item in
            let (page, src) = item
            guard tasks[page] == nil, !failures.contains(page), image(page) == nil else { return nil }
            return Request(page: page, src: src, hot: index < hotCount)
        }
        pump()
    }

    // MARK: - 取图诊断

    /// ⭐⭐⭐⭐⭐ **取图诊断**（2026-12-10 · 真机「漫客栈图片出不来」）⭐⭐⭐⭐⭐
    ///   ⇒ 记下每张图的「URL + 结果 + 耗时 + 失败原因」
    ///   ⇒ 漫画右上角「…」里一键复制 ⇒ 用户不用翻日志面板 ⇒ 粘过来就能定案
    private let diagLock = NSLock()
    private var diagLines: [String] = []
    private var failureText: [ComicPage: String] = [:]

    /// 最近 30 条取图诊断（可直接复制给人看）
    var diagnosticsText: String {
        let lines = diagLock.withLock { diagLines }
        return lines.isEmpty ? "（还没有取图记录）" : lines.joined(separator: "\n")
    }

    /// 某页取图失败的说明（空 = 没失败）
    func failureMessage(_ page: ComicPage) -> String {
        diagLock.withLock { failureText[page] ?? "" }
    }

    private func note(_ line: String) {
        diagLock.withLock {
            diagLines.append(line)
            if diagLines.count > 30 { diagLines.removeFirst(diagLines.count - 30) }
        }
    }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    private static func elapsed(_ began: Date) -> String {
        String(format: "%.1fs", Date().timeIntervalSince(began))
    }

    /// 地址里的 `,{选项}`（请求头）去掉，只留可读的部分
    private static func shortURL(_ raw: String) -> String {
        let head = raw.components(separatedBy: ",{").first ?? raw
        return head.count > 88 ? String(head.prefix(88)) + "…" : head
    }

    func retry(_ page: ComicPage, src: String) {
        failures.remove(page)
        diagLock.withLock { failureText[page] = nil }
        tasks[page]?.cancel()
        tasks[page] = nil
        tokens[page] = nil
        queue.removeAll { $0.page == page }
        queue.insert(Request(page: page, src: src, hot: true), at: 0)
        onUpdate?(page)
        pump()
    }

    func forget(chapter: Int) {
        for page in cachedKeys where page.chapter == chapter { cache.removeObject(forKey: Self.key(page)) }
        cachedKeys = cachedKeys.filter { $0.chapter != chapter }
        aspects = aspects.filter { $0.key.chapter != chapter }
        failures = failures.filter { $0.chapter != chapter }
        diagLock.withLock {
            for key in failureText.keys where key.chapter == chapter { failureText.removeValue(forKey: key) }
        }
        let stale = tasks.keys.filter { $0.chapter == chapter }
        for page in stale {
            tasks[page]?.cancel()
            tasks[page] = nil
            tokens[page] = nil
        }
        queue.removeAll { $0.page.chapter == chapter }
        scheduleAspectsSave()
    }

    func cancelAll() {
        queue.removeAll()
        let running = tasks
        tasks.removeAll()
        tokens.removeAll()
        running.values.forEach { $0.cancel() }
        aspectsSaveTask?.cancel()
        aspectsSaveTask = nil
        persistAspects()
        onUpdate = nil
    }

    private func pump() {
        while tasks.count < limit, !queue.isEmpty {
            let request = queue.removeFirst()
            guard tasks[request.page] == nil, image(request.page) == nil else { continue }
            start(request)
        }
    }

    private func start(_ request: Request) {
        let page = request.page
        let src = request.src
        let width = pixelWidth
        let session = session
        let decodePriority: TaskPriority = request.hot ? .userInitiated : .utility
        let token = UUID()
        tokens[page] = token
        tasks[page] = Task(priority: decodePriority) { [weak self] in
            var image: UIImage?
            let began = Date()
            do {
                // ===== 取图超时（2026-12-10 · 真机「漫画一直转圈出不来」）=====
                //   引擎的 HTTP 超时是 30 秒 ⇒ 站方图床真卡住时，页面要空转 30 秒才报错
                //   ⇒ 这里自己加一道 25 秒 ⇒ 超时即算失败 ⇒ 格子里出现【重试】按钮，不再无限转圈
                let data = try await withTimeout(.seconds(25)) { try await session.imageData(src, chapter: page.chapter) }
                // ⭐⭐⭐⭐⭐ **取图诊断**（2026-12-10 · 真机「漫客栈图片出不来」）⭐⭐⭐⭐⭐
                //   ⇒ 每张图都记下「URL + 结果 + 耗时 + 失败原因」⇒ 右上角「…」一键复制
                //   ⇒ 用户不用翻日志面板 ⇒ 粘过来就能定案（之前只能靠猜）
                self?.note(Self.stamp() + " ✓ 成功 " + String(data.count) + " 字节 "
                           + Self.elapsed(began) + " " + Self.shortURL(src))
                // ⭐⭐⭐⭐⭐ **先把长宽比定下来**（只读图片头，不解码）（2026-12-08 用户：「漫画滑动一顿一顿的」）⭐⭐⭐⭐⭐
                //   条漫的版面高度就是按图片比例算的 ⇒ 比例晚一点才知道 ⇒ 滑动中就得改内容高度
                //   ⇒ UIScrollView 的 contentSize 在手指底下变 ⇒ **一顿一顿** ⭐⭐⭐
                //   ⇒ 现在：字节一到就报比例（解码还没完）⇒ 滑到那儿之前版面已经对了 ⭐⭐⭐
                let ratio = await Task.detached(priority: decodePriority) { ComicDecoder.aspect(of: data) }.value
                if let ratio {
                    await MainActor.run { self?.aspectKnown(page, ratio) }
                }
                // ⭐⭐⭐⭐⭐ **解码 + 准备【一起】在后台线程做完**（2026-12-09 用户：「漫画下滑有掉帧」）⭐⭐⭐⭐⭐
                //   ⚠️⚠️⚠️ build433 那版把 prepare 写在【主线程继承下来的 Task】里：
                //     `await decoded.byPreparingForDisplay()` —— byPreparingForDisplay() 是【同步】方法，
                //     外面那个 await 对它**完全无效** ⇒ 它其实在【主线程】同步准备一张大图 ⭐⭐⭐
                //   ⇒ 每翻过一页就卡一次（真机录屏实测：55fps 录屏里 22% 的帧画面没变，
                //     每 ~0.5s 停一次、每次 55~145ms —— 与「每翻一页」的节奏完全对上）⭐⭐⭐
                //   ⇒ 现在解码与准备都放进 detached ⇒ 全部离开主线程 ⭐⭐⭐
                if let ratio, ratio >= Self.longAspectRatio {
                    // 超长图单独串行（最多 1 张）⇒ 不会几张超长图一起解码把内存打满
                    image = await ComicLongImageGate.shared.decode(data, pixelWidth: width)
                } else {
                    image = await Task.detached(priority: decodePriority) { () -> UIImage? in
                        guard let decoded = ComicDecoder.decode(data, pixelWidth: width) else { return nil }
                        // ⚠️ 万一系统解不了（返回 nil）⇒ 用原图兜底 ⭐⭐⭐
                        return decoded.preparingForDisplay() ?? decoded
                    }.value
                }
            } catch {
                // ⭐⭐⭐⭐⭐ **失败也要记原因**（不然只有「转圈」没有「为什么」）⭐⭐⭐⭐⭐
                let reason = error.localizedDescription
                if let self {
                    self.note(Self.stamp() + " ✗ 失败 " + Self.elapsed(began) + " " + reason
                              + " " + Self.shortURL(src))
                    self.diagLock.withLock { self.failureText[page] = reason }
                }
            }
            // ⚠️⚠️⚠️ **UIKit 只能在主线程动** ⇒ 控制器那边收到回调会设 imageView.image
            //   ⇒ 以前这个回调跑在【后台线程】⇒ 不顺、还可能崩 ⇒ 现在回主线程 ⭐⭐⭐
            await MainActor.run { self?.finish(page, token: token, image: image, cancelled: Task.isCancelled) }
        }
    }

    /// ⭐⭐⭐ **比例先到了**（图还没解码完）⇒ 记下来并通知版面重排（主线程）
    private func aspectKnown(_ page: ComicPage, _ ratio: CGFloat) {
        if let old = aspects[page], abs(old - ratio) < 0.001 { return }
        aspects[page] = ratio
        scheduleAspectsSave()
        onUpdate?(page)
    }

    private func finish(_ page: ComicPage, token: UUID, image: UIImage?, cancelled: Bool) {
        // ⚠️ 旧任务晚到：token 已换 ⇒ 既不清新任务，也不覆盖它的结果
        guard tokens[page] == token else { return }
        tokens[page] = nil
        tasks[page] = nil
        guard !cancelled else {
            pump()
            return
        }
        if let image, image.size.width > 0 {
            let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            cache.setObject(image, forKey: Self.key(page), cost: cost)
            cachedKeys.insert(page)
            aspects[page] = image.size.height / image.size.width
            scheduleAspectsSave()
        } else {
            failures.insert(page)
        }
        onUpdate?(page)
        pump()
    }

    /// ⭐⭐⭐ **比例持久化**（2026-12-14）：攒 0.8 秒安静期再写盘，重开书本版面不用先排 4:3 ⭐⭐⭐
    private func scheduleAspectsSave() {
        aspectsSaveTask?.cancel()
        aspectsSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, !Task.isCancelled else { return }
            self.persistAspects()
        }
    }

    private func persistAspects() {
        let map = Dictionary(uniqueKeysWithValues: aspects.map { ("\($0.key.chapter)#\($0.key.page)", Double($0.value)) })
        let store = session.service.store
        let bookUrl = session.book.bookUrl
        Task.detached(priority: .utility) { store.saveAspects(map, bookUrl: bookUrl) }
    }

    private static func key(_ page: ComicPage) -> NSString {
        "\(page.chapter)#\(page.page)" as NSString
    }
}

/// 超长图解码闸：高宽比 ≥ 4 的图依次解码（actor 天然串行）⇒ 最多 1 张同时进行
actor ComicLongImageGate {
    static let shared = ComicLongImageGate()

    func decode(_ data: Data, pixelWidth: CGFloat) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        guard let decoded = ComicDecoder.decode(data, pixelWidth: pixelWidth) else { return nil }
        return decoded.preparingForDisplay() ?? decoded
    }
}

nonisolated enum ComicDecoder {
    /// ⭐⭐⭐⭐⭐ **只读图片头拿长宽比（不解码）**（2026-12-08 用户：「漫画滑动一顿一顿的」）⭐⭐⭐⭐⭐
    ///   ⇒ 条漫的版面高度按比例算 ⇒ 比例越早知道，滑动中越少改 contentSize ⇒ 不再一顿一顿 ⭐⭐⭐
    static func aspect(of data: Data) -> CGFloat? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              // ⚠️⚠️ properties 在 guard 里**已经是非可选** ⇒ 不能用可选链（CI 实锤过这个错）
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        return CGFloat(height / width)
    }

    /// ⭐⭐⭐⭐⭐ **一张图允许解码到多少像素**（2026-12-21 · 图片引擎 ①）⭐⭐⭐⭐⭐
    ///   ⇒ **按屏宽推**（屏宽px² × 3）：1179px 宽 ⇒ 约 4.17M 像素 ≈ 16MB 一张 ⭐⭐⭐
    ///   ⇒ 以前固定 10M ⇒ 一张长条漫画 ≈ 40MB ⇒ 缓存只装 4 张 ⇒ 反复重解码 ⇒ 掉帧 ⭐⭐⭐
    ///   ⇒ ⚠️ 不用 `UIScreen`（只能在主线程读，而解码在后台线程）⭐⭐⭐
    static func decodePixelBudget(forPixelWidth width: CGFloat) -> Double {
        max(1_200_000, Double(width) * Double(width) * 3)
    }

    /// 缩到目标宽度并立即解码；超长条图再按总像素限一次，避免单张图占用几百兆内存
    static func decode(_ data: Data, pixelWidth: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return UIImage(data: data)?.preparingForDisplay()
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        guard width > 0, height > 0 else { return UIImage(data: data)?.preparingForDisplay() }
        var scale = min(1, Double(pixelWidth) / width)
        // ⭐⭐⭐⭐⭐ **总像素上限按「一屏的量级」算**（2026-12-21 · 图片引擎 ①）⭐⭐⭐⭐⭐
        //   ⇒ 以前固定 10M ⇒ 一张长条漫画 ≈ **40MB** ⇒ 缓存只装 4 张
        //     ⇒ 预取 12 张 ⇒ 反复重下载 + 重解码 ⇒ 掉帧 ⭐⭐⭐
        //   ⇒ 现在按屏宽推（4.17M ≈ 16MB）⇒ 缓存装得下十几张 ⇒ 预取不再空转 ⭐⭐⭐
        let maxPixels = Self.decodePixelBudget(forPixelWidth: pixelWidth)
        if width * height * scale * scale > maxPixels { scale = (maxPixels / (width * height)).squareRoot() }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, (max(width, height) * scale).rounded()),
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return UIImage(data: data)?.preparingForDisplay()
        }
        return UIImage(cgImage: image)
    }
}

#endif  // #if os(iOS)
