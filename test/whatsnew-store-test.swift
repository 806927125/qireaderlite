import Foundation

/// **探针：更新日志 + 新手引导的纯逻辑**（2027-01-01 · build 1083 第 4、5 条；build 1086 补 1084/1085 条目）
///
/// ⚠️ 入口文件必须叫 `main.swift`（swiftc 顶层代码限制）⇒ 门禁会把它拷成 main.swift
var __passes = 0
var __fails = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { __passes += 1; print("  ✅ " + msg) }
    else { __fails += 1; print("  ❌ " + msg) }
}

print("── ① 更新日志条目 ──")
let all = WhatsNewStore.entries
check(!all.isEmpty, "① 内置更新日志非空")
let builds = all.map { $0.build }
check(builds == builds.sorted(by: >), "① 条目按 build 新→旧排（\(builds.prefix(5))…）")
check(all.contains { $0.build == 1093 }, "① 有最新 build 1093 的条目（栖阅 .qitheme 主题包导入）")
check(all.contains { $0.build == 1092 }, "① 有 1092 的条目（全局主题增强）")
check(all.contains { $0.build == 1091 }, "① 有 1091 的条目（检测期滑动掉帧）")
check(all.contains { $0.build == 1090 }, "① 有 1090 的条目（健康看板检测不卡）")
check(all.contains { $0.build == 1089 }, "① 有 1089 的条目（类型栏加听书档）")
check(all.contains { $0.build == 1088 }, "① 有 1088 的条目（合并源在发现页可见修复）")
check(all.contains { $0.build == 1087 }, "① 有 1087 的条目（合并源）")
check(all.contains { $0.build == 1086 }, "① 有 1086 的条目")
check(all.contains { $0.build == 1085 }, "① 补上了 1085 的条目（卡死修复）")
check(all.contains { $0.build == 1084 }, "① 补上了 1084 的条目（骨架屏 + 听书）")
check(all.contains { $0.build == 1083 }, "① 有 1083 的条目")
check(builds.max() == 1093, "① 最新条目 = 1093（不是只写到 1083）")
check(all.allSatisfy { !$0.items.isEmpty && $0.items.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }, "① 每条都有非空亮点")
check(all.allSatisfy { !$0.date.isEmpty }, "① 每条都有日期")

print("── ② 该不该弹（shouldPrompt）──")
check(WhatsNewStore.shouldPrompt(current: 1093, lastSeen: 1092) == true, "② 升级（1092→1093）⇒ 弹")
check(WhatsNewStore.shouldPrompt(current: 1093, lastSeen: 1093) == false, "② 同一版看过 ⇒ 不再弹")
check(WhatsNewStore.shouldPrompt(current: 0, lastSeen: 0) == false, "② 没版本号 ⇒ 不弹")

print("── ③ 这次展示哪些条（entriesToShow）──")
let one = WhatsNewStore.entriesToShow(current: 1093, lastSeen: 1092)
check(one.map { $0.build } == [1093], "③ 1092→1093 ⇒ 只给 1093 一条（\(one.map { $0.build })）")
let span = WhatsNewStore.entriesToShow(current: 1093, lastSeen: 1083)
check(span.map { $0.build } == [1093, 1092, 1091, 1090, 1089, 1088, 1087, 1086, 1085, 1084], "③ 1083→1093 ⇒ 1084~1093 十条、新→旧（\(span.map { $0.build })）")
let fresh = WhatsNewStore.entriesToShow(current: 1093, lastSeen: 0)
check(fresh.count == 1 && fresh.first?.build == 1093, "③ 新装（lastSeen=0）⇒ 只给最新一条（不抖历史）")
let none = WhatsNewStore.entriesToShow(current: 1094, lastSeen: 1093)
check(none.isEmpty, "③ 新 build 没有条目 ⇒ 空（不弹）")
let newer = WhatsNewStore.entriesToShow(current: 1094, lastSeen: 0)
check(newer.count == 1 && newer.first?.build == 1093, "③ 新装但 build 比最新条目新 ⇒ 仍给最新那条")
let old = WhatsNewStore.entriesToShow(current: 1080, lastSeen: 0)
check(old.isEmpty, "③ 新装旧 build（1080）⇒ 不会给比它新的条目（\(old.map { $0.build })）")

print("── ④ 新手引导 3 步 ──")
let steps = OnboardingStore.steps
check(steps.count == 3, "④ 恰好 3 步（实际 \(steps.count)）")
check(steps.map { $0.id } == [0, 1, 2], "④ 步骤 id 0/1/2")
check(steps.allSatisfy { !$0.title.isEmpty && !$0.body.isEmpty && !$0.icon.isEmpty }, "④ 每步都有图标/标题/说明")
check(steps[0].title.contains("书源"), "④ 第 1 步讲导入书源")
check(steps[1].title.contains("发现"), "④ 第 2 步讲发现页")
check(steps[2].title.contains("读"), "④ 第 3 步讲开始阅读")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
