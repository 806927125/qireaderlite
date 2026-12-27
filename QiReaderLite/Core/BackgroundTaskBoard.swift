import Foundation

// ⭐⭐⭐ 后台任务中心（build 1038 · 2026-12-26「全做」清单 P3 第 1 项）⭐⭐⭐
//
// 一块**统一的任务看板**：谁在跑、跑到哪、能不能停/重来
//   · 离线下载（整本缓存）→ 直接读引擎 `CacheDownloadManager.tasks`（真身在那里，这里不复制）
//   · 其它长任务（书源测速 / 批量修源 / 追更扫描）→ 登记到这块看板（BackgroundTask）
//
// 这文件是**纯逻辑**（纯 Foundation ⇒ Linux 沙盒能真编真测）：队列入队 / 开跑 / 进度 / 完成 / 暂停 / 继续 /
// 取消 / 重试 / 清历史；宿主 UI 在 Features/Settings/TaskCenterScreen.swift（只画 + 落盘）

enum BackgroundTaskKind: String, Codable, CaseIterable {
    case download, speedTest, aiFix, update

    var title: String {
        switch self {
        case .download: return "离线下载"
        case .speedTest: return "书源测速"
        case .aiFix: return "批量修源"
        case .update: return "追更检查"
        }
    }

    var icon: String {
        switch self {
        case .download: return "arrow.down.circle"
        case .speedTest: return "speedometer"
        case .aiFix: return "wand.and.stars"
        case .update: return "arrow.triangle.2.circlepath"
        }
    }

    /// 「同一时刻只跑一个」的任务类型（测速/修源/追更是一次性的）；下载由引擎自己管并发
    var serial: Bool { self != .download }
}

enum BackgroundTaskState: String, Codable {
    case queued, running, paused, done, failed, cancelled

    /// 还没结束（占着「进行中」名额）
    var isActive: Bool { self == .queued || self == .running || self == .paused }

    var title: String {
        switch self {
        case .queued: return "排队中"
        case .running: return "进行中"
        case .paused: return "已暂停"
        case .done: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }
}

struct BackgroundTask: Codable, Identifiable, Equatable {
    let id: String
    var kind: BackgroundTaskKind
    var title: String
    /// 副标题 / 说明（例如「共 12 个启用书源」）
    var detail: String
    /// 总步数（0 = 不知道，进度条走不定长）
    var total: Int
    /// 已完成步数
    var done: Int
    var state: BackgroundTaskState
    /// 失败原因 / 完成摘要
    var message: String
    var createdAt: Double
    var finishedAt: Double?

    /// 0…1（total 未知时：跑着 = 0，结束 = 1）
    var fraction: Double {
        if total > 0 { return min(1, max(0, Double(done) / Double(total))) }
        return state == .done ? 1 : 0
    }

    /// 「3 / 12」这类进度文本（不知道总数就不显示）
    var progressText: String { total > 0 ? "\(min(done, total)) / \(total)" : "" }

    /// 能不能重来（失败 / 取消 / 完成都行 —— 重试=重新排队）
    var canRetry: Bool { state == .failed || state == .cancelled || state == .done }

    /// 能不能取消（排队/进行中/暂停 才能取消）
    var canCancel: Bool { state.isActive }
}

/// 看板状态机（值类型 ⇒ 好测：每条转移都有断言）
struct BackgroundTaskBoard: Codable, Equatable {
    private(set) var tasks: [BackgroundTask] = []
    /// 历史保留条数（已完成/失败/取消的最多留这么多）
    static let historyLimit = 30
    /// 同时「进行中」的名额（同一时刻只跑一个串行任务 + 一个下载任务）
    static let serialSlots = 1

    // MARK: 查

    func task(id: String) -> BackgroundTask? { tasks.first { $0.id == id } }

    /// 还没结束的任务（排队 / 跑着 / 暂停）
    var activeCount: Int { tasks.filter { $0.state.isActive }.count }
    var runningCount: Int { tasks.filter { $0.state == .running }.count }
    var queuedCount: Int { tasks.filter { $0.state == .queued }.count }

    /// 下一个该开跑的（串行名额没占满时，取最早的排队任务）
    func nextRunnable() -> String? {
        let running = tasks.filter { $0.state == .running && $0.kind.serial }.count
        guard running < BackgroundTaskBoard.serialSlots else { return nil }
        return tasks.first { $0.state == .queued && $0.kind.serial }?.id
    }

    // MARK: 改

    @discardableResult
    mutating func enqueue(kind: BackgroundTaskKind, title: String, detail: String = "", total: Int = 0,
                          now: Double = Date().timeIntervalSince1970, id: String? = nil) -> String {
        let taskID = id ?? UUID().uuidString
        tasks.append(BackgroundTask(id: taskID, kind: kind, title: title, detail: detail,
                                   total: max(0, total), done: 0, state: .queued,
                                   message: "", createdAt: now, finishedAt: nil))
        return taskID
    }

    @discardableResult
    mutating func start(id: String) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state == .queued else { return false }
        tasks[i].state = .running
        return true
    }

    @discardableResult
    mutating func progress(id: String, done: Int) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state == .running else { return false }
        var value = max(0, done)
        if tasks[i].total > 0 { value = min(value, tasks[i].total) }
        tasks[i].done = value
        return true
    }

    /// 跑完：ok = 成功（done）/ 失败（failed）；顺带把 done 补到 total
    @discardableResult
    mutating func finish(id: String, ok: Bool = true, message: String = "",
                         now: Double = Date().timeIntervalSince1970) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state.isActive else { return false }
        tasks[i].state = ok ? .done : .failed
        if ok, tasks[i].total > 0 { tasks[i].done = tasks[i].total }
        tasks[i].message = message
        tasks[i].finishedAt = now
        pruneHistory()
        return true
    }

    @discardableResult
    mutating func pause(id: String) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state == .running else { return false }
        tasks[i].state = .paused
        return true
    }

    @discardableResult
    mutating func resume(id: String) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state == .paused else { return false }
        tasks[i].state = .running
        return true
    }

    @discardableResult
    mutating func cancel(id: String, now: Double = Date().timeIntervalSince1970) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].state.isActive else { return false }
        tasks[i].state = .cancelled
        tasks[i].message = "已取消"
        tasks[i].finishedAt = now
        pruneHistory()
        return true
    }

    /// 重试：失败 / 取消 / 完成 ⇒ 重新排队（进度清零）
    @discardableResult
    mutating func retry(id: String) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].canRetry else { return false }
        tasks[i].state = .queued
        tasks[i].done = 0
        tasks[i].message = ""
        tasks[i].finishedAt = nil
        return true
    }

    @discardableResult
    mutating func remove(id: String) -> Bool {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return false }
        tasks.remove(at: i)
        return true
    }

    /// 清掉所有已结束的（历史）；还在跑的不动
    @discardableResult
    mutating func clearFinished() -> Int {
        let before = tasks.count
        tasks.removeAll { !$0.state.isActive }
        return before - tasks.count
    }

    /// 历史只留最近 N 条（按结束时间倒序判断；进行中的一律保留）
    mutating func pruneHistory(limit: Int = BackgroundTaskBoard.historyLimit) {
        let finished = tasks.filter { !$0.state.isActive }
            .sorted { ($0.finishedAt ?? $0.createdAt) > ($1.finishedAt ?? $1.createdAt) }
        guard finished.count > limit else { return }
        let drop = Set(finished.dropFirst(limit).map { $0.id })
        tasks.removeAll { drop.contains($0.id) }
    }

    // MARK: 落盘

    static func decode(_ data: Data) -> BackgroundTaskBoard {
        guard let board = try? JSONDecoder().decode(BackgroundTaskBoard.self, from: data) else { return BackgroundTaskBoard() }
        return board
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}