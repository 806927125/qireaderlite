#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：进源上锁（app 锁）**（2026-12-17 用户：「我想要进源上锁，app锁」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-entry-lock.test.js
 *
 * 规则（DiscoverView.swift 里的 SourceEntryLockView）：
 *   ① 发现页点书源卡片 ⇒ 目的地必须是**锁门**（SourceEntryLockView），不许直连 ExploreView ⭐⭐⭐
 *   ② 自定义：长按卡片菜单（置顶那里）「锁定书源 / 取消锁定」⇒ discover.locked 名单；
 *     `if !locked || unlocked` 才渲染 ExploreView，否则 lockPanel；取消锁定要先过系统验证 ⭐⭐⭐
 *   ③ 验证走 AppLockController.authenticate（与 App 锁同一条 Face ID → Touch ID → 密码降级链），
 *     不许自己拿 LAContext 另起炉灶 ⭐⭐⭐
 *   ④ 验证没过 ExploreView 不实例化（不发请求、内容不露）⇒ ExploreView 只许出现在解锁分支里 ⭐⭐⭐
 *   ⑤ 返回再进要重新验证（@State 随视图销毁归零）；push 详情返回**不**重复弹
 *     ⇒ 不许在 onDisappear 里重置 unlocked（push 也触发 onDisappear）⭐⭐⭐
 *   ⑥ 真退后台（lock.locked）⇒ onChange 重置 unlocked，回前台还要再过这道门 ⭐⭐⭐
 *   ⑦ zoom 放大转场保留：navigationTransition(.zoom) 挂在锁门上；cardAppear / matchedTransitionSource 不动 ⭐⭐⭐
 *   ⑧ 验证与 App 锁同一条降级链（AppLockController.authenticate）；App 锁开关没开也能用（同私密书架）⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const appLock = read('QiReaderLite/Core/AppLock.swift');
// 锁门那一段（private struct SourceEntryLockView 到 旧版 SourceCard 注释前）
const gate = (discover.match(/private struct SourceEntryLockView: View \{[\s\S]*?\n\}\n/) || [''])[0];

console.log('\n── ① 接线：卡片 ⇒ 锁门 ⇒ 榜单 ──');
{
  ok(/private struct SourceEntryLockView: View \{/.test(discover),
     '① ⭐⭐⭐ 有进源锁门 SourceEntryLockView');
  ok(/SourceEntryLockView\(s: s, locked: lockedSet\.contains\(s\.bookSourceUrl\)\)\s*\n\s*\.navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(discover),
     '① ⭐⭐⭐ zoomDestination 的目的地 = 锁门（锁哪些源由 lockedSet 决定；zoom 转场挂在门上）');
  ok((discover.match(/NavigationLink \{ zoomDestination\(s\) \}/g) || []).length === 2,
     '① ⭐⭐⭐ 列表 / 网格两条入口都还走 zoomDestination');
  ok(/ExploreView\(source: s\)/.test(gate),
     '① ⭐⭐⭐ 榜单页在锁门里面（验证过了才见得到）');
  const mDirect = discover.replace('SourceEntryLockView(s: s, locked: lockedSet.contains(s.bookSourceUrl))', 'ExploreView(source: s)');
  ok(!/SourceEntryLockView\(s: s, locked:/.test(mDirect),
     '① 变异：绕过锁门直连榜单 ⇒ 会被「目的地 = 锁门」那条抓住');
}

console.log('\n── ② 自定义：长按菜单里锁（设置置顶那里） ──');
{
  ok(/@AppStorage\("discover\.locked"\) private var lockedRaw: String = ""/.test(discover),
     '② ⭐⭐⭐ 锁定名单落 discover.locked（与置顶 discover.pinned 同一套存法）');
  ok(/private var lockedSet: Set<String> \{\s*\n\s*Set\(lockedRaw\.split\(separator: "\\n"\)\.map\(String\.init\)\)/.test(discover),
     '② ⭐⭐⭐ lockedSet 从名单拆出来');
  ok(/Label\("锁定书源", systemImage: "lock\.fill"\)/.test(discover)
     && /Label\("取消锁定", systemImage: "lock\.open"\)/.test(discover),
     '② ⭐⭐⭐ 长按菜单有「锁定书源 / 取消锁定」（就在置顶那条旁边）');
  ok(/private func toggleLock\(_ url: String\) \{[\s\S]{0,220}?lockedRaw = set\.sorted\(\)\.joined\(separator: "\\n"\)/.test(discover),
     '② ⭐⭐⭐ toggleLock 整份写回（与 togglePin 同形）');
  // 取消锁定要先过系统验证（防止别人拿到已解锁的手机直接关掉锁）；上锁不需要验证
  ok(/let ok = await AppLockController\.shared\.authenticate\(reason: "取消锁定「\\\(s\.bookSourceName\)」"\)\s*\n\s*if ok \{\s*\n\s*toggleLock\(s\.bookSourceUrl\)/.test(discover),
     '② ⭐⭐⭐ 取消锁定先过 Face ID/Touch ID/密码，过了才移除');
  ok(/if !locked \|\| unlocked \{\s*\n\s*ExploreView\(source: s\)\s*\n\s*\} else \{\s*\n\s*lockPanel/.test(gate),
     '② ⭐⭐⭐ 没锁 / 已验证 ⇒ 榜单；锁着 ⇒ 锁面板');
  ok(/let locked: Bool/.test(gate),
     '② ⭐⭐ 锁门只收一个 locked 标志（名单归发现页管）');
  ok(!/AppStorage|UserDefaults/.test(gate),
     '② ⭐⭐ 锁门自己不另存开关');
  const mAlways = gate.replace('if !locked || unlocked {', 'if true {');
  ok(!/if !locked \|\| unlocked \{/.test(mAlways),
     '② 变异：不判锁定标志（恒放行）⇒ 会被条件那条抓住');
  const mNever = gate.replace('|| unlocked', '');
  ok(!/if !locked \|\| unlocked \{/.test(mNever),
     '② 变异：验证过了也不放行 ⇒ 会被条件那条抓住');
  const mAuth = discover.replace('await AppLockController.shared.authenticate(reason: "取消锁定', 'await fakePass(reason: "取消锁定');
  ok(!/await AppLockController\.shared\.authenticate\(reason: "取消锁定/.test(mAuth),
     '② 变异：取消锁定不过验证 ⇒ 会被那条抓住');
}

console.log('\n── ③ 验证：与 App 锁同一条系统降级链 ──');
{
  ok(/let ok = await lock\.authenticate\(reason: "进入书源「\\\(s\.bookSourceName\)」"\)/.test(gate),
     '③ ⭐⭐⭐ 验证走 AppLockController.authenticate（Face ID → Touch ID → 密码）');
  ok(/guard !unlocked, !verifying else \{ return \}/.test(gate),
     '③ ⭐⭐⭐ 防重入：已解锁 / 正在验证时不再弹');
  ok(/unlocked = ok\s*\n\s*failed = !ok/.test(gate),
     '③ ⭐⭐⭐ 验证结果决定放行 / 显示失败');
  ok(!/LAContext/.test(gate),
     '③ ⭐⭐ 不许自己拿 LAContext 另起炉灶（降级链只许 App 锁那一条）');
  ok(/func authenticate\(reason: String\) async -> Bool/.test(appLock)
     && /\.deviceOwnerAuthentication,/.test(appLock),
     '③ ⭐⭐ App 锁的 authenticate 还是 .deviceOwnerAuthentication（系统自动降级）');
  const mAuth = gate.replace('await lock.authenticate(', 'await fakePass(');
  ok(!/await lock\.authenticate\(reason: "进入书源/.test(mAuth),
     '③ 变异：不走系统验证 ⇒ 会被 authenticate 那条抓住');
  const mGuard = gate.replace('guard !unlocked, !verifying else { return }', '');
  ok(!/guard !unlocked, !verifying else \{ return \}/.test(mGuard),
     '③ 变异：摘掉防重入 ⇒ 会被 guard 那条抓住');
}

console.log('\n── ④ 隐私：没过验证榜单不渲染 ──');
{
  const uses = (gate.match(/ExploreView\(source: s\)/g) || []).length;
  ok(uses === 1, '④ ⭐⭐⭐ ExploreView 在锁门里只出现一次（只在解锁分支）', '实际 ' + uses);
  ok(/if !locked \|\| unlocked \{\s*\n\s*ExploreView\(source: s\)/.test(gate),
     '④ ⭐⭐⭐ 那一次就在解锁分支里（锁着时不实例化 ⇒ 不发请求、内容不露）');
  ok(!/\.opacity\(unlocked \? 1 : 0\)|\.hidden\(\)/.test(gate),
     '④ ⭐⭐ 不许用「渲染了再藏起来」那套（请求已经发出去了）');
  const mLeak = gate.replace('if !locked || unlocked {\n                ExploreView(source: s)\n            } else {\n                lockPanel\n            }',
                             'ExploreView(source: s)\n            lockPanel.opacity(unlocked ? 0 : 1)');
  ok(!/if !locked \|\| unlocked \{\s*\n\s*ExploreView/.test(mLeak),
     '④ 变异：锁着也渲染榜单 ⇒ 会被「只在解锁分支」那条抓住');
}

console.log('\n── ⑤ 重新上锁的时机 ──');
{
  ok(/\.onChange\(of: lock\.locked\) \{ _, locked in\s*\n\s*if locked \{ unlocked = false; failed = false \}/.test(gate),
     '⑥ ⭐⭐⭐ 真退后台（lock.locked）⇒ 重置 unlocked（回前台还要再过这道门）');
  ok(!/onDisappear/.test(gate),
     '⑤ ⭐⭐⭐ 不在 onDisappear 里重置（push 详情也触发它 ⇒ 在那儿重置会「看一本书返回就再扫一次脸」）');
  ok(/@State private var unlocked = false/.test(gate),
     '⑤ ⭐⭐ unlocked 是 @State（返回发现页视图销毁 ⇒ 再进来重新验证）');
  const mBg = gate.replace('if locked { unlocked = false; failed = false }', '');
  ok(!/if locked \{ unlocked = false; failed = false \}/.test(mBg),
     '⑥ 变异：退后台不重新上锁 ⇒ 会被 onChange 那条抓住');
  const mDis = gate + '\n.onDisappear { unlocked = false }';
  ok(/onDisappear/.test(mDis),
     '⑤ 变异：加回 onDisappear 重置 ⇒ 会被「不在 onDisappear 里重置」那条抓住');
}

console.log('\n── ⑥ 锁面板：自动弹验证 + 失败可重试 ──');
{
  ok(/\.task \{ await verify\(\) \}/.test(gate),
     '⑥ ⭐⭐⭐ 一进这页自动弹系统验证（不用先点按钮）');
  ok(/if verifying \{\s*\n\s*ProgressView\(\)/.test(gate),
     '⑥ ⭐⭐ 验证中转圈');
  ok(/Label\(failed \? "重试验证" : "立即验证", systemImage: "faceid"\)/.test(gate),
     '⑥ ⭐⭐ 失败可重试（按钮文案跟着失败态走）');
  ok(/lock\.biometryName/.test(gate),
     '⑥ ⭐⭐ 文案报这台设备的生物识别名（Face ID / Touch ID / 密码）');
  ok(/书源已上锁/.test(gate),
     '⑥ ⭐ 面板标题');
  const mTask = gate.replace('.task { await verify() }', '');
  ok(!/\.task \{ await verify\(\) \}/.test(mTask),
     '⑥ 变异：不自动弹验证 ⇒ 会被 .task 那条抓住');
  const mRetry = gate.replace('failed ? "重试验证" : "立即验证"', '"立即验证"');
  ok(!/Label\(failed \? "重试验证" : "立即验证"/.test(mRetry),
     '⑥ 变异：失败态没了重试文案 ⇒ 会被按钮那条抓住');
}

console.log('\n── ⑦ 动画不许砍（zoom / cardAppear / 来源都还在）──');
{
  ok(/navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(discover),
     '⑦ ⭐⭐⭐ zoom 放大转场还在（挂在锁门上）');
  ok((discover.match(/\.matchedTransitionSource\(id: s\.id, in: zoomNS\)/g) || []).length === 2,
     '⑦ ⭐⭐⭐ 列表 / 网格两个卡片来源都还在');
  ok((discover.match(/\.cardAppear\(i\)/g) || []).length === 2,
     '⑦ ⭐⭐⭐ 两条入口的卡片入场动画都还在');
  const mZoom = discover.replace('.navigationTransition(.zoom(sourceID: s.id, in: zoomNS))', '');
  ok(!/navigationTransition\(\.zoom\(sourceID: s\.id, in: zoomNS\)\)/.test(mZoom),
     '⑦ 变异：摘掉 zoom 转场 ⇒ 会被转场那条抓住');
  const mAppear = discover.split('.cardAppear(i)').join('');
  ok((mAppear.match(/\.cardAppear\(i\)/g) || []).length === 0,
     '⑦ 变异：摘掉卡片入场 ⇒ 会被 cardAppear 那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);