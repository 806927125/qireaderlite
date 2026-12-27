import Foundation

// ⭐⭐⭐ 限速与反爬（build 1044 · 2026-12-27「全做」清单 P3 第 4 项）⭐⭐⭐
//
// 一句话：请求别打太快 —— ① 给书源统一补「并发率」（引擎两次请求之间等这么久）
//                      ② 宿主自己发的请求（图片 / 影视接口）按主机礼让 + 遇 403/429 自动冷却
//
// 口径：
//   · 间隔 rateLimit.intervalMs（0 = 不限；0 / 500 / 1000 / 2000 / 3000 五档）
//   · 引擎的 `concurrentRate` 就是「n 毫秒」字符串（见引擎 HTTP.swift 注释）⇒ 我们只补「没设的」源，
//     站方自己写了并发率的不动（尊重站方设置）
//   · 反爬：403（被拒）/ 429（太频繁）/ 503（站方挡了一下）⇒ 冷却该主机；连着被拒就翻倍（封顶 10 分钟）
//   · 图片 / 影视接口是否跟着礼让：rateLimit.imagePacing / rateLimit.videoPacing（默认开）
//
// 纯 Foundation（UserDefaults + 锁 + Date）⇒ 沙盒能真编真测

enum RateLimitPolicy {
    static let intervalKey = "rateLimit.intervalMs"
    static let cooldownEnabledKey = "rateLimit.cooldownEnabled"
    static let cooldownSecondsKey = "rateLimit.cooldownSeconds"
    static let imagePacingKey = "rateLimit.imagePacing"
    static let videoPacingKey = "rateLimit.videoPacing"

    /// 可选档位（毫秒）—— 0 = 不限
    static let intervalChoices = [0, 500, 1000, 2000, 3000]
    static let maxIntervalMs = 5000
    static let defaultCooldownSeconds = 60
    static let minCooldownSeconds = 10
    static let maxCooldownSeconds = 600

    // MARK: - 间隔

    static func clampInterval(_ ms: Int) -> Int { min(maxIntervalMs, max(0, ms)) }

    static func intervalMs(defaults: UserDefaults = .standard) -> Int {
        let raw = (defaults.object(forKey: intervalKey) as? NSNumber)?.intValue ?? 0
        return clampInterval(raw)
    }

    static func setIntervalMs(_ ms: Int, defaults: UserDefaults = .standard) {
        defaults.set(clampInterval(ms), forKey: intervalKey)
    }

    /// 引擎书源的 `concurrentRate`：`"n"` = 两次请求间隔 n 毫秒（`"0"` = 不限）
    static func concurrentRate(forIntervalMs ms: Int) -> String { String(clampInterval(ms)) }

    /// 这个源要不要被「统一限速」补上：没写（nil）/ 空串 / "0" ⇒ 要补
    static func needsFill(existing: String?) -> Bool {
        let t = (existing ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t == "0"
    }

    /// 统一限速计划：只补「没设并发率」的源（返回它们的 bookSourceUrl）
    static func fillPlan(sources: [(url: String, existing: String?)]) -> [String] {
        sources.compactMap { needsFill(existing: $0.existing) ? $0.url : nil }
    }

    /// 已经设了并发率的源数
    static func configuredCount(sources: [(url: String, existing: String?)]) -> Int {
        sources.filter { !needsFill(existing: $0.existing) }.count
    }

    // MARK: - 反爬

    /// 遇到 403 / 429 自动冷却（默认开）
    static func cooldownEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: cooldownEnabledKey) == nil ? true : defaults.bool(forKey: cooldownEnabledKey)
    }

    static func clampCooldown(_ s: Int) -> Int {
        min(maxCooldownSeconds, max(minCooldownSeconds, s))
    }

    static func cooldownSeconds(defaults: UserDefaults = .standard) -> Int {
        let raw = (defaults.object(forKey: cooldownSecondsKey) as? NSNumber)?.intValue ?? 0
        return raw > 0 ? clampCooldown(raw) : defaultCooldownSeconds
    }

    static func imagePacing(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: imagePacingKey) == nil ? true : defaults.bool(forKey: imagePacingKey)
    }

    static func videoPacing(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: videoPacingKey) == nil ? true : defaults.bool(forKey: videoPacingKey)
    }

    /// 反爬认哪些状态码：403（被拒）/ 429（太频繁）/ 503（站方挡了一下）
    static func isAntiCrawlStatus(_ code: Int) -> Bool {
        code == 403 || code == 429 || code == 503
    }

    /// 冷却退避：base × 2^(连挂-1)，封顶 maxCooldownSeconds
    static func backoffSeconds(streak: Int, base: Int) -> Int {
        let n = max(1, streak)
        var v = clampCooldown(base)
        if n > 1 {
            for _ in 1..<n { v = min(maxCooldownSeconds, v * 2) }
        }
        return min(maxCooldownSeconds, v)
    }
}

// ⭐⭐⭐ 宿主请求的「礼让」（build 1044 · P3-4）⭐⭐⭐
//
// 每个主机记两件事：
//   nextAllowed[host]   下一发最早什么时候能发（按 intervalMs 排开）
//   coolingUntil[host]  403/429 之后的冷却到什么时候（连着被拒 ⇒ 翻倍）
// ⇒ 发请求前 `pace(host:)`（同步，给影视 JS 宿主）/ `waitTurn(host:)`（异步，给图片引擎）
// ⇒ 收到响应 `noteResponse(host:statusCode:)`

final class HostPacer: @unchecked Sendable {
    static let shared = HostPacer()

    private let lock = NSLock()
    private var nextAllowed: [String: Date] = [:]
    private var coolingUntil: [String: Date] = [:]
    private var streaks: [String: Int] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// URL 的主机名（小写）
    static func host(of url: String) -> String? {
        guard let h = URL(string: url)?.host?.lowercased(), !h.isEmpty else { return nil }
        return h
    }

    /// 这个主机当前还要等多少毫秒（0 = 现在就能发）
    func waitMs(host: String, now: Date = Date()) -> Int {
        let h = host.lowercased()
        lock.lock()
        var until = nextAllowed[h]
        if let c = coolingUntil[h], until == nil || c > until! { until = c }
        lock.unlock()
        guard let until else { return 0 }
        return max(0, Int((until.timeIntervalSince(now) * 1000).rounded()))
    }

    /// 记一次「要发了」⇒ 下一次得等到 now + intervalMs
    func noteSent(host: String, now: Date = Date()) {
        let h = host.lowercased()
        let ms = RateLimitPolicy.intervalMs(defaults: defaults)
        lock.lock()
        nextAllowed[h] = now.addingTimeInterval(Double(ms) / 1000)
        lock.unlock()
    }

    /// 同步礼让（影视 JS 宿主是同步网络 ⇒ 直接睡；最多睡 10 秒）
    func pace(host: String) {
        let ms = min(10_000, waitMs(host: host))
        if ms > 0 { Thread.sleep(forTimeInterval: Double(ms) / 1000) }
        noteSent(host: host)
    }

    /// 异步礼让（图片引擎等 async 路径）
    func waitTurn(host: String) async {
        while true {
            let ms = min(10_000, waitMs(host: host))
            if ms <= 0 { break }
            try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
        }
        noteSent(host: host)
    }

    /// 记一次响应：反爬状态码 ⇒ 冷却（退避）；正常响应 ⇒ 清零连挂
    /// - Returns: 冷却秒数（0 = 没触发冷却）
    @discardableResult
    func noteResponse(host: String, statusCode: Int, now: Date = Date()) -> Int {
        let h = host.lowercased()
        lock.lock()
        if RateLimitPolicy.isAntiCrawlStatus(statusCode), RateLimitPolicy.cooldownEnabled(defaults: defaults) {
            let n = (streaks[h] ?? 0) + 1
            streaks[h] = n
            let secs = RateLimitPolicy.backoffSeconds(streak: n, base: RateLimitPolicy.cooldownSeconds(defaults: defaults))
            coolingUntil[h] = now.addingTimeInterval(Double(secs))
            lock.unlock()
            return secs
        }
        if statusCode >= 200 && statusCode < 400 {
            streaks[h] = 0
            coolingUntil[h] = nil
        }
        lock.unlock()
        return 0
    }

    /// 当前冷却 / 连挂快照（面板、诊断用）
    func snapshot(now: Date = Date()) -> [(host: String, waitMs: Int, streak: Int)] {
        lock.lock()
        let hosts = Set(nextAllowed.keys).union(coolingUntil.keys)
        let rows: [(host: String, waitMs: Int, streak: Int)] = hosts.map { h -> (String, Int, Int) in
            var until = nextAllowed[h]
            if let c = coolingUntil[h], until == nil || c > until! { until = c }
            let ms = until.map { max(0, Int($0.timeIntervalSince(now) * 1000)) } ?? 0
            return (h, ms, streaks[h] ?? 0)
        }.filter { $0.1 > 0 }
        lock.unlock()
        return rows.sorted { $0.1 > $1.1 }
    }

    func reset() {
        lock.lock()
        nextAllowed = [:]
        coolingUntil = [:]
        streaks = [:]
        lock.unlock()
    }
}
