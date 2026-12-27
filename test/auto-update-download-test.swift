import Foundation

// =============================================================================
// 自动追更下载（build 1043）：开关 / 上限 / 补章计划 / 摘要（Core/AutoUpdateDownload.swift）
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

let suite = UserDefaults(suiteName: "autoupd-test-\(UUID().uuidString)")!

// ── ① 开关（默认关）──
check(!AutoUpdateDownload.isEnabled(defaults: suite), "★ 没设过 ⇒ 默认关（不偷跑流量）")
suite.set(true, forKey: AutoUpdateDownload.enabledKey)
check(AutoUpdateDownload.isEnabled(defaults: suite), "★ 开了就是开")
suite.set(false, forKey: AutoUpdateDownload.enabledKey)
check(!AutoUpdateDownload.isEnabled(defaults: suite), "★ 关了就是关")
check(AutoUpdateDownload.enabledKey == "shelf.autoDownload" && AutoUpdateDownload.limitKey == "shelf.autoDownloadLimit", "★ 键名固定")

// ── ② 上限 ──
check(AutoUpdateDownload.limit(defaults: suite) == AutoUpdateDownload.defaultLimit, "★ 没设过 ⇒ 默认 20 章")
check(AutoUpdateDownload.defaultLimit == 20, "★ 默认就是 20")
suite.set(50, forKey: AutoUpdateDownload.limitKey)
check(AutoUpdateDownload.limit(defaults: suite) == 50, "★ 设了 50 ⇒ 50")
suite.set(0, forKey: AutoUpdateDownload.limitKey)
check(AutoUpdateDownload.limit(defaults: suite) == 20, "★ 0 ⇒ 回默认")
check(AutoUpdateDownload.clampLimit(0) == 1 && AutoUpdateDownload.clampLimit(999) == 200, "★ 夹到 1…200")
check(AutoUpdateDownload.clampLimit(-5) == 1, "★ 负数 ⇒ 1")
suite.removeObject(forKey: AutoUpdateDownload.limitKey)

// ── ③ 补章计划 ──
check(AutoUpdateDownload.plan(seen: nil, total: 100, limit: 20) == nil, "★ 第一次检查（seen=nil）⇒ 不自动下")
check(AutoUpdateDownload.plan(seen: 10, total: 10, limit: 20) == nil, "★ 没新章 ⇒ nil")
check(AutoUpdateDownload.plan(seen: 10, total: 9, limit: 20) == nil, "★ 章数变少（源回收）⇒ nil")
let p1 = AutoUpdateDownload.plan(seen: 10, total: 15, limit: 20)
check(p1 == 10..<15, "★ 10 → 15：补 10..<15（5 章）")
let p2 = AutoUpdateDownload.plan(seen: 10, total: 100, limit: 20)
check(p2 == 10..<30, "★ 一口气多 90 章 ⇒ 只补前 20 章（10..<30）")
check(AutoUpdateDownload.plan(seen: 0, total: 5, limit: 20) == 0..<5, "★ seen=0（没看过）⇒ 0..<5")
check(AutoUpdateDownload.plan(seen: -3, total: 5, limit: 20) == nil, "★ seen 是负数 ⇒ nil（数据不对不瞎下）")
check(AutoUpdateDownload.plan(seen: 10, total: 15, limit: 0) == 10..<11, "★ limit=0 ⇒ 夹到 1 章")
check(AutoUpdateDownload.plan(seen: 10, total: 500, limit: 999) == 10..<210, "★ limit 超上限夹到 200")
check(AutoUpdateDownload.plan(seen: 10, total: 12, limit: 20)?.count == 2, "★ 只多 2 章就补 2 章")

// ── ④ 摘要 ──
check(AutoUpdateDownload.summary(queued: []).contains("没有"), "★ 空 ⇒ 「没有需要补的章」")
let s1 = AutoUpdateDownload.summary(queued: [("甲", 3), ("乙", 5)])
check(s1.contains("已入队 2 本") && s1.contains("《甲》+3 章") && s1.contains("《乙》+5 章"), "★ 摘要带书名与章数")
let s2 = AutoUpdateDownload.summary(queued: [("一", 1), ("二", 1), ("三", 1), ("四", 1), ("五", 1)])
check(s2.contains("等 5 本") && !s2.contains("《四》"), "★ 超 3 本 ⇒ 前 3 本 + 等 N 本")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
