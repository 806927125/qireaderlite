import Foundation

// =============================================================================
// ⭐⭐⭐⭐⭐ **年度阅读报告 + 每日阅读目标**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 数据源 = 柴阅的阅读时长账本（UserDefaults `stats.seconds`：yyyy-MM-dd → 秒）
//     口径与 ReadingTimeLedger 完全一致（gregorian + 一周从周一开始）
//   · 纯函数（传入账本 + 日期），纯 Foundation ⇒ 沙盒 swiftc 真编真跑
//   · 每日目标：今日分钟 / 目标分钟 / 进度 / 是否达标；目标值夹到 5...600（没设/乱填 ⇒ 默认 30）
// =============================================================================

struct GoalProgress: Equatable {
    var todayMinutes: Int
    var goalMinutes: Int
    /// 0...1（到目标就 1）
    var fraction: Double
    var done: Bool
}

struct YearReport: Equatable {
    var year: Int
    var totalMinutes: Int
    /// 有阅读（>0 秒）的天数
    var daysRead: Int
    /// 当年最长连续阅读天数（只算当年内）
    var longestStreak: Int
    /// 读得最多的月份（1...12；没数据 = nil）
    var bestMonth: Int?
    var bestMonthMinutes: Int
    /// 有阅读的月份数
    var activeMonths: Int
}

enum ReadingReport {
    static let defaultGoal = 30
    static let goalKey = "reader.dailyGoalMinutes"
    static let reminderKey = "reader.dailyReminder"

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 目标分钟数夹到 5...600；没设（<=0）⇒ 默认 30
    static func goalMinutes(_ raw: Int) -> Int {
        guard raw > 0 else { return defaultGoal }
        return max(5, min(600, raw))
    }

    /// 今日目标进度
    static func goal(seconds: [String: Int], goalMinutes: Int, on date: Date) -> GoalProgress {
        let g = self.goalMinutes(goalMinutes)
        let today = (seconds[dayFormatter.string(from: date)] ?? 0) / 60
        let fraction = min(1.0, Double(today) / Double(g))
        return GoalProgress(todayMinutes: today, goalMinutes: g, fraction: fraction, done: today >= g)   // hmm g >= 5 always
    }

    /// 某一年的年度报告（只看该年 1/1 - 12/31 的账）
    static func yearReport(seconds: [String: Int], year: Int) -> YearReport {
        let prefix = String(format: "%04d-", year)
        // 收集这一年的 (month, day) → 分钟
        struct Day { let month: Int; let day: Int; let minutes: Int }
        var days: [Day] = []
        var monthTotals: [Int: Int] = [:]
        var total = 0
        for (key, sec) in seconds where key.hasPrefix(prefix) && sec > 0 {
            let rest = key.dropFirst(prefix.count)
            let seg = rest.split(separator: "-")
            guard seg.count == 2, let m = Int(seg[0]), let d = Int(seg[1]), (1...12).contains(m), (1...31).contains(d) else { continue }
            let mins = sec / 60
            days.append(Day(month: m, day: d, minutes: mins))
            monthTotals[m, default: 0] += mins
            total += mins
        }
        var out = YearReport(year: year, totalMinutes: total, daysRead: days.count, longestStreak: 0,
                             bestMonth: nil, bestMonthMinutes: 0, activeMonths: monthTotals.count)
        guard !days.isEmpty else { return out }
        // 最长连续：把日期转成 Date 排序后比相邻差 1 天
        let dates = days.compactMap { d -> Date? in
            calendar.date(from: DateComponents(year: year, month: d.month, day: d.day))
        }.sorted()
        var best = 0
        var run = 0
        var prev: Date?
        for d in dates {
            if let p = prev, let diff = calendar.dateComponents([.day], from: p, to: d).day, diff == 1 {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            prev = d
        }
        out.longestStreak = best
        if let top = monthTotals.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            out.bestMonth = top.key
            out.bestMonthMinutes = top.value
        }
        return out
    }
}
