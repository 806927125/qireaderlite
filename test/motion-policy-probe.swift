import Foundation

// ══════════════════════════════════════════════════════════════════
//  MotionEngine 策略/打点探针（G3/G6/G7 行为件）
//  ⚠️ 本文件由 test/motion-engine.test.js 复制为 main.swift，
//    与真 MotionPolicy.swift + MotionTrace.swift 一起 swiftc 真编真跑。
//  ⚠️ 输入全注入 ⇒ 不碰 UIKit/SwiftUI；时钟注入 ⇒ 确定性。
// ══════════════════════════════════════════════════════════════════

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ " + m) } else { fail += 1; print("  ✗ " + m) }
}

let base = MotionInputs(droppedRatio: 0, isScrolling: false, thermal: 0, reduceMotion: false)

// ① 默认输入 ⇒ full（G3：动画一张卡都不砍）
let d1 = MotionPolicy.resolve(kind: .cardEnter, inputs: base, caEnabled: [])
ok(d1.tier == .full && d1.backend == .swiftUI, "① 默认输入 ⇒ full + SwiftUI")

// ② reduceMotion ⇒ instant（I5）
var rm = base; rm.reduceMotion = true
let d2 = MotionPolicy.resolve(kind: .cardEnter, inputs: rm, caEnabled: [])
ok(d2.tier == .instant && d2.backend == .swiftUI, "② reduceMotion ⇒ instant")

// ③ 掉帧 + serious ⇒ transformOnly
var s3 = base; s3.droppedRatio = 0.3; s3.thermal = 2
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s3, caEnabled: []).tier == .transformOnly,
   "③ 掉帧 0.3 + serious ⇒ transformOnly")

// ④ 高掉帧 + critical ⇒ instant
var s4 = base; s4.droppedRatio = 0.6; s4.thermal = 3
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s4, caEnabled: []).tier == .instant,
   "④ 掉帧 0.6 + critical ⇒ instant")

// ⑤ 阈值边界
var s5 = base; s5.droppedRatio = 0.25
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s5, caEnabled: []).tier == .transformOnly,
   "⑤ 掉帧恰 0.25 ⇒ transformOnly（>=）")
s5.droppedRatio = 0.24
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s5, caEnabled: []).tier == .full,
   "⑤ 掉帧 0.24 ⇒ full")
var s5b = base; s5b.droppedRatio = 0.6
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s5b, caEnabled: []).tier == .transformOnly,
   "⑤ 高掉帧但不热 ⇒ 只降 transformOnly（不 instant）")
var s5c = base; s5c.thermal = 2
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: s5c, caEnabled: []).tier == .transformOnly,
   "⑤ serious 发热（掉帧 0）⇒ transformOnly")

// ⑥ G6：CA 只在 已登记 ∩ 已启用；instant 一律 SwiftUI
let caAll: Set<MotionKind> = Set(MotionKind.allCases)
ok(MotionPolicy.resolve(kind: .blockEnter, inputs: base, caEnabled: caAll).backend == .coreAnimation,
   "⑥ blockEnter 登记+启用 ⇒ coreAnimation")
ok(MotionPolicy.resolve(kind: .cardEnter, inputs: base, caEnabled: caAll).backend == .swiftUI,
   "⑥ cardEnter 未登记 ⇒ 即使启用也 SwiftUI")
ok(MotionPolicy.resolve(kind: .blockEnter, inputs: base, caEnabled: []).backend == .swiftUI,
   "⑥ 1A caEnabled=[] ⇒ 全 SwiftUI")
ok(MotionPolicy.resolve(kind: .blockEnter, inputs: rm, caEnabled: caAll).backend == .swiftUI,
   "⑥ instant 档 ⇒ 即使登记+启用也 SwiftUI")
ok(MotionPolicy.caRegisteredKinds == [.blockEnter, .tabBump, .shimmer],
   "⑥ 登记表恰为 blockEnter/tabBump/shimmer")

// ⑦ Trace：7 kind 全覆盖 + 计数 + ring 封顶 + 时钟注入
var now: TimeInterval = 1000
let trace = MotionTrace(clock: { now })
for k in MotionKind.allCases {
    now += 1
    trace.record(kind: k, tier: .full, backend: .swiftUI, cost: 0.0001)
}
ok(MotionKind.allCases.allSatisfy { trace.count($0) == 1 }, "⑦ 每个 kind 都有打点（计数=1）")
ok(trace.totalCount == 7, "⑦ totalCount = 7")
for i in 0..<300 { now += 1; trace.record(kind: .cardEnter, tier: .full, backend: .swiftUI, cost: Double(i)) }
#if DEBUG
ok(trace.recent.count == 256, "⑦ ring 封顶 256（灌 307 条只留 256）")
ok(trace.recent.first!.time == 1052 && trace.recent.last!.time == 1307, "⑦ 时钟注入 ⇒ 明细时间确定性")
ok(trace.recent.last!.cost == 299, "⑦ 最新一条是最后灌入的")
#endif
ok(trace.count(.cardEnter) == 301, "⑦ 计数不受 ring 封顶影响（301）")

print(fail == 0 ? "MOTION_OK \(pass)" : "MOTION_FAIL \(fail)")
exit(fail == 0 ? 0 : 1)