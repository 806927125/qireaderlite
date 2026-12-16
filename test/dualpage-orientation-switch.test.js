#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：横屏双页「开关直转」**（2026-12-16 用户拍板）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/dualpage-orientation-switch.test.js
 *
 * **用户原话**：「你给我改成开关形式吧，开启直接进横屏双页，关掉回到竖屏」
 *   背景：build893 真机日志实证整个会话 尺寸=440x956 · 横屏=false ⇒ 界面从来没横过来
 *   ⇒ 光靠用户自己转手机不可靠（系统竖排锁定/没转）⇒ 开关本身就要驱动转屏 ⭐⭐⭐
 *
 * 判据：
 *   ① ReaderOrientation.apply(dualPage:)：开⇒.landscape / 关⇒.portrait，
 *      走 UIWindowScene.requestGeometryUpdate（iOS16+ 正路，App 主动转屏不受竖排锁定限制）
 *   ② ReaderContainer 三处接线：开关变化即转 / 开书时开关还开着直接进横屏 / 合书回竖屏
 *   ③ 双栏判定仍以「横屏尺寸」为准（转屏后 size 变 ⇒ metrics 重算 ⇒ 双栏自动开）
 *
 * ⚠️ SwiftUI/UIKit 层（沙盒编不了）⇒ 静态断言 + 变异对照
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

const orient = read('LegadoEngine/Sources/ChaiyueReader/ReaderOrientation.swift');
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');

console.log('\n── ① 转屏驱动器：开⇒横屏 / 关⇒竖屏 ──');
{
  ok(orient.length > 0, '① ReaderOrientation.swift 存在');
  ok(/^#if os\(iOS\)/.test(orient), '① ⭐⭐⭐ 平台守卫 #if os(iOS)（ChaiyueReader 模块 macOS/Linux 也要编）');
  ok(/@MainActor\s*\nenum ReaderOrientation/.test(orient), '① ⭐⭐ @MainActor（UIKit 转屏必须主线程）');
  ok(/static func apply\(dualPage: Bool\)/.test(orient), '① 入口 apply(dualPage:)');
  const ternary = /dualPage \? \.landscape : \.portrait/;
  ok(ternary.test(orient),
     '① ⭐⭐⭐⭐⭐ 开⇒.landscape / 关⇒.portrait（方向不许写反）');
  ok(!ternary.test(orient.replace('dualPage ? .landscape : .portrait', 'dualPage ? .portrait : .landscape')),
     '① 变异：方向写反 ⇒ 会被上面那条抓住（开变竖屏、关变横屏）');
  ok(/scene\.requestGeometryUpdate\(\.iOS\(interfaceOrientations: dualPage \? \.landscape : \.portrait\)\)/.test(orient),
     '① ⭐⭐⭐⭐⭐ 走 UIWindowScene.requestGeometryUpdate（iOS16+ 正路 ⇒ App 主动转屏，不受系统竖排锁定限制）');
  ok(!/requestGeometryUpdate/.test(orient.split('requestGeometryUpdate').join('')),
     '① 变异：摘掉转屏请求 ⇒ 会被上面那条抓住（开关又变成只改判定不转屏）');
  ok(/setNeedsUpdateOfSupportedInterfaceOrientations\(\)/.test(orient),
     '① ⭐⭐ 转屏前让系统重问支持方向（plist 横竖都有 ⇒ 请求会被接受）');
  ok(/AppearanceStore\.keyWindow/.test(orient) && /\.windowScene/.test(orient),
     '① ⭐⭐ 窗口取 AppearanceStore.keyWindow（不另造 UIApplication 单例路数）');
  ok(/转屏被拒/.test(orient) && /请求转屏/.test(orient),
     '① ⭐⭐ 成功/被拒都入日志（真机取证：转没转、为什么没转 一眼可见）');
  ok(!/UIDevice\.current\.setValue/.test(orient),
     '① ⭐⭐⭐ 不许用 UIDevice.setValue(forKey:"orientation") 私有路数');
}

console.log('\n── ② ReaderContainer 三处接线 ──');
{
  const onChange = '.onChange(of: app.settings.dualPage) { _, on in ReaderOrientation.apply(dualPage: on) }';
  ok(container.includes(onChange),
     '② ⭐⭐⭐⭐⭐ 开关变化即转屏（开⇒横屏双页 / 关⇒竖屏，不用用户自己转手机）');
  ok(!container.includes(onChange.replace('ReaderOrientation.apply(dualPage: on)', '')),
     '② 变异：摘掉开关接线 ⇒ 会被上面那条抓住');
  const onOpen = 'if app.settings.dualPage { ReaderOrientation.apply(dualPage: true) }';
  ok(container.includes(onOpen),
     '② ⭐⭐⭐ 开书时开关还开着 ⇒ 直接进横屏双页（开关状态持久化 ⇒ 下次开书不用重新点）');
  const mNoOpen = container.split(onOpen).join('');
  ok(!mNoOpen.includes(onOpen), '② 变异：开书不转 ⇒ 会被上面那条抓住');
  const onClose = 'if app.settings.dualPage { ReaderOrientation.apply(dualPage: false) }';
  ok(container.includes(onClose),
     '② ⭐⭐⭐ 合书回竖屏（书架/详情页不跟着横）');
  const mNoClose = container.split(onClose).join('');
  ok(!mNoClose.includes(onClose), '② 变异：合书不回竖屏 ⇒ 会被上面那条抓住');
  // 合书回竖屏必须在 close() 里（不许挂到别处）
  const closeFn = (container.match(/private func close\(\) \{[\s\S]*?\n    \}/) || [''])[0];
  ok(closeFn.includes(onClose), '② ⭐⭐ 回竖屏就挂在 close() 里（合书路径唯一）');
}

console.log('\n── ③ 双栏判定与开关 UI 不许被改坏 ──');
{
  ok(/if app\.settings\.dualPage, size\.width > size\.height, !model\.theme\.web,/.test(container)
     && /m\.columnGap = gap/.test(container),
     '③ ⭐⭐⭐ 双栏仍以横屏尺寸为准（转屏后 size 变 ⇒ metrics 重算 ⇒ 双栏自动开/关）');
  ok(/app\.settings\.dualPage\.toggle\(\)/.test(chrome)
     && /横屏双页：开/.test(chrome) && /横屏双页：关/.test(chrome),
     '③ ⭐⭐ 菜单里的开关还在（点一下 = 转屏 + 双栏，再点 = 回竖屏）');
  ok(/\[横屏双页\] 尺寸=/.test(container),
     '③ ⭐⭐ 判定诊断日志还在（横屏=true/false · 双栏=true/false 取证用）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);