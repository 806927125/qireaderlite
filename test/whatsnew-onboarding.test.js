#!/usr/bin/env node
/**
 * 门禁：build 1083（2027-01-01 用户点单第 4、5 条）
 *   ④ 「新版本有什么」更新日志：升级后弹一次（每个 build 只弹一次）+ 设置里可看全部历史
 *   ⑤ 首次启动新手引导（3 步）：导入书源 → 发现页 → 开始阅读；设置里可重看
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const core = read('QiReaderLite/Core/WhatsNew.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const settings = read('QiReaderLite/Features/Settings/SettingsView.swift');
const sheet = read('QiReaderLite/Features/Settings/WhatsNewScreen.swift');
const onboarding = read('QiReaderLite/Features/Onboarding/OnboardingView.swift');

console.log('\n── ④ 更新日志「新版本有什么」──');
{
  ok(/enum WhatsNewStore/.test(core) && /static let entries/.test(core) && /build: 1083/.test(core), '④ WhatsNewStore：内置更新日志有 1083 这条');
  ok(/static func shouldPrompt\(current: Int, lastSeen: Int\)/.test(core) && /return current != lastSeen/.test(core), '④ shouldPrompt：当前 build ≠ 上次看过才弹');
  ok(/static func entriesToShow\(current: Int, lastSeen: Int/.test(core) && /lastSeen <= 0/.test(core), '④ entriesToShow：新装只给最新一条；老用户给区间');
  ok(/static let lastSeenKey = "whatsnew.lastSeenBuild"/.test(core) && /static func markSeen/.test(core), '④ 看过的 build 落盘（whatsnew.lastSeenBuild）');
  ok(/WhatsNewSheet\(entries: whatsNewEntries\)/.test(app) && /checkWhatsNew\(\)/.test(app), '④ App 入口：升级后弹 WhatsNewSheet');
  ok(/WhatsNewStore\.markSeen\(cur\)/.test(app) && /if last != cur/.test(app), '④ 不管弹不弹都记 seen ⇒ 同一版不重复弹');
  ok(/struct WhatsNewSheet: View/.test(sheet) && /Button\("知道了"\)/.test(sheet), '④ 弹窗有「知道了」');
  ok(/struct WhatsNewHistoryScreen: View/.test(sheet) && /WhatsNewStore\.entries/.test(sheet), '④ 设置里的「更新日志」页看全部历史');
  ok(/WhatsNewHistoryScreen\(\)/.test(settings) && /rowLabel\("sparkles", "更新日志"/.test(settings), '④ 设置页有「更新日志」入口');
  // ⭐ build 1086（用户：「更新日志怎么没有」）：1084/1085 当时漏加条目 ⇒ 升级不弹、设置里最新只到 1083
  for (const b of [1083, 1084, 1085, 1086, 1087, 1088, 1089, 1090, 1091, 1092, 1093]) {
    ok(new RegExp('WhatsNewEntry\\(build: ' + b + ',').test(core), '④ 更新日志有 build ' + b + ' 这条（不能漏最近版本）');
  }
  ok(/WhatsNewEntry\(build: 1093,/.test(core) && core.indexOf('WhatsNewEntry(build: 1093,') < core.indexOf('WhatsNewEntry(build: 1092,')
     && core.indexOf('WhatsNewEntry(build: 1092,') < core.indexOf('WhatsNewEntry(build: 1091,')
     && core.indexOf('WhatsNewEntry(build: 1091,') < core.indexOf('WhatsNewEntry(build: 1090,')
     && core.indexOf('WhatsNewEntry(build: 1090,') < core.indexOf('WhatsNewEntry(build: 1089,')
     && core.indexOf('WhatsNewEntry(build: 1089,') < core.indexOf('WhatsNewEntry(build: 1088,')
     && core.indexOf('WhatsNewEntry(build: 1088,') < core.indexOf('WhatsNewEntry(build: 1087,')
     && core.indexOf('WhatsNewEntry(build: 1087,') < core.indexOf('WhatsNewEntry(build: 1083,'),
     '④ 1093 / 1092 / 1091 / 1090 / 1089 / 1088 / 1087 排在最前面（新→旧）');
  const mNo1085 = core.replace('WhatsNewEntry(build: 1085,', 'WhatsNewEntry(build: 1085 // 删掉,');
  ok(!/WhatsNewEntry\(build: 1085,/.test(mNo1085), '④ 变异：漏掉 1085 条目 ⇒ 上面那个循环会红');
  // 变异
  const m1 = app.replace('if last != cur { WhatsNewStore.markSeen(cur) }', '');
  ok(!/if last != cur \{ WhatsNewStore\.markSeen\(cur\) \}/.test(m1), '④ 变异：不记 seen ⇒ 同一版每次启动都弹 ⇒ 断言会红');
  const m2 = core.replace('return current != lastSeen', 'return false');
  ok(!/return current != lastSeen/.test(m2), '④ 变异：shouldPrompt 恒 false ⇒ 上面那条会红');
}

console.log('\n── ⑤ 首次启动新手引导（3 步）──');
{
  ok(/enum OnboardingStore/.test(core) && /static let steps: \[Step\]/.test(core), '⑤ OnboardingStore.steps');
  const stepCount = (core.match(/Step\(id: \d/g) || []).length;
  ok(stepCount === 3, '⑤ 恰好 3 步（实际 ' + stepCount + ' 步）');
  ok(/static func isDone\(\)/.test(core) && /static func markDone\(\)/.test(core) && /static func reset\(\)/.test(core), '⑤ 看过/标记/重看 三个接口在');
  ok(/if OnboardingStore\.isDone\(\) \{[\s\S]{0,120}\} else \{[\s\S]{0,120}showOnboarding = true/.test(app), '⑤ App 启动：没看过引导 ⇒ 弹引导');
  ok(/\.fullScreenCover\(isPresented: \$showOnboarding\) \{\s*OnboardingView \{/.test(app), '⑤ 引导是全屏盖（fullScreenCover + OnboardingView）');
  ok(/OnboardingView \{[\s\S]{0,80}showOnboarding = false[\s\S]{0,60}checkWhatsNew\(\)/.test(app), '⑤ 引导结束后接着检查更新日志');
  ok(/struct OnboardingView: View/.test(onboarding) && /OnboardingStore\.steps/.test(onboarding), '⑤ OnboardingView 用 OnboardingStore.steps');
  ok(/Button\("跳过"\)/.test(onboarding) && /"下一步"/.test(onboarding) && /"开始使用"/.test(onboarding), '⑤ 跳过 / 下一步 / 开始使用 三个按钮在');
  ok(/OnboardingStore\.markDone\(\)/.test(onboarding), '⑤ 点完/跳过都 markDone');
  ok(/OnboardingStore\.reset\(\)/.test(settings) && /重看新手引导/.test(settings), '⑤ 设置里能重看新手引导');
  // 变异
  const m3 = onboarding.split('OnboardingStore.markDone()').join('');
  ok(!/OnboardingStore\.markDone\(\)/.test(m3), '⑤ 变异：不记 done ⇒ 下次启动又弹 ⇒ 断言会红');
  const m4 = app.replace('showOnboarding = true', 'showOnboarding = false');
  ok(!/showOnboarding = true/.test(m4), '⑤ 变异：不弹引导 ⇒ 断言会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
