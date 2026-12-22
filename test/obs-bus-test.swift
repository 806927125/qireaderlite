import Foundation

/// **探针：观测总线**（2026-12-21 · ③ 观测引擎）
///
/// ⚠️ ObsEvent.swift 只 import Foundation ⇒ 沙盒 swiftc 真编真跑 ⭐⭐⭐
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

print("── ① 计数（发布构建也有） ──")
let bus = ObsBus(clock: { 123.456 })
bus.record(.frame, "dropped", value: 0.25)
bus.record(.motion, "cardEnter", value: 0.01)
bus.record(.motion, "cardEnter", value: 0.02)
let counts = bus.counts()
check(counts[.frame] == 1, "frame 域 1 条")
check(counts[.motion] == 2, "motion 域 2 条")
check(counts[.net] == 0, "net 域 0 条")

print("── ② 事件结构 ──")
let e = ObsEvent(time: 1.5, domain: .engine, name: "toc", value: 12.0, tags: ["src": "novelhub"], level: 2)
check(e.domain == .engine && e.name == "toc", "域与名对上")
check(e.value == 12.0, "数值对上")
check(e.level == 2, "级别对上")
check(e.line.contains("engine") && e.line.contains("toc"), "行文本含域与名")
check(e.line.contains("src=novelhub"), "行文本含标签")

print("── ③ 明细与导出 ──")
// ⚠️ 明细环只在 #if DEBUG 里 ⇒ 这组探针**必须带 -D DEBUG 编译**才能验到（门禁里就这么编）⭐⭐⭐
#if DEBUG
let names = bus.nameCounts()
check(names["motion.cardEnter"] == 2, "按名字计数（DEBUG）")
check(bus.exportText().isEmpty == false, "能导出文本（DEBUG）")
#else
let names = bus.nameCounts()
check(names.isEmpty, "发布构建没有名字计数（零明细开销）")
check(bus.exportText().isEmpty == false, "发布构建也有明细环（诊断可用）")
#endif

print("── ④ 清空 ──")
bus.clear()
check(bus.counts()[.frame] == 0, "清空后计数归零")

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
