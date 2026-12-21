import Foundation

/// **探针：线路健康表**（2026-12-21 · ② 线路调度引擎）
///
/// ⚠️ HostHealth.swift 只 import Foundation ⇒ 沙盒 swiftc 真编真跑 ⭐⭐⭐
var __passes = 0
var __fails = 0

func check(_ cond: Bool, _ msg: String) {
    if cond {
        __passes += 1
        print("  ✅ " + msg)
    } else {
        __fails += 1
        print("  ❌ " + msg)
    }
}

let now = Date(timeIntervalSince1970: 1_700_000_000)

print("── ① 成功记账 ──")
let t = HostHealthTable()
t.record(host: "a", ok: true, ms: 120, now: now)
let ha = t.health(host: "a")
check(ha.successes == 1 && ha.failures == 0, "成功次数对上")
check(ha.ewmaMs == 120, "延迟 EWMA = 120ms")
check(ha.failStreak == 0, "连续失败清零")
check(t.health(host: "zzz").successes == 0, "没试过的线是空档案")

print("── ② 连挂进冷却 ──")
t.record(host: "b", ok: false, now: now)
check(!t.health(host: "b").isCoolingDown(now), "挂 1 次还不冷却")
t.record(host: "b", ok: false, now: now)
check(t.health(host: "b").isCoolingDown(now), "挂 2 次 ⇒ 进冷却")
check(!t.health(host: "b").isCoolingDown(now.addingTimeInterval(61)), "冷却 60 秒后自动放出来")

print("── ③ 排序：好用的在前、冷却的在后 ──")
let order = t.ordered(["b", "c", "a"], now: now)
check(order.first == "a", "成功过的排第一")
check(order.last == "b", "冷却中的排最后")
check(order.contains("c"), "没试过的也参与排序")

print("── ④ 成功后清冷却 ──")
t.record(host: "b", ok: true, now: now)
check(!t.health(host: "b").isCoolingDown(now), "成功 ⇒ 冷却解除")

print("── ⑤ 快照与清空 ──")
check(t.snapshot().count == 2, "快照只有**记过账**的 2 条（c 只在排序里出现过，没记账）")
t.reset()
check(t.snapshot().isEmpty, "清空后没了")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
