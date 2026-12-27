import Foundation

// ⭐⭐⭐ 定时巡检（build 1044 · 2026-12-27「全做」清单 P3 第 9 项）⭐⭐⭐
//
// 一句话：隔一段时间（默认 24 小时）自动跑一轮「书源体检」（SourceHealthStore.checkAll）
//   ⇒ 结果进通知中心（新增失效 N 个）+ 后台任务看板留一条
//
// 口径：
//   · 开关 patrol.enabled（默认关：巡检会真发请求 ⇒ 由用户自己打开）
//   · 间隔 patrol.intervalHours（默认 24；可选 6 / 12 / 24 / 72，夹 1…168）
//   · 该不该跑：开着 + 从没跑过，或距上次超过间隔
//   · 纯 Foundation 的部分：开关 / 间隔 / 该不该跑 / 上次跑的时间 / 摘要文案
//   · 真跑检测的那半在 Features/Sources/SourcePatrolCenter.swift（要 SourceStore + 通知 + 看板）

enum SourcePatrol {
    static let enabledKey = "patrol.enabled"
    static let intervalKey = "patrol.intervalHours"
    static let lastRunKey = "patrol.lastRunAt"
    static let lastSummaryKey = "patrol.lastSummary"

    static let intervalChoices = [6, 12, 24, 72]
    static let defaultIntervalHours = 24

    /// 开关（默认关）
    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) == nil ? false : defaults.bool(forKey: enabledKey)
    }

    static func clampInterval(_ h: Int) -> Int { min(168, max(1, h)) }

    static func intervalHours(defaults: UserDefaults = .standard) -> Int {
        let raw = (defaults.object(forKey: intervalKey) as? NSNumber)?.intValue ?? 0
        return raw > 0 ? clampInterval(raw) : defaultIntervalHours
    }

    static func lastRun(defaults: UserDefaults = .standard) -> Date? {
        let t = defaults.double(forKey: lastRunKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static func setLastRun(_ date: Date, defaults: UserDefaults = .standard) {
        defaults.set(date.timeIntervalSince1970, forKey: lastRunKey)
    }

    static func lastSummary(defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: lastSummaryKey) ?? ""
    }

    static func setLastSummary(_ s: String, defaults: UserDefaults = .standard) {
        defaults.set(s, forKey: lastSummaryKey)
    }

    /// 该不该跑：开着 + 从没跑过或距上次超过间隔
    static func due(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        guard isEnabled(defaults: defaults) else { return false }
        guard let last = lastRun(defaults: defaults) else { return true }
        return now.timeIntervalSince(last) >= Double(intervalHours(defaults: defaults)) * 3600
    }

    /// 还要多久到点（秒；0 = 现在就该跑）
    static func secondsUntilNext(now: Date = Date(), defaults: UserDefaults = .standard) -> TimeInterval {
        guard let last = lastRun(defaults: defaults) else { return 0 }
        let span = Double(intervalHours(defaults: defaults)) * 3600
        return max(0, span - now.timeIntervalSince(last))
    }

    /// 人话：「还有 3 小时 20 分钟」「到点了」
    static func nextRunText(now: Date = Date(), defaults: UserDefaults = .standard) -> String {
        let s = secondsUntilNext(now: now, defaults: defaults)
        if s <= 0 { return "到点了，下次进书源页会自动巡检" }
        let h = Int(s / 3600)
        let m = Int((s - Double(h) * 3600) / 60)
        return h > 0 ? "还有 \(h) 小时 \(m) 分钟" : "还有 \(max(1, m)) 分钟"
    }

    /// 结果摘要：「巡检 42 个源 · 正常 39 · 失效 3（新增 1）」
    static func summary(total: Int, ok: Int, dead: Int, newDead: Int) -> String {
        var s = "巡检 \(total) 个源 · 正常 \(ok) · 失效 \(dead)"
        if newDead > 0 { s += "（新增 \(newDead)）" }
        return s
    }
}
