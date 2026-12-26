import Foundation

// =============================================================================
// 用眼提醒（build 1037）：间隔 / 锚点 / 到期判定 / 开关（Core/EyeCare.swift）
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

let suite = UserDefaults(suiteName: "eyecare-test-\(UUID().uuidString)")!

// ── ① 间隔夹值 ──
check(EyeCare.clampInterval(20) == 20, "★ 20 分钟就 20")
check(EyeCare.clampInterval(0) == EyeCare.defaultMinutes, "★ 0 ⇒ 回到默认 20")
check(EyeCare.clampInterval(-5) == EyeCare.defaultMinutes, "★ 负数 ⇒ 默认")
check(EyeCare.clampInterval(.nan) == EyeCare.defaultMinutes, "★ NaN ⇒ 默认")
check(EyeCare.clampInterval(1) == 5, "★ 太小 ⇒ 夹到 5")
check(EyeCare.clampInterval(999) == 120, "★ 太大 ⇒ 夹到 120")
check(EyeCare.choices.allSatisfy { EyeCare.clampInterval($0) == $0 }, "★ 三个档位都是合法值")
check(EyeCare.intervalMinutes(defaults: suite) == 20, "★ 没设过 ⇒ 20")
suite.set(30.0, forKey: EyeCare.intervalKey)
check(EyeCare.intervalMinutes(defaults: suite) == 30, "★ 设了 30 ⇒ 读 30")

// ── ② 开关（默认开）──
let t0 = 1_800_000_000.0
check(EyeCare.isEnabled(defaults: suite), "★ 没设过 ⇒ 默认开")
suite.set(false, forKey: EyeCare.enabledKey)
check(!EyeCare.isEnabled(defaults: suite), "★ 关掉 ⇒ false")
// ⚠️ 锚点要给个真的（给 0 会因「锚点<=0」提前 false ⇒ 测不到 enabled 这一支）
check(!EyeCare.due(now: t0 + 5000, anchor: t0, intervalMinutes: 20, enabled: false), "★ 关掉 ⇒ 永不提醒（即使早就到点）")
suite.set(true, forKey: EyeCare.enabledKey)

// ── ③ 到期判定 ──
check(!EyeCare.due(now: t0 + 60, anchor: t0, intervalMinutes: 20, enabled: true), "★ 才 1 分钟：不提醒")
check(!EyeCare.due(now: t0 + 1199, anchor: t0, intervalMinutes: 20, enabled: true), "★ 差 1 秒：不提醒")
check(EyeCare.due(now: t0 + 1200, anchor: t0, intervalMinutes: 20, enabled: true), "★ 满 20 分钟：提醒")
check(EyeCare.due(now: t0 + 5000, anchor: t0, intervalMinutes: 20, enabled: true), "★ 超过也算（不会错过）")
check(!EyeCare.due(now: t0, anchor: nil, intervalMinutes: 20, enabled: true), "★ 没锚点 ⇒ 不提醒（当作刚开书）")
check(!EyeCare.due(now: t0, anchor: t0 + 500, intervalMinutes: 20, enabled: true), "★ 锚点比现在还晚（时钟回拨）⇒ 不提醒")

// ── ④ 还剩多久 ──
check(EyeCare.remainingSeconds(now: t0 + 600, anchor: t0, intervalMinutes: 20) == 600, "★ 过了 10 分钟 ⇒ 还差 10 分钟")
check(EyeCare.remainingSeconds(now: t0 + 5000, anchor: t0, intervalMinutes: 20) == 0, "★ 已经到点 ⇒ 剩 0")
check(EyeCare.remainingSeconds(now: t0, anchor: nil, intervalMinutes: 20) == 1200, "★ 没锚点 ⇒ 满间隔")

// ── ⑤ 锚点落盘 ──
check(EyeCare.anchor(defaults: suite) == nil, "★ 没写过 ⇒ nil")
EyeCare.mark(t0, defaults: suite)
check(EyeCare.anchor(defaults: suite) == t0, "★ mark 后读得到")
EyeCare.mark(t0 + 60, defaults: suite)
check(EyeCare.anchor(defaults: suite) == t0 + 60, "★ 再 mark 覆盖旧的")
suite.set(0.0, forKey: EyeCare.anchorKey)
check(EyeCare.anchor(defaults: suite) == nil, "★ 0 ⇒ 当没锚点")

// ── ⑥ 文案 ──
check(EyeCare.title() == "看久了，歇一会儿", "★ 标题")
check(EyeCare.detail(minutes: 20).contains("20 分钟"), "★ 文案带分钟数")
check(EyeCare.detail(minutes: 999).contains("120 分钟"), "★ 文案里也用夹过的值")
check(EyeCare.detail(minutes: 20).contains("抬头"), "★ 文案让抬头")

// ── ⑦ 默认键名 ──
check(EyeCare.enabledKey == "reader.eyeCare" && EyeCare.intervalKey == "reader.eyeCareMinutes" && EyeCare.anchorKey == "reader.eyeCareAnchor", "★ 键名固定（跟设置页/测试对得上）")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
