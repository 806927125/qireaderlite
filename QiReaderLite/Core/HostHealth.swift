import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **线路调度引擎（HostScheduler）· 纯逻辑**（2026-12-21 · ②）⭐⭐⭐⭐⭐
//
//  动机：现在**几套**线路策略并存 ——
//   · 宿主：LegadoCompat.ping / pingHostsFirstOK（探测）
//   · 宿主：SourceService.ensureFastLine（选线 + 30 分钟缓存 + 排队写变量）
//   · 宿主：SourceService 连续超时计数（熔断）
//   · 站方 jsLib：聚合源自己轮询 getHosts()（宿主不知道它试过哪条）
//   · 红果：另一套重试阶梯 + 冷却
//  ⇒ 彼此不知道对方 ⇒ 「刚才哪条线路好使」这个信息到处都丢 ⇒ 每次都重新试错 ⭐⭐⭐
//
//  这一层：**一张线路健康表 + 一个统一入口**；能力不新建，策略收编 ⭐⭐⭐
//
//  ⚠️ 纪律：只 import Foundation ⇒ 沙盒 swiftc 真编真跑（门禁探针）⭐⭐⭐
// ══════════════════════════════════════════════════════════════════

/// **一条线路的健康档案**
struct HostHealth: Equatable {
    /// 成功次数 / 失败次数
    var successes = 0
    var failures = 0
    /// 延迟的指数滑动平均（毫秒）
    var ewmaMs: Double = 0
    /// 最近一次成功 / 失败的时间
    var lastOK: Date?
    var lastFail: Date?
    /// 冷却到什么时候（连挂几次后进冷却）
    var cooldownUntil: Date?
    /// 连续失败次数
    var failStreak = 0

    /// ⭐⭐⭐ **冷却中**（连挂 ⇒ 先别试它）⭐⭐⭐
    func isCoolingDown(_ now: Date) -> Bool {
        guard let until = cooldownUntil else { return false }
        return until > now
    }

    /// ⭐⭐⭐ **优先级**（越大越该先试）⭐⭐⭐
    ///   · 没试过的排中间（要给它机会）
    ///   · 冷却中的排最后
    ///   · 成功多的、延迟低的排前面
    var score: Double {
        var s = Double(successes) * 10 - Double(failures) * 3
        s -= min(20, ewmaMs / 200)         // 延迟越高越靠后
        s += Double(failStreak) * -5
        return s
    }
}

/// ⭐⭐⭐ **线路健康表**（纯逻辑状态机）⭐⭐⭐
///
/// - 连挂几次进冷却（冷却多久）
/// - 选路时按健康表排序（冷却的排最后）
final class HostHealthTable: @unchecked Sendable {

    static let shared = HostHealthTable()

    /// 连挂几次进冷却
    static let failStreakToCooldown = 2
    /// 冷却时长（秒）
    static let cooldownSeconds: Double = 60

    private let lock = NSLock()
    private var table: [String: HostHealth] = [:]

    init() {}

    /// 记一次结果
    func record(host: String, ok: Bool, ms: Double = 0, now: Date = Date()) {
        lock.lock()
        var h = table[host] ?? HostHealth()
        if ok {
            h.successes += 1
            h.failStreak = 0
            h.lastOK = now
            h.cooldownUntil = nil
            h.ewmaMs = h.ewmaMs <= 0 ? ms : (h.ewmaMs * 0.7 + ms * 0.3)
        } else {
            h.failures += 1
            h.failStreak += 1
            h.lastFail = now
            if h.failStreak >= HostHealthTable.failStreakToCooldown {
                h.cooldownUntil = now.addingTimeInterval(HostHealthTable.cooldownSeconds)
            }
        }
        table[host] = h
        lock.unlock()
    }

    func health(host: String) -> HostHealth {
        lock.lock()
        let h = table[host] ?? HostHealth()
        lock.unlock()
        return h
    }

    /// ⭐⭐⭐ **排序**：好用的在前、没试过的在中、冷却中的在后 ⭐⭐⭐
    func ordered(_ hosts: [String], now: Date = Date()) -> [String] {
        lock.lock()
        let snap = table
        lock.unlock()
        let untried = hosts.filter { snap[$0] == nil }
        let cooling = hosts.filter { (snap[$0]?.isCoolingDown(now) ?? false) }
        let normal = hosts.filter { (snap[$0] != nil) && !(snap[$0]?.isCoolingDown(now) ?? false) }
        let scored = normal.sorted { (snap[$0]?.score ?? 0) > (snap[$1]?.score ?? 0) }
        return scored + untried + cooling
    }

    /// 快照（面板/诊断用）
    func snapshot() -> [String: HostHealth] {
        lock.lock()
        let s = table
        lock.unlock()
        return s
    }

    func reset() {
        lock.lock()
        table = [:]
        lock.unlock()
    }
}
