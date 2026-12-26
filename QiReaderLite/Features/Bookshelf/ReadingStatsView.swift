import SwiftUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **阅读时长统计**（2026-12-16 用户拍板：「阅读时长统计」）⭐⭐⭐⭐⭐
//
// 数据源：柴阅阅读器的 ReadingStats（UserDefaults `stats.seconds`，yyyy-MM-dd → 秒）
//   · 开书 app.stats.begin() / 合书 app.stats.end()（end 已改成立刻落盘）⭐⭐⭐
//   · 这页只读不写：今日分钟 / 本周柱状图 / 连续打卡 / 最近 5 周热力图 ⭐⭐⭐
//   · 日期口径与 ReadingStats 完全一致：gregorian + en_US_POSIX + 周一为一周之首 ⭐⭐⭐
// =============================================================================

/// 读账本：只读 UserDefaults，口径抄柴阅 ReadingStats（两边必须一致，不然数字对不上）
enum ReadingTimeLedger {
    static let key = "stats.seconds"

    static func load() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }

    static func dayKey(_ date: Date) -> String { formatter.string(from: date) }

    static func minutes(_ seconds: [String: Int], on date: Date) -> Int {
        (seconds[dayKey(date)] ?? 0) / 60
    }

    static var todayMinutes: Int { minutes(load(), on: Date()) }

    /// 本周（周一起）每天的分钟数 —— 与 ReadingStats.weekMinutes 同一套算法
    static func weekMinutes(_ seconds: [String: Int]) -> [Int] {
        let today = calendar.startOfDay(for: Date())
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7
        guard let monday = calendar.date(byAdding: .day, value: -weekday, to: today) else {
            return Array(repeating: 0, count: 7)
        }
        return (0..<7).map { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return 0 }
            return minutes(seconds, on: day)
        }
    }

    /// 连续打卡天数：从今天往回数；今天还没读不打断（从昨天起算）
    static func streakDays(_ seconds: [String: Int]) -> Int {
        let today = calendar.startOfDay(for: Date())
        var day = today
        if (seconds[dayKey(day)] ?? 0) <= 0 {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while (seconds[dayKey(day)] ?? 0) > 0 {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    /// 最近 n 天（含今天，旧→新）
    static func lastDays(_ n: Int, seconds: [String: Int]) -> [(date: Date, minutes: Int)] {
        let today = calendar.startOfDay(for: Date())
        return (0..<n).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            return (day, minutes(seconds, on: day))
        }
    }
}

struct ReadingStatsView: View {
    @State private var seconds: [String: Int] = [:]
    /// ⭐ 每日目标分钟数（原始值；展示/计算时过 ReadingReport.goalMinutes 夹取）（2026-12-26「全做」P2）
    @AppStorage(ReadingReport.goalKey) private var goalRaw: Int = ReadingReport.defaultGoal
    /// ⭐ 每日 20:00 读书提醒（本地通知，开关状态）
    @AppStorage(ReadingReport.reminderKey) private var reminderOn: Bool = false

    private let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(spacing: 14) {
                    todayCard
                    goalCard
                    weekCard
                    heatmapCard
                    yearCard
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .motionScrollGate()
        }
        .navigationTitle("阅读统计")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { seconds = ReadingTimeLedger.load() }
    }

    // MARK: - 今日 + 连续打卡

    private var todayCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("今日阅读")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    // ⭐⭐⭐ 数字滚动（与书架藏书数同一套动效语言）⭐⭐⭐
                    RollingNumber(value: ReadingTimeLedger.minutes(seconds, on: Date()),
                                  font: .system(size: 34, weight: .bold, design: .serif),
                                  color: Terminal.ink)
                    Text("分钟")
                        .font(.system(size: 13))
                        .foregroundStyle(Terminal.dim)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text("连续打卡")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    RollingNumber(value: ReadingTimeLedger.streakDays(seconds),
                                  font: .system(size: 34, weight: .bold, design: .serif),
                                  color: Terminal.cyan)
                    Text("天")
                        .font(.system(size: 13))
                        .foregroundStyle(Terminal.dim)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .terminalCard(cornerRadius: 18)
    }

    // MARK: - 每日目标（2026-12-26「全做」P2）

    private var goalCard: some View {
        let goal = ReadingReport.goalMinutes(goalRaw)
        let p = ReadingReport.goal(seconds: seconds, goalMinutes: goal, on: Date())
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("每日目标")
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Spacer()
                Menu {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                        Button("\(m) 分钟") {
                            goalRaw = m
                            if reminderOn { ReadingGoalReminder.sync(enabled: true, goalMinutes: m) }
                        }
                    }
                } label: {
                    Text("目标 \(goal) 分钟 ▾")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Terminal.cyan)
                }
            }
            ProgressView(value: p.fraction)
                .tint(Terminal.cyan)
            HStack {
                Text("今日 \(p.todayMinutes) / \(goal) 分钟")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
                Spacer()
                Text(p.done ? "已达标 ✓" : "还差 \(max(0, goal - p.todayMinutes)) 分钟")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(p.done ? Terminal.cyan : Terminal.dim)
            }
            Toggle(isOn: Binding(
                get: { reminderOn },
                set: { on in
                    reminderOn = on
                    if on {
                        ReadingGoalReminder.sync(enabled: true, goalMinutes: goal)
                    } else {
                        ReadingGoalReminder.cancel()
                    }
                })) {
                Text("每天 20:00 提醒我读书")
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
            }
            .tint(Terminal.cyan)
        }
        .padding(16)
        .terminalCard(cornerRadius: 18)
    }

    // MARK: - 年度报告（2026-12-26「全做」P2）

    private var yearCard: some View {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        let r = ReadingReport.yearReport(seconds: seconds, year: year)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(String(year)) 年度报告")
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Spacer()
                Text("截至今天")
                    .font(.system(size: 11))
                    .foregroundStyle(Terminal.dim)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                statCell("总阅读", String(format: "%.1f 小时", Double(r.totalMinutes) / 60))
                statCell("阅读天数", "\(r.daysRead) 天")
                statCell("最长连续", "\(r.longestStreak) 天")
                statCell("最爱月份", r.bestMonth.map { "\($0) 月 · \(r.bestMonthMinutes) 分钟" } ?? "—")
            }
        }
        .padding(16)
        .terminalCard(cornerRadius: 18)
    }

    private func statCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Terminal.dim)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Terminal.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 本周柱状图

    private var weekCard: some View {
        let week = ReadingTimeLedger.weekMinutes(seconds)
        let peak = max(week.max() ?? 0, 1)
        let todayIndex = (Calendar(identifier: .gregorian).component(.weekday, from: Date()) + 5) % 7
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本周")
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Spacer()
                Text(String(format: "共 %.1f 小时", Double(week.reduce(0, +)) / 60))
                    .font(.system(size: 12))
                    .foregroundStyle(Terminal.dim)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { i in
                    VStack(spacing: 6) {
                        // 柱高按本周峰值缩放；没读的日子留 2pt 底座（诚实：不编高度）
                        // ⚠️ 三元两边类型不同（LinearGradient vs Color）⇒ 必须包 AnyShapeStyle ⭐⭐⭐
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(i == todayIndex ? AnyShapeStyle(Terminal.gradient) : AnyShapeStyle(Terminal.track))
                            .frame(height: max(2, 84 * CGFloat(week[i]) / CGFloat(peak)))
                        Text(weekdayNames[i])
                            .font(.system(size: 11))
                            .foregroundStyle(i == todayIndex ? Terminal.cyan : Terminal.dim)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 108, alignment: .bottom)
        }
        .padding(16)
        .terminalCard(cornerRadius: 18)
    }

    // MARK: - 最近 5 周热力图

    private var heatmapCard: some View {
        let days = ReadingTimeLedger.lastDays(35, seconds: seconds)
        let peak = max(days.map(\.minutes).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近 5 周")
                    .font(.system(size: 15, weight: .bold, design: .serif))
                    .foregroundStyle(Terminal.ink)
                Spacer()
                Text("颜色越亮读得越久")
                    .font(.system(size: 11))
                    .foregroundStyle(Terminal.dim)
            }
            VStack(spacing: 5) {
                ForEach(0..<5, id: \.self) { row in
                    HStack(spacing: 5) {
                        ForEach(0..<7, id: \.self) { col in
                            let m = days[row * 7 + col].minutes
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(m == 0 ? Terminal.track
                                      : Terminal.cyan.opacity(0.25 + 0.75 * Double(m) / Double(peak)))
                                .frame(height: 22)
                        }
                    }
                }
            }
        }
        .padding(16)
        .terminalCard(cornerRadius: 18)
    }
}