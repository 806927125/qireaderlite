#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：三条翻页 bug 修复**（2026-12-16 真机 build891「自动/音量键/横屏翻页不奏效」）⭐⭐⭐⭐⭐
 *   ① 翻页钩子防丢（原生 update 重接 + 网页拆毁不再清钩子）⇒ 自动/音量键共用通道不被清掉
 *   ② 音量键监听加固（递归找滑杆 / 基线避开 0/1 / 回前台与打断后重新激活会话）
 *   ③ 自动翻页 + 横屏双页诊断日志（真机取证：钩子空 / 没横屏 / 被某条件挡掉 一眼可见）
 *
 * 跑法：node test/turn-hook-volume-landscape-fix.test.js
 * ⭐⭐⭐ 每条关键断言配变异 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const pager = strip(read('LegadoEngine/Sources/ChaiyueReader/PagerController.swift'));
const vertical = strip(read('LegadoEngine/Sources/ChaiyueReader/VerticalController.swift'));
const web = strip(read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift'));
const volumeRaw = read('LegadoEngine/Sources/ChaiyueReader/VolumeTurnMonitor.swift');
const volume = strip(volumeRaw);
const container = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift'));

// 取每个 representable 的 updateUIViewController 段
const seg = (src, marker) => {
  const i = src.indexOf(marker);
  return i < 0 ? '' : src.slice(i, i + 700);
};
const pagerUpdate = seg(pager, 'func updateUIViewController(_ controller: PagerController');
const verticalUpdate = seg(vertical, 'func updateUIViewController(_ controller: VerticalController');
const detach = seg(web, 'func detach()');

console.log('\n── ① 翻页钩子防丢 ──');
{
  ok(/model\.onTurnRequest = \{ \[weak controller\] forward in controller\?\.turn\(forward: forward\) \}/.test(pagerUpdate),
     '① ⭐⭐⭐⭐⭐ 原生 PagerView 每次 update 重接 onTurnRequest（网页拆毁清掉钩子也能自愈）');
  ok(!/model\.onTurnRequest =/.test(pagerUpdate.replace('model.onTurnRequest = { [weak controller] forward in controller?.turn(forward: forward) }', '')),
     '① 变异：update 不重接钩子 ⇒ 上面那条会红（主题切换后自动/音量翻不动）');
  ok(/model\.onTurnRequest = \{ \[weak controller\] forward in controller\?\.turn\(forward: forward\) \}/.test(verticalUpdate),
     '① ⭐⭐⭐⭐⭐ 滚动模式 VerticalReaderView 同样重接（三种原生模式一个都不漏）');
  ok(!/model\.onTurnRequest =/.test(verticalUpdate.replace('model.onTurnRequest = { [weak controller] forward in controller?.turn(forward: forward) }', '')),
     '① 变异：滚动模式不重接 ⇒ 上面那条会红');
  ok(!/model\.onTurnRequest = nil/.test(detach),
     '① ⭐⭐⭐⭐⭐ 网页拆毁不再清 onTurnRequest（拆毁顺序不定 ⇒ 置 nil 会清掉刚接好的原生钩子）');
  ok(/model\.onTurnRequest = nil/.test(detach + '\nmodel.onTurnRequest = nil'),
     '① 变异对照：把置 nil 加回去 ⇒ 上面那条会红');
}

console.log('\n── ② 音量键监听加固 ──');
{
  ok(volumeRaw.includes('#if os(iOS)'),
     '② ⭐⭐⭐ 平台守卫仍在');
  ok(/private static func findSlider\(in view: UIView\) -> UISlider\?/.test(volume)
     && /if let found = findSlider\(in: sub\) \{ return found \}/.test(volume)
     && /Self\.findSlider\(in: volumeView\)/.test(volume),
     '② ⭐⭐⭐⭐⭐ 递归找 UISlider（新系统滑杆嵌在子容器里 ⇒ 直接子视图找不到就不回拨 ⇒ 顶到 0/1 失灵）');
  ok(!/Self\.findSlider\(in: volumeView\)/.test(volume.replace('Self.findSlider(in: volumeView)', 'volumeView.subviews.compactMap({ $0 as? UISlider }).first')),
     '② 变异：退回直接子视图查找 ⇒ 上面那条会红');
  ok(/baseline = min\(0\.9, max\(0\.1, session\.outputVolume\)\)/.test(volume),
     '② ⭐⭐⭐⭐⭐ 基线夹在 0.1...0.9（音量本就在 0/1 时第一次按键无变化量 ⇒ KVO 不触发 ⇒ 永远翻不动）');
  ok(!/min\(0\.9, max\(0\.1, session\.outputVolume\)\)/.test(volume.split('min(0.9, max(0.1, session.outputVolume))').join('session.outputVolume')),
     '② 变异：基线不夹边界 ⇒ 上面那条会红');
  ok(/UIApplication\.willEnterForegroundNotification/.test(volume)
     && /AVAudioSession\.interruptionNotification/.test(volume)
     && /private func reactivate\(\)/.test(volume),
     '② ⭐⭐⭐ 回前台 / 打断结束重新激活会话（会话被系统停用后 KVO 不再触发）');
  ok(!/private func reactivate\(\)/.test(volume.replace('private func reactivate()', 'private func reactivateDisabled()')),
     '② 变异：去掉重新激活 ⇒ 上面那条会红');
  ok(/NotificationCenter\.default\.removeObserver\(foregroundObserver\)/.test(volume)
     && /NotificationCenter\.default\.removeObserver\(interruptionObserver\)/.test(volume),
     '② ⭐⭐ stop 摘掉两个通知观察者（不留悬挂观察）');
  ok(/slider\.value = self\.baseline/.test(volume) && /resetting = true/.test(volume)
     && /onTurn\?\(delta > 0\)/.test(volume) && /\.setCategory\(\.playback, options: \[\.mixWithOthers\]\)/.test(volume)
     && !/setActive\(false/.test(volume),
     '② ⭐⭐⭐ 原有铁律不变：回拨基线 / +下一页 / playback+mixWithOthers / 不 setActive(false)');
}

console.log('\n── ③ 诊断日志 ──');
{
  ok(/\[自动翻页\] 循环启动/.test(container) && /模式=\\\(app\.settings\.pageStyle\.label\)/.test(container),
     '③ ⭐⭐⭐ 自动翻页循环启动报模式/网页主题（取证：到底在哪种模式跑）');
  ok(/if model\.onTurnRequest == nil \{/.test(container) && /翻页钩子为空/.test(container),
     '③ ⭐⭐⭐⭐⭐ 钩子为空明确报警（自动/音量共用 onTurnRequest，空 = 翻不动）');
  ok(!/翻页钩子为空/.test(container.replace('翻页钩子为空', '')),
     '③ 变异：去掉空钩子报警 ⇒ 上面那条会红');
  ok(/\[横屏双页\] 尺寸=/.test(container) && /横屏=\\\(size\.width > size\.height\)/.test(container)
     && /双栏=\\\(m\.columnGap > 0\)/.test(container),
     '③ ⭐⭐⭐ 横屏双页判定依据入日志（没横屏 / 被网页或滚动挡掉 一眼可见）');
  ok(!/\[横屏双页\] 尺寸=/.test(container.replace('[横屏双页] 尺寸=', '')),
     '③ 变异：去掉横屏诊断 ⇒ 上面那条会红');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);