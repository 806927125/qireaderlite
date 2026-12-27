import Foundation

// ══════════════════════════════════════════════════════════════════
//  ⭐ 深空背景 · 运动学探针（build 1052 · 2026-12-27）
//  ⚠️ 与真 Core/BackdropMotion.swift 一起 swiftc 真编真跑
//  ⚠️ 判据两类：
//     ① 动画本体**不许被砍**（幅度 26/22pt、缩放 1→1.12、星屑 0.18↔0.48 全都在）
//     ② 质量升级真的在（三颗各自周期+相位、两层星屑错相、辉光 ±8% 呼吸）
// ══════════════════════════════════════════════════════════════════

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ " + m) } else { fail += 1; print("  ✗ " + m) }
}
func near(_ a: Double, _ b: Double, _ eps: Double = 1e-9) -> Bool { abs(a - b) <= eps }

// ── ① 动画本体：幅度 / 缩放 / 周期与旧版逐字一致（不许砍）──
ok(BackdropMotion.driftX == 26, "① 漂移 X 幅度 = 26pt（旧版 offset(x: 26 * phase)）")
ok(BackdropMotion.driftY == 22, "① 漂移 Y 幅度 = 22pt（旧版 offset(y: 22 * phase)）")
ok(near(BackdropMotion.scaleRise, 0.12), "① 缩放增量 = 0.12（旧版 1 → 1.12）")
ok(near(BackdropMotion.halfCycle(32), 16), "① 半程 16s（旧版 (1 - cos(t * .pi / 16)) / 2）")
let dEnd = BackdropMotion.drift(progress: 1)
ok(near(dEnd.x, 26) && near(dEnd.y, 22), "① 半程末位移到 (26, 22)")
ok(near(BackdropMotion.scale(progress: 1), 1.12), "① 半程末缩放 = 1.12")
ok(near(BackdropMotion.scale(progress: 0), 1.0), "① 起点缩放 = 1.0")
ok(near(BackdropMotion.orbAlpha, 0.42), "① 光球中心不透明度 = 0.42（旧版 c.opacity(0.42)）")

// ── ② 余弦缓入缓出（与旧公式同一条曲线）──
ok(near(BackdropMotion.phase(progress: 0), 0) && near(BackdropMotion.phase(progress: 1), 1),
   "② 相位端点 0 → 1")
ok(near(BackdropMotion.phase(progress: 0.5), 0.5), "② 中点 = 0.5")
ok(near(BackdropMotion.phase(progress: 0.25), (1 - cos(Double.pi / 4)) / 2),
   "② progress 0.25 与旧公式 (1 - cos(t*π/16))/2 同值")
var mono = true
var prev = -1.0
for i in 0...100 {
    let p = BackdropMotion.phase(progress: Double(i) / 100)
    if p < prev { mono = false }
    prev = p
}
ok(mono, "② 半程内单调递增（不回头的缓动）")
ok(near(BackdropMotion.phase(progress: 0.3) + BackdropMotion.phase(progress: 0.7), 1),
   "② 关于中点对称（phase(p) + phase(1-p) = 1）")
ok(near(BackdropMotion.phase(progress: -5), 0) && near(BackdropMotion.phase(progress: 9), 1),
   "② 越界 progress 夹紧到 0…1（CA 的 timeOffset 不会算出越界值）")

// ── ③ 质量升级：三颗光球各自周期 + 相位；静止星屑层次 ──
ok(BackdropMotion.orbCycles.count == 3, "③ 三颗光球各有一个周期")
ok(Set(BackdropMotion.orbCycles).count == 3, "③ 三个周期互不相同（不再同周期同步漂）")
ok(BackdropMotion.orbCycles.allSatisfy { $0 >= 32 }, "③ 周期不短于旧版 32s（没有加速成快抖）")
ok(BackdropMotion.orbPhases.count == 3 && Set(BackdropMotion.orbPhases).count == 3,
   "③ 三个相位互不相同（有前有后）")
ok(BackdropMotion.orbCycle(0) == 32 && BackdropMotion.orbCycle(1) == 36 && BackdropMotion.orbCycle(2) == 40,
   "③ 周期逐一钉住 [32, 36, 40]")
ok(BackdropMotion.orbPhase(0) == 0 && BackdropMotion.orbPhase(1) > 0.2 && BackdropMotion.orbPhase(2) > 0.5,
   "③ 相位逐一钉住（0 / 0.34 / 0.68）")
ok(BackdropMotion.starTwinklePhases.count == 2 && BackdropMotion.starTwinklePhases[1] - BackdropMotion.starTwinklePhases[0] >= 0.4,
   "③ 两层闪烁星屑错相（一明一暗交替呼吸）")
ok(near(BackdropMotion.starStaticOpacity, 0.5), "③ 静止星点层 0.5（旧版 StarField().opacity(0.5)）")

// ── ④ 星屑闪烁：范围与旧版一致 0.18 ↔ 0.48，8s 一个来回 ──
ok(BackdropMotion.twinkleLow == 0.18 && BackdropMotion.twinkleHigh == 0.48,
   "④ 闪烁区间 0.18 ↔ 0.48（旧版 0.18 + 0.30 * twinkle）")
ok(near(BackdropMotion.twinkleCycle, 8), "④ 闪烁整周期 8s")
ok(near(BackdropMotion.twinkleOpacity(progress: 0), 0.18), "④ 起点暗 0.18")
ok(near(BackdropMotion.twinkleOpacity(progress: 1), 0.48), "④ 半程亮 0.48")
ok(near(BackdropMotion.twinkleOpacity(progress: 0.5), 0.33), "④ 中点 = 旧版 twinkle=0.5 时的 0.33")
var rangeOK = true
for i in 0...100 {
    let v = BackdropMotion.twinkleOpacity(progress: Double(i) / 100)
    if v < 0.18 - 1e-9 || v > 0.48 + 1e-9 { rangeOK = false }
}
ok(rangeOK, "④ 全程夹在 [0.18, 0.48] 里（不会闪成全黑/全白）")

// ── ⑤ 辉光慢呼吸（新增质量层）：±8% 起伏、均值不变、永不熄灭 ──
ok(near(BackdropMotion.glowPulseDepth, 0.08) && near(BackdropMotion.glowPulseCycle, 26),
   "⑤ 辉光呼吸：26s 一次、±8%")
ok(near(BackdropMotion.glowOpacity(base: 0.85, progress: 0), 0.85 * 0.92),
   "⑤ 呼吸低点 = base × 0.92")
ok(near(BackdropMotion.glowOpacity(base: 0.85, progress: 1), 0.85 * 1.08),
   "⑤ 呼吸高点 = base × 1.08")
ok(near(BackdropMotion.glowOpacity(base: 0.85, progress: 0.5), 0.85),
   "⑤ 中点 = 基准值（观感均值不变）")
ok(BackdropMotion.glowOpacity(base: 0.5, progress: 0) > 0.4,
   "⑤ 低点仍远大于 0（辉光不会「灭一下」）")
ok(BackdropMotion.glowOpacityDark == [0.85, 0.85, 0.50]
   && BackdropMotion.glowOpacityLight == [0.70, 0.70, 0.55],
   "⑤ 深色/浅色辉光基准不透明度与旧版逐字一致")
ok(BackdropMotion.glowPulsePhases.count == 3 && Set(BackdropMotion.glowPulsePhases).count == 3,
   "⑤ 三团辉光呼吸相位错开")
ok(near(BackdropMotion.glowBaseOpacity(0, dark: true), 0.85)
   && near(BackdropMotion.glowBaseOpacity(2, dark: false), 0.55),
   "⑤ 取值函数按 深色/浅色 取基准")

// ── ⑥ 索引越界安全（CA 的 for 循环不会因为越界崩）──
ok(BackdropMotion.orbCycle(-3) == 32 && BackdropMotion.orbCycle(99) == 40, "⑥ orbCycle 越界夹紧")
ok(BackdropMotion.orbPhase(-1) == 0 && BackdropMotion.orbPhase(99) == BackdropMotion.orbPhases[2],
   "⑥ orbPhase 越界夹紧")
ok(BackdropMotion.twinklePhase(9) == 0.5, "⑥ twinklePhase 越界夹紧")
ok(BackdropMotion.glowPulsePhase(9) == BackdropMotion.glowPulsePhases[2], "⑥ glowPulsePhase 越界夹紧")
ok(BackdropMotion.glowBaseOpacity(-5, dark: true) == 0.85, "⑥ glowBaseOpacity 越界夹紧")

print(fail == 0 ? "BACKDROP_OK \(pass)" : "BACKDROP_FAIL \(fail)")
exit(fail == 0 ? 0 : 1)
