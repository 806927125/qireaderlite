import Foundation

// =============================================================================
// 书摘卡片文本（QuoteCardFormatter）+ 年度报告 / 每日目标（ReadingReport）行为探针
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── QuoteCardFormatter ──
check(QuoteCardFormatter.normalized("  a\n\nb\t\t c  ") == "a b c", "★ 规整：换行/制表/连续空格压成单空格 + 去首尾空白")
check(QuoteCardFormatter.normalized("第一行\n第二行") == "第一行 第二行", "★ 规整：换行变空格")
let long = String(repeating: "字", count: 300)
let cut = QuoteCardFormatter.clipped(long)
check(cut.count == QuoteCardFormatter.maxChars + 1 && cut.hasSuffix("…"), "★ 超长截到 220 字 + 省略号")
check(QuoteCardFormatter.clipped("短句") == "短句", "★ 不超长 ⇒ 原样")
check(QuoteCardFormatter.clipped("abcde", limit: 3) == "abc…", "★ 自定义 limit 生效")
check(QuoteCardFormatter.clipped("   ") == "", "★ 全空白 ⇒ 空串")
let st = QuoteCardFormatter.shareText(text: "这是摘录", book: "长夜", chapter: "第1章 开端")
check(st == "「这是摘录」\n——《长夜》 · 第1章 开端\n（轻阅 Lite · 书摘）", "★ 纯文字书摘格式：摘录 / 书名 · 章节 / 落款")
let st2 = QuoteCardFormatter.shareText(text: "x", book: "", chapter: "")
check(st2.contains("《未命名》") && !st2.contains("》 · "), "★ 空书名 ⇒ 未命名；空章节 ⇒ 不带「· 章节」")
let st3 = QuoteCardFormatter.shareText(text: "y", book: "书", chapter: "   ")
check(st3.contains("——《书》\n") && !st3.contains("》 · "), "★ 章节空白 ⇒ 不带章节")
check(QuoteCardFormatter.shareText(text: long, book: "书", chapter: "章").count <= QuoteCardFormatter.maxChars + 40, "★ 长摘录在文字版里也被截断")

// ── ReadingReport.goalMinutes ──
check(ReadingReport.goalMinutes(30) == 30 && ReadingReport.goalMinutes(45) == 45, "★ 目标值正常范围原样")
check(ReadingReport.goalMinutes(0) == 30 && ReadingReport.goalMinutes(-10) == 30, "★ 没设/负数 ⇒ 默认 30")
check(ReadingReport.goalMinutes(3) == 5, "★ 太小（<5）⇒ 夹到 5")
check(ReadingReport.goalMinutes(1000) == 600, "★ 太大 ⇒ 夹到 600")
check(ReadingReport.goalMinutes(5) == 5 && ReadingReport.goalMinutes(600) == 600, "★ 边界值 5 / 600 保留")

// ── ReadingReport.goal ──
var cal = Calendar(identifier: .gregorian)
let day1 = cal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12))!
let p1 = ReadingReport.goal(seconds: ["2026-01-05": 1800], goalMinutes: 30, on: day1)
check(p1.todayMinutes == 30 && p1.goalMinutes == 30 && p1.fraction == 1.0 && p1.done, "★ 今日 30/30 分钟 ⇒ 达标（fraction=1）")
let p2 = ReadingReport.goal(seconds: ["2026-01-05": 600], goalMinutes: 30, on: day1)
check(p2.todayMinutes == 10 && !p2.done && abs(p2.fraction - 1.0 / 3.0) < 0.001, "★ 今日 10/30 分钟 ⇒ 未达标，进度 1/3")
let p3 = ReadingReport.goal(seconds: [:], goalMinutes: 30, on: day1)
check(p3.todayMinutes == 0 && p3.fraction == 0 && !p3.done, "★ 没数据 ⇒ 0 分钟 未达标")
let p4 = ReadingReport.goal(seconds: ["2026-01-05": 7200], goalMinutes: 30, on: day1)
check(p4.fraction == 1.0 && p4.done, "★ 读超了 ⇒ 进度仍封顶 1.0")
let p5 = ReadingReport.goal(seconds: ["2026-01-05": 1800], goalMinutes: 0, on: day1)
check(p5.goalMinutes == 30 && p5.done, "★ 目标乱填 0 ⇒ 按默认 30 算")
let otherDay = cal.date(from: DateComponents(year: 2026, month: 1, day: 6, hour: 12))!
check(ReadingReport.goal(seconds: ["2026-01-05": 1800], goalMinutes: 30, on: otherDay).todayMinutes == 0, "★ 只算当天（昨天的不算）")

// ── ReadingReport.yearReport ──
let ledger: [String: Int] = [
    "2025-12-30": 600, "2025-12-31": 600,
    "2026-01-01": 1200, "2026-01-02": 1800, "2026-01-04": 600,
    "2026-02-10": 4200, "2026-03-01": 600,
    "2026-01-09": 0, "2026-13-01": 999, "bad-key": 999,
]
let r26 = ReadingReport.yearReport(seconds: ledger, year: 2026)
check(r26.totalMinutes == 140, "★ 2026 总时长 = 140 分钟（0 秒 / 坏键 / 坏月份都不算）")
check(r26.daysRead == 5, "★ 2026 阅读天数 = 5 天")
check(r26.activeMonths == 3, "★ 有阅读的月份 = 3 个")
check(r26.longestStreak == 2, "★ 最长连续 = 2 天（1/1-1/2；1/3 断了；跨年不连算）")
check(r26.bestMonth == 2 && r26.bestMonthMinutes == 70, "★ 最爱月份 = 2 月（70 分钟）")
let r25 = ReadingReport.yearReport(seconds: ledger, year: 2025)
check(r25.totalMinutes == 20 && r25.daysRead == 2 && r25.longestStreak == 2 && r25.bestMonth == 12 && r25.bestMonthMinutes == 20, "★ 2025：20 分钟 / 2 天 / 连续 2 天 / 12 月")
let r20 = ReadingReport.yearReport(seconds: ledger, year: 2020)
check(r20.totalMinutes == 0 && r20.daysRead == 0 && r20.longestStreak == 0 && r20.bestMonth == nil && r20.activeMonths == 0, "★ 没数据的年份 ⇒ 全 0 / bestMonth=nil")
let streakLedger: [String: Int] = ["2026-04-01": 60, "2026-04-02": 60, "2026-04-03": 60, "2026-04-05": 60, "2026-04-06": 60]
check(ReadingReport.yearReport(seconds: streakLedger, year: 2026).longestStreak == 3, "★ 连续 3 天比 2 天长 ⇒ 取 3")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
