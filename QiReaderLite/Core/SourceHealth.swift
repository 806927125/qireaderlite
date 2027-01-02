import Foundation
import SwiftUI

// ⭐⭐⭐⭐⭐ **书源健康看板**（2026-12-17 用户拍板：「书源健康看板」）⭐⭐⭐⭐⭐
//
//   · 每个源记一份健康档案：最近一次检测成败 / 延迟 / 连续失败次数（落盘 UserDefaults）⭐⭐⭐
//   · 连续失败 ≥3 次 = 失效源（标红）；「搜索跳过失效源」开着时全源搜索不再浪费时间试死源 ⭐⭐⭐
//   · 「连续失败自动禁用」开着时失效源直接停用（默认关：禁用是用户的决定，不偷偷做）⭐⭐⭐
//   · 检测口径与「书源测速」一致：发现分类优先、回落搜索「都市」；滑动窗口 3 并发
//     （与全源搜索同一条防线：引擎 invoke 同步阻塞线程，不许全量并发）⭐⭐⭐
//   · 被动更新：全源搜索每搜完一个源也记一笔 ⇒ 档案越用越准，不用专门跑检测 ⭐⭐⭐
//   · 定期：进书源页时若距上次检测超过 24 小时 ⇒ 自动跑一轮（可停）⭐⭐⭐

/// 单个源的健康档案
struct SourceHealthRecord: Codable, Hashable {
    var ok: Bool
    var latencyMs: Int?
    var checkedAt: Date
    var failStreak: Int
}

@MainActor
final class SourceHealthStore: ObservableObject {
    static let shared = SourceHealthStore()

    /// 连续失败多少次算失效
    static let deadStreak = 3

    /// ⭐⭐⭐⭐⭐ **build 1091（用户：「开启之后界面滑动还是掉帧」）：体检并发 3 → 2**
    ///   探针本身是重活（每源新起一个 JSContext + 8MB 栈线程 + 求值 jsLib）
    ///   ⇒ 3 线程满速跑时滚动帧被挤掉 ⇒ 滑动窗口收窄到 2，并配合「每完成一个歇 200ms」
    ///   （引擎同步阻塞线程 ⇒ 并发必须封顶这条防线不变，只是给 UI 留余量）⭐⭐⭐
    static let probeConcurrency = 2
    private static let recordsKey = "sourceHealth.records"

    private let defaults = UserDefaults.standard

    /// ⚠️ build 1085：**records 不再是 @Published** —— 1,355 条体检时每条都发 objectWillChange
    ///   ⇒ 健康看板列表会重排 1,355 次（开着看板点「立即检测」一样卡）
    ///   ⇒ 改成节拍 `revision`：只在落盘（flushIfDirty，≤2 次/秒）时 +1 ⇒ SwiftUI 跟着刷新 ⭐
    @Published private(set) var revision = 0
    private(set) var records: [String: SourceHealthRecord] = [:]
    /// 全源搜索跳过失效源（默认开）
    @Published var skipDead: Bool { didSet { defaults.set(skipDead, forKey: "sourceHealth.skipDead") } }
    /// 连续失败自动禁用（默认关）
    @Published var autoDisable: Bool { didSet { defaults.set(autoDisable, forKey: "sourceHealth.autoDisable") } }
    @Published private(set) var checking = false
    @Published private(set) var doneCount = 0
    @Published private(set) var totalCount = 0
    private var checkTask: Task<Void, Never>?

    private init() {
        skipDead = defaults.object(forKey: "sourceHealth.skipDead") as? Bool ?? true
        autoDisable = defaults.object(forKey: "sourceHealth.autoDisable") as? Bool ?? false
        if let data = defaults.data(forKey: Self.recordsKey),
           let saved = try? JSONDecoder().decode([String: SourceHealthRecord].self, from: data) {
            records = saved
        }
    }

    func isDead(_ url: String) -> Bool { (records[url]?.failStreak ?? 0) >= Self.deadStreak }

    /// 记一笔检测结果（搜索/检测共用）；自动禁用开着且连败达标 ⇒ 停用该源
    func record(_ url: String, ok: Bool, latencyMs: Int? = nil, store: SourceStore? = nil) {
        var r = records[url] ?? SourceHealthRecord(ok: ok, latencyMs: nil, checkedAt: Date(), failStreak: 0)
        r.ok = ok
        r.checkedAt = Date()
        if let latencyMs { r.latencyMs = latencyMs }
        r.failStreak = ok ? 0 : r.failStreak + 1
        records[url] = r
        // ⭐ build 1085（2027-01-01 录屏「书源页滑动卡死 ≈12 秒」根因）：
        //   以前这里每来一条就把**整张 records 表** JSON 编码 + 写 UserDefaults（还在主线程！）
        //   ⇒ 1355 个源体检 = 1355 次全量编码（O(n²)，沙盒实测 ~3s，真机更久）+ 1355 次 ~175KB 落盘
        //   ⇒ 主线程被占满 ⇒ 进书源页一滑动就整个冻住（页面什么动效都没有）
        //   ⇒ 现在：只改内存 + 标脏 + 0.5s 防抖，真正编码/落盘丢后台队列（主线程零编码）⭐⭐⭐
        markDirty()
        if !ok, autoDisable, r.failStreak >= Self.deadStreak, let store {
            store.setEnabled(false, for: url)
        }
    }

    /// 距上次检测超过 24 小时（或从没测过）⇒ 该自动跑一轮了
    var stale: Bool {
        guard let latest = records.values.map(\.checkedAt).max() else { return true }
        return Date().timeIntervalSince(latest) > 24 * 3600
    }

    /// 全量检测：滑动窗口 3 并发；force=false 时只在「过期」时跑
    func checkAll(_ store: SourceStore, force: Bool = false) {
        guard !checking else { return }
        // ⭐ build 1087：合并源只是子源外壳 ⇒ 不参与体检（子源自己会被测）
        let targets = store.enabled.filter { !AggregateSource.isAggregate($0.bookSourceUrl) }
        guard !targets.isEmpty, force || stale else { return }
        checking = true
        doneCount = 0
        totalCount = targets.count
        checkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let service = SourceService.shared
            await withTaskGroup(of: (String, Bool, Int?).self) { group in
                var pending = targets.makeIterator()
                func addNext() -> Bool {
                    guard let s = pending.next() else { return false }
                    group.addTask { await Self.probe(s, service: service) }
                    return true
                }
                for _ in 0..<Self.probeConcurrency { if !addNext() { break } }
                var finished = 0
                while let (url, ok, ms) = await group.next() {
                    if Task.isCancelled { break }
                    self.record(url, ok: ok, latencyMs: ms, store: store)
                    finished += 1
                    // ⭐ build 1085：进度每 16 条刷一次（以前每条都改 @Published ⇒ 1355 次 objectWillChange）
                    if finished % 16 == 0 || finished >= targets.count { self.doneCount = finished }
                    // 跑的过程里也定期落盘（每 64 条一次，后台编码）
                    if finished % 64 == 0 { self.flushIfDirty() }
                    // ⭐ build 1091：**每完成一个先歇 200ms 再补下一格** —— 给主线程/滚动留一口气
                    if finished < targets.count {
                        try? await Task.sleep(nanoseconds: 200_000_000)
                    }
                    if Task.isCancelled { break }
                    _ = addNext()
                }
            }
            self.checking = false
            self.doneCount = targets.count
            self.flushIfDirty()
            // ⭐ build 1091：检测收尾统一刷一次看板（检测中不刷行，结束一次到位）
            self.revision &+= 1
        }
    }

    func stop() {
        checkTask?.cancel()
        checkTask = nil
        checking = false
        flushIfDirty()
    }

    // MARK: - ⭐ build 1085：落盘合并 + 后台编码（主线程零编码）

    private var dirty = false
    private var saveScheduled = false

    /// 标脏 + 排一次 0.5s 防抖落盘（同一批里再来多少条都只落一次）
    private func markDirty() {
        dirty = true
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.saveScheduled = false
            self?.flushIfDirty()
        }
    }

    /// 立刻把当前档案落盘：**后台队列编码 + 写 UserDefaults**（主线程不碰 JSON）
    ///   ⚠️ 编码的是 records 的快照（值拷贝）⇒ 后台读它安全；UserDefaults 本身线程安全
    func flushIfDirty() {
        guard dirty else { return }
        dirty = false
        let snap = records
        let d = defaults
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snap) else { return }
            Self.writeRecords(data, defaults: d)
        }
        // ⭐ build 1091：**检测中不每 0.5s 发一次 UI 刷新**（落盘照旧在后台）——
        //   进度靠 doneCount（每 16 条一次）已够；检测中狂刷 revision 会反复唤醒 SwiftUI（滑动掉帧）
        //   ⇒ 检测结束/停止由 checkAll/stop 收尾统一 +1 ⭐⭐⭐
        if !checking { revision &+= 1 }
    }

    /// 后台写 UserDefaults（nonisolated ⇒ 可在 Task.detached 里安全调）
    private nonisolated static func writeRecords(_ data: Data, defaults: UserDefaults) {
        defaults.set(data, forKey: Self.recordsKey)
    }

    /// SwiftUI 刷新节拍：落盘时动一次（看板不再每条都重排）⭐ build 1085

    /// 单源探测：与测速同口径（发现分类优先，回落搜索「都市」）；20 秒 UI 超时
    private nonisolated static func probe(_ s: BookSource, service: SourceService) async -> (String, Bool, Int?) {
        let t0 = Date()
        // ⭐ build 1090：体检**不写分类磁盘缓存**（cacheResult: false）——
        //   1,355 个源各编码一份 KindsDTO + 写 UserDefaults 全在主线程 ⇒ 检测时 app 很卡 ⭐⭐⭐
        if let kinds = try? await withTimeout(seconds: 20, { try await service.exploreKinds(source: s, cacheResult: false) }),
           !kinds.kinds.isEmpty {
            return (s.bookSourceUrl, true, Int(Date().timeIntervalSince(t0) * 1000))
        }
        let t1 = Date()
        do {
            let books = try await withTimeout(seconds: 20) { try await service.search(source: s, keyword: "都市", page: 1) }
            return (s.bookSourceUrl, !books.isEmpty, books.isEmpty ? nil : Int(Date().timeIntervalSince(t1) * 1000))
        } catch {
            return (s.bookSourceUrl, false, nil)
        }
    }

    /// UI 级超时（引擎 op 自带超时，这里防 HUD 一直转；与一键换源同一套做法）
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