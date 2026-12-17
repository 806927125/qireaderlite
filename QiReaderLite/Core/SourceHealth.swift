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
    private static let recordsKey = "sourceHealth.records"

    private let defaults = UserDefaults.standard

    @Published private(set) var records: [String: SourceHealthRecord] = [:]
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
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.recordsKey) }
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
        let targets = store.enabled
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
                for _ in 0..<3 { if !addNext() { break } }
                while let (url, ok, ms) = await group.next() {
                    if Task.isCancelled { break }
                    _ = addNext()
                    self.record(url, ok: ok, latencyMs: ms, store: store)
                    self.doneCount += 1
                }
            }
            self.checking = false
        }
    }

    func stop() {
        checkTask?.cancel()
        checkTask = nil
        checking = false
    }

    /// 单源探测：与测速同口径（发现分类优先，回落搜索「都市」）；20 秒 UI 超时
    private nonisolated static func probe(_ s: BookSource, service: SourceService) async -> (String, Bool, Int?) {
        let t0 = Date()
        if let kinds = try? await withTimeout(seconds: 20, { try await service.exploreKinds(source: s) }),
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