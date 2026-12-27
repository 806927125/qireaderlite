import Foundation
import UserNotifications
import BackgroundTasks

// ⭐⭐⭐⭐⭐ **书架追更中心**（2026-12-16 用户拍板：「书架追更通知」）⭐⭐⭐⭐⭐
//
// 三条通道，同一份检查逻辑：
//   ① **手动**：书架「我的藏书」标题行的刷新按钮 ⇒ checkAndReport(notify: false) ⇒ Toast 报结果
//   ② **后台**：BGAppRefreshTask（系统择机唤醒，约 ≥15 分钟一次）⇒ checkAndReport(notify: true)
//      ⇒ 有增量就发本地通知（UNUserNotificationCenter，不需要服务器）⭐⭐⭐
//   ③ **看书即消**：详情页目录一到手 ⇒ markSeen ⇒ 书架卡上的「N 章新」徽章清掉 ⭐⭐⭐
//
// ⚠️ 增量的口径：`seenChapterCount`（用户上次打开书时的正章节总数）与
//   `knownChapterCount`（最近一次检查拉到的总数）的差 ⇒ **第一次检查只记基线不报更新**
//   （不然装了新版第一次检查会把整本书都当成「新章节」轰炸用户）⭐⭐⭐
//
// ⚠️ BGTaskScheduler 的注册必须在 App.init 里（didFinishLaunching 结束前），
//   且 Info.plist 必须声明 BGTaskSchedulerPermittedIdentifiers + UIBackgroundModes(fetch/processing) ⭐⭐⭐
@MainActor
final class ShelfUpdateCenter: ObservableObject {
    static let shared = ShelfUpdateCenter()
    static let taskID = "com.qireaderlite.shelfrefresh"
    static let notifyKey = "shelf.notifyUpdates"

    @Published private(set) var isChecking = false
    @Published private(set) var notificationsEnabled: Bool
    @Published private(set) var lastCheckAt: Date?

    /// App 启动时挂上来（weak：Store 的命由 App 的 @StateObject 管）
    weak var library: LibraryStore?
    weak var sources: SourceStore?

    private init() {
        notificationsEnabled = UserDefaults.standard.bool(forKey: Self.notifyKey)
    }

    func attach(library: LibraryStore, sources: SourceStore) {
        self.library = library
        self.sources = sources
    }

    // MARK: - 通知开关（开之前先要权限；被拒了就明说去哪儿开）

    func setNotificationsEnabled(_ want: Bool) async {
        guard want != notificationsEnabled else { return }
        if want {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            var granted = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if !granted {
                granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            }
            guard granted else {
                Toast.show("通知权限没开：去 系统设置 → 轻阅 → 通知 里允许，再回来开")
                return
            }
        }
        notificationsEnabled = want
        UserDefaults.standard.set(want, forKey: Self.notifyKey)
        if want { scheduleBackgroundRefresh() }
    }

    // MARK: - 检查

    struct Report {
        var checked = 0
        var failed = 0
        var updated: [(name: String, delta: Int)] = []

        var summary: String {
            if updated.isEmpty {
                return failed > 0
                    ? "检查了 \(checked) 本，没有更新（\(failed) 本失败）"
                    : "检查了 \(checked) 本，没有更新"
            }
            let parts = updated.prefix(3).map { "《\($0.name)》\($0.delta) 章" }
            let tail = updated.count > 3 ? " 等 \(updated.count) 本" : ""
            return "有更新：" + parts.joined(separator: "、") + tail
        }
    }

    /// 并发刷新全书架目录，比对增量。串行会太慢（大灰狼一条线路不通要等超时）⇒ 3 路并发。
    @discardableResult
    func checkAndReport(notify: Bool) async -> Report {
        var report = Report()
        guard !isChecking, let library, let sources, library.isLoaded else { return report }
        isChecking = true
        defer { isChecking = false; lastCheckAt = Date() }

        let jobs: [(id: String, book: Book, source: BookSource)] = library.items.compactMap { item in
            // ⭐⭐⭐ 私密书跳过（2026-12-16 私密书架）：书名不许出现在通知/Toast 里 ⭐⭐⭐
            guard !item.inPrivateShelf, let s = sources.source(id: item.book.origin) else { return nil }
            return (item.book.id, item.book, s)
        }
        var pending = jobs.makeIterator()
        // ⭐ 自动追更下载（build 1043 · P3-3）：有更新的书（带目录）先攒起来，循环完再入离线下载队列
        var pendingDownload: [(book: Book, source: BookSource, chapters: [Chapter])] = []
        await withTaskGroup(of: (String, Int?, String, [Chapter]).self) { group in
            func addNext() -> Bool {
                guard let job = pending.next() else { return false }
                group.addTask {
                    let r = await Self.fetchToc(book: job.book, source: job.source)
                    return (job.id, r?.count, r?.lastTitle ?? "", r?.chapters ?? [])
                }
                return true
            }
            for _ in 0..<3 { if !addNext() { break } }
            while let (id, count, lastTitle, chapters) = await group.next() {
                // BG 任务到期 ⇒ 立刻收手（已查的照常入账，没查的下轮再说）
                if Task.isCancelled { group.cancelAll(); break }
                _ = addNext()
                guard let count, count > 0 else { report.failed += 1; continue }
                report.checked += 1
                guard let item = library.item(for: id) else { continue }
                let seenBefore = item.seenChapterCount
                library.update(id) { it in
                    it.knownChapterCount = count
                    // ⭐⭐⭐ 第一次检查只记基线（不报更新）⭐⭐⭐
                    if it.seenChapterCount == nil { it.seenChapterCount = count }
                    if !lastTitle.isEmpty { it.book.lastChapter = lastTitle }
                }
                if let seen = seenBefore, count > seen {
                    report.updated.append((item.book.name, count - seen))
                    // ⭐ 有新章 ⇒ 记下来，稍后自动入离线下载队列（build 1043）
                    if let src = sources.source(id: item.book.origin), !chapters.isEmpty {
                        pendingDownload.append((item.book, src, chapters))
                    }
                }
            }
        }
        if notify { postNotification(report.updated) }
        // ⭐⭐⭐ 通知中心（build 1039 · P3-2）：有更新就留一条痕迹（跟本地通知同一份摘要）
        if !report.updated.isEmpty {
            let parts = report.updated.prefix(3).map { "《\($0.name)》更新 \($0.delta) 章" }
            let detail = parts.joined(separator: "、") + (report.updated.count > 3 ? " 等 \(report.updated.count) 本" : "")
            NoticeCenter.shared.post(kind: .update, title: "书架追更", detail: detail)
        }
        // ⭐⭐⭐ 自动追更下载（build 1043 · P3-3）：开着开关 ⇒ 有新章的书自动进离线下载队列 ⭐⭐⭐
        //   （队列/去重/已缓存跳过/失败重试都归引擎 CacheDownloadManager；看板记一条任务，通知中心留一条痕）
        if AutoUpdateDownload.isEnabled(), !pendingDownload.isEmpty {
            await autoDownload(pendingDownload)
        }
        return report
    }

    /// 自动追更下载：把「有新章」的书按上限补齐（只补 seen 之后的新章；第一次检查的基线不算）
    @MainActor
    private func autoDownload(_ jobs: [(book: Book, source: BookSource, chapters: [Chapter])]) async {
        let limit = AutoUpdateDownload.limit()
        let taskID = BackgroundTaskCenter.shared.enqueue(kind: .update, title: "自动追更下载",
                                                         detail: "\(jobs.count) 本有新章", total: jobs.count)
        BackgroundTaskCenter.shared.start(taskID)
        var queued: [(name: String, chapters: Int)] = []
        for (index, job) in jobs.enumerated() {
            defer { BackgroundTaskCenter.shared.progress(taskID, done: index + 1) }
            let seen = library?.item(for: job.book.id)?.seenChapterCount
            let plain = job.chapters.filter { !$0.isVolume }.count
            guard let range = AutoUpdateDownload.plan(seen: seen, total: plain, limit: limit) else { continue }
            // 整本入队 ⇒ 引擎把已缓存的章跳过 ⇒ 实际上只补新章（目录口径与阅读器一致）
            if OfflineCenter.shared.enqueue(book: job.book, chapters: job.chapters, source: job.source) {
                queued.append((job.book.name, range.count))
            }
        }
        let detail = AutoUpdateDownload.summary(queued: queued)
        BackgroundTaskCenter.shared.finish(taskID, ok: true, message: detail)
        if !queued.isEmpty {
            NoticeCenter.shared.post(kind: .update, title: "自动追更下载", detail: detail)
        }
    }

    /// 用户打开这本书 ⇒ 目录到手时把「看到的总数」推到最新 ⇒ 徽章清零
    func markSeen(bookId: String, plainCount: Int) {
        guard plainCount > 0 else { return }
        library?.update(bookId) { it in
            it.seenChapterCount = plainCount
            it.knownChapterCount = max(it.knownChapterCount ?? 0, plainCount)
        }
    }

    /// 拉一本书的目录（30 秒 UI 级上限；站方多线路兜底可能等很久，不能让它拖死整轮检查）
    private nonisolated static func fetchToc(book: Book, source: BookSource) async -> (count: Int, lastTitle: String, chapters: [Chapter])? {
        let tocURL = book.tocUrl.isEmpty ? book.cleanBookUrl : book.tocUrl
        do {
            let res = try await withThrowingTaskGroup(of: SourceService.TocResult.self) { group -> SourceService.TocResult in
                group.addTask {
                    try await SourceService.shared.tocDetailed(
                        source: source, tocUrl: tocURL, bookUrl: book.cleanBookUrl, book: book)
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                    throw CancellationError()
                }
                guard let first = try await group.next() else { throw CancellationError() }
                group.cancelAll()
                return first
            }
            let plain = res.chapters.filter { !$0.isVolume }
            guard !plain.isEmpty else { return nil }
            return (plain.count, plain.last?.title ?? "", res.chapters)
        } catch {
            return nil
        }
    }

    // MARK: - 本地通知

    private func postNotification(_ updated: [(name: String, delta: Int)]) {
        guard notificationsEnabled, !updated.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "书架追更"
        let parts = updated.prefix(3).map { "《\($0.name)》更新 \($0.delta) 章" }
        content.body = parts.joined(separator: "、") + (updated.count > 3 ? " 等 \(updated.count) 本有更新" : "")
        content.sound = .default
        let req = UNNotificationRequest(identifier: "shelf-update-\(Int(Date().timeIntervalSince1970))",
                                        content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: - 后台刷新（BGAppRefreshTask）

    /// ⚠️ 必须在 App.init 调（didFinishLaunching 之前注册是硬要求，晚注册直接抛异常）
    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            let work = Task { @MainActor in
                guard let refresh = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                _ = await ShelfUpdateCenter.shared.checkAndReport(notify: true)
                ShelfUpdateCenter.shared.scheduleBackgroundRefresh()
                refresh.setTaskCompleted(success: !Task.isCancelled)
            }
            // 到期只取消工作（Task 是 Sendable ⇒ 这个 @Sendable 闭包不捕获任何主线程状态）
            task.expirationHandler = { work.cancel() }
        }
    }

    /// 退后台时预约下一次系统唤醒（最早 1 小时后；实际时机系统说了算）
    func scheduleBackgroundRefresh() {
        guard notificationsEnabled else { return }
        let req = BGAppRefreshTaskRequest(identifier: Self.taskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}