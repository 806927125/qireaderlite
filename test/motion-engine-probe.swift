import Foundation

// ══════════════════════════════════════════════════════════════════
//  MotionEngine 引擎决策链探针（2C · G6 行为件）
//  ⚠️ 由 test/motion-engine.test.js 复制为 main.swift，与
//    真 MotionPolicy.swift + 真 MotionTrace.swift + **抽出的真 MotionEngine
//    Decision/Flags/play/thermalLevel** + 注入桩一起 swiftc 真编真跑。
//  ⚠️ 桩只替身 UIKit/SwiftUI 输入面（Animation/UIAccessibility/FrameMonitor/
//    ScrollGate/ProcessInfo 同名遮蔽）——决策逻辑逐字真代码。
// ══════════════════════════════════════════════════════════════════

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ " + m) } else { fail += 1; print("  ✗ " + m) }
}
func reset() {
    FrameMonitor.shared.droppedRatio = 0
    ScrollGate.shared.depth = 0
    ProcessInfo.processInfo.thermalState = .nominal
    UIAccessibility.isReduceMotionEnabled = false
    MotionEngine.flags = MotionEngine.Flags()
}

let a = Animation()

// ① 默认输入 ⇒ cardEnter full + SwiftUI + 曲线原样
reset()
let d1 = MotionEngine.play(kind: .cardEnter, animation: a)
ok(d1.tier == .full && d1.backend == .swiftUI && d1.animation != nil,
   "① 默认 ⇒ cardEnter full + SwiftUI + 曲线原样")

// ② CA 启用表：blockEnter/shimmer 走 CA；tabBump 已摘掉（949 真机回退）；未登记一律 SwiftUI
ok(MotionEngine.play(kind: .blockEnter, animation: a).backend == .coreAnimation,
   "② blockEnter 默认 ⇒ coreAnimation")
ok(MotionEngine.play(kind: .tabBump, animation: a).backend == .swiftUI,
   "② tabBump 已摘出 caEnabled（949 真机回退）⇒ SwiftUI")
ok(MotionEngine.play(kind: .shimmer, animation: a).backend == .coreAnimation,
   "② shimmer 默认 ⇒ coreAnimation")
for k in [MotionKind.cardEnter, .press, .symbolBounce, .rollingNumber] {
    ok(MotionEngine.play(kind: k, animation: a).backend == .swiftUI,
       "② 未登记 " + k.name + " ⇒ SwiftUI")
}

// ③ 把启用表塞满全部 kind ⇒ 未登记仍 SwiftUI（登记表是单一真相）
MotionEngine.flags.caEnabled = Set(MotionKind.allCases)
ok(MotionEngine.play(kind: .cardEnter, animation: a).backend == .swiftUI,
   "③ caEnabled 塞满 ⇒ cardEnter 仍 SwiftUI（登记表守卫）")
ok(MotionEngine.play(kind: .press, animation: a).backend == .swiftUI,
   "③ caEnabled 塞满 ⇒ press 仍 SwiftUI")

// ④ 每 kind 独立回退：caEnabled=[] ⇒ blockEnter 回 SwiftUI
MotionEngine.flags.caEnabled = []
ok(MotionEngine.play(kind: .blockEnter, animation: a).backend == .swiftUI,
   "④ caEnabled=[] ⇒ blockEnter 回 SwiftUI（单独回退开关）")

// ⑤ 单 kind 回退：摘掉 cardEnter ⇒ 高掉帧+critical 也 full + 原曲线（不降档）
reset()
FrameMonitor.shared.droppedRatio = 0.9
ProcessInfo.processInfo.thermalState = .critical
MotionEngine.flags.enabledKinds.remove(.cardEnter)
let d5 = MotionEngine.play(kind: .cardEnter, animation: a)
ok(d5.tier == .full && d5.backend == .swiftUI && d5.animation != nil,
   "⑤ enabledKinds 摘掉 ⇒ 极端输入也 full + 原曲线（回退通道）")

// ⑥ 降档链：drop 0.3 ⇒ transformOnly；0.6 + critical ⇒ instant 且曲线置 nil
reset()
FrameMonitor.shared.droppedRatio = 0.3
ok(MotionEngine.play(kind: .cardEnter, animation: a).tier == .transformOnly,
   "⑥ 掉帧 0.3 ⇒ transformOnly")
FrameMonitor.shared.droppedRatio = 0.6
ProcessInfo.processInfo.thermalState = .critical
let d6 = MotionEngine.play(kind: .cardEnter, animation: a)
ok(d6.tier == .instant && d6.animation == nil,
   "⑥ 掉帧 0.6 + critical ⇒ instant 且 animation = nil")

// ⑦ reduceMotion ⇒ 全 kind instant + nil + SwiftUI（I5）
reset()
UIAccessibility.isReduceMotionEnabled = true
ok(MotionKind.allCases.allSatisfy {
    let d = MotionEngine.play(kind: $0, animation: a)
    return d.tier == .instant && d.animation == nil && d.backend == .swiftUI
}, "⑦ reduceMotion ⇒ 全 kind instant + nil + SwiftUI")

// ⑧ Trace：每次 play 都打点（含回退路径；G5 引擎级行为）
reset()
let before = MotionTrace.shared.totalCount
for k in MotionKind.allCases { _ = MotionEngine.play(kind: k, animation: a) }
ok(MotionTrace.shared.totalCount == before + MotionKind.allCases.count,
   "⑧ 每次 play 都打点（7 kind ⇒ +7）")
ok(MotionKind.allCases.allSatisfy { MotionTrace.shared.count($0) >= 1 },
   "⑧ 每个 kind 计数 ≥ 1")

// ⑨ 滚动输入组装：depth > 0 ⇒ 决策链照常（isScrolling 注入不炸）
reset()
ScrollGate.shared.depth = 2
ok(MotionEngine.play(kind: .cardEnter, animation: a).tier == .full,
   "⑨ 滚动中（depth=2）默认仍 full（滚动本身不降档）")

print(fail == 0 ? "ENGINE_OK \(pass)" : "ENGINE_FAIL \(fail)")
exit(fail == 0 ? 0 : 1)