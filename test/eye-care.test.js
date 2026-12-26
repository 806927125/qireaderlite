#!/usr/bin/env node
/**
 * 门禁：用眼提醒（build 1037）
 *
 *   ① 纯逻辑：Core/EyeCare.swift（间隔夹值 / 开关 / 到期判定 / 锚点 / 文案）
 *   ② 宿主接线：阅读器里每 20 秒判一次 + 弹卡片 + 切后台重新起算
 *   ③ 设置页开关（reader.eyeCare）
 *   ④ 门禁登记
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

let pass = 0, fail = 0;
const ok = (c, m) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m); }
};

console.log('── ① 纯逻辑（Core/EyeCare.swift）──');
const core = read('QiReaderLite/Core/EyeCare.swift');
ok(/static let enabledKey = "reader\.eyeCare"/.test(core) && /static let intervalKey = "reader\.eyeCareMinutes"/.test(core) && /static let anchorKey = "reader\.eyeCareAnchor"/.test(core), '三个键名固定');
ok(/static let defaultMinutes = 20\.0/.test(core), '默认 20 分钟');
ok(/static func clampInterval\(_ minutes: Double\) -> Double/.test(core) && /min\(120, max\(5, minutes\)\)/.test(core), '间隔夹到 5…120');
ok(/static func due\(now: Double, anchor: Double\?, intervalMinutes: Double, enabled: Bool\) -> Bool/.test(core), 'due 判到期');
ok(/guard enabled else \{ return false \}/.test(core), '关掉 ⇒ 永不提醒');
ok(/return now - anchor >= minutes \* 60/.test(core), '满 interval 即提醒（含整点）');
ok(/return false/.test(core) && /anchor <= now/.test(core), '锚点在未来（时钟回拨）⇒ 不提醒');
ok(/static func mark\(_ now: Double, defaults: UserDefaults = \.standard\)/.test(core), 'mark 写锚点');
ok(/static func remainingSeconds\(/.test(core), 'remainingSeconds（还剩多久）');
ok(/static func title\(\) -> String \{ "看久了，歇一会儿" \}/.test(core), '标题');
ok(/静态|抬头看远处 20 秒/.test(core) || /抬头看远处 20 秒/.test(core), '文案让抬头看远处');

console.log('── ② 宿主接线（ChaiyueReaderScreen）──');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
ok(/@State private var eyeCareShown = false/.test(screen), '状态 eyeCareShown');
ok(/@AppStorage\("reader\.eyeCare"\) private var eyeCareOn = true/.test(screen), '读开关（默认开）');
ok(/@AppStorage\("reader\.eyeCareMinutes"\) private var eyeCareMinutes = 20\.0/.test(screen), '读间隔（默认 20）');
ok(/@Environment\(\\.scenePhase\) private var scenePhase/.test(screen), '盯 scenePhase');
ok(/EyeCare\.mark\(Date\(\)\.timeIntervalSince1970\)/.test(screen), '开书把锚点拨到 now');
ok(/^\s*let hit = EyeCare\.due\(now: now, anchor: EyeCare\.anchor\(\),$/m.test(screen), '循环里用 EyeCare.due 判（整行）');
ok(/EyeCare\.mark\(now\)/.test(screen) && /eyeCareShown = true/.test(screen), '到点：记锚点 + 弹卡片');
ok(/\.onChange\(of: scenePhase\) \{ _, _ in\s*\n\s*EyeCare\.mark\(Date\(\)\.timeIntervalSince1970\)/.test(screen), '切后台/回前台都重新起算（就在这个 onChange 里）');
ok(/\.overlay \{\s*\n\s*if eyeCareShown \{ eyeCareCard \}/.test(screen), '卡片挂成 overlay');
ok(/private var eyeCareCard: some View/.test(screen) && /Text\(EyeCare\.title\(\)\)/.test(screen) && /EyeCare\.detail\(minutes: eyeCareMinutes\)/.test(screen), '卡片用 core 的文案');
ok(/Text\("知道了"\)/.test(screen), '有「知道了」按钮');
ok(/eyeCareShown = false\s*\n\s*EyeCare\.mark\(Date\(\)\.timeIntervalSince1970\)/.test(screen), '点知道了 ⇒ 关卡片 + 重新计时');

console.log('── ③ 设置页 ──');
const settings = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
ok(/@AppStorage\("reader\.eyeCare"\) private var eyeCare: Bool = true/.test(settings), '设置页读同一个键（默认开）');
ok(/title: "用眼提醒"/.test(settings) && /isOn: \$eyeCare/.test(settings), '设置页有「用眼提醒」开关');
ok(/20 分钟/.test(settings) && /不计数/.test(settings), '副标题说清 20 分钟 / 后台不计数');

console.log('── ④ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/EyeCare\.swift/.test(lcg), 'Linux 编译门禁清单含 EyeCare.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/eye-care-test\.swift/.test(rst), 'swift 原生层门禁注册 eye-care-test');
const rag = read('test/run-all-gates.sh');
ok(/eye-care:test\/eye-care\.test\.js/.test(rag), '全量门禁 node 列表登记 eye-care');
ok(/mutation-eye-care\.sh/.test(rag), '全量门禁变异循环登记 mutation-eye-care.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
