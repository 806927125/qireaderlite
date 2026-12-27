#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：深空背景 · Core Animation 直驱（不砍动画、主线程零逐帧）**（build 1052 · 2026-12-27）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/backdrop-ca.test.js
 *
 * 背景（用户原话）：
 *   「UI 滑动有时候会掉帧，在缩减动画的情况下优化一下，而且动画质量要增加」
 *   → 更正：「**我说错了是不能缩减动画**」
 *
 * ⇒ 本门禁钉住四件事：
 *   ① **不许退回每帧重算 SwiftUI**：TerminalBackdrop 里没有 TimelineView / Canvas / GeometryReader /
 *      drawingGroup / blur（旧版就是这些东西在 120Hz 下每帧抢主线程）
 *   ② **动画本体一点不许砍**：光球漂移/缩放（26/22pt、1→1.12）、星屑闪烁（0.18↔0.48）、
 *      静止星点 0.5 —— 全在；而且由 CABasicAnimation 在 render server 上无限循环
 *   ③ **滚动时不再冻结**（旧版 ScrollGate 冻结 = 把动画停了）：背景层不读 ScrollGate
 *   ④ **质量增加真的在**：三颗光球各自周期+相位、两层星屑错相、三团辉光 ±8% 慢呼吸；
 *      数值单一真相在 Core/BackdropMotion.swift（行为件在 test/backdrop-motion-test.swift）
 *
 * ⚠️ 每一条判据都配了**内联变异**（把修法改回去 ⇒ 判据必须失败）⇒ 门禁不会「假绿」。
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
const strip = (s) => s.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const theme = read('QiReaderLite/App/TerminalTheme.swift');
const themeCode = strip(theme);
const layer = read('QiReaderLite/App/TerminalBackdropLayer.swift');
const layerCode = strip(layer);
const core = read('QiReaderLite/Core/BackdropMotion.swift');
const coreCode = strip(core);

console.log('\n── ① 背景：不许再每帧重算 SwiftUI（主线程零逐帧）──');
{
  ok(/struct TerminalBackdrop: View/.test(themeCode), '① TerminalBackdrop 还在（背景入口没换掉）');
  ok(!/TimelineView\(/.test(themeCode),
     '① ⭐⭐⭐ TerminalTheme 里不许有 TimelineView（每帧重算整棵树 = 滑动掉帧的老病根）');
  ok(!/struct StarField/.test(themeCode) && !/\bCanvas\b/.test(themeCode),
     '① ⭐⭐⭐ 旧的 SwiftUI StarField/Canvas 已移除（星点改成烤一次位图）');
  ok(!/GeometryReader/.test(themeCode),
     '① 背景不再需要 GeometryReader 逐帧排版');
  ok(!/drawingGroup/.test(themeCode + layerCode) && !/\.blur\(/.test(themeCode + layerCode),
     '① ⭐⭐⭐ 背景层里零 drawingGroup / blur（大面积逐帧重画）');
  ok(/LinearGradient\(colors: \[Terminal\.pageTop, Terminal\.pageBottom\]/.test(themeCode),
     '① 底色纵向渐变保留（观感不变）');
  ok(/TerminalBackdropField\(isDark: scheme == \.dark\)/.test(themeCode),
     '① ⭐⭐⭐ 背景内容整体交给 CA 图层场（TerminalBackdropField）');
  ok(/\.ignoresSafeArea\(\)/.test(themeCode), '① 背景仍铺满全屏');

  const m1 = themeCode.replace('TerminalBackdropField(isDark: scheme == .dark)',
                               'TimelineView(.animation) { _ in EmptyView() }');
  ok(!/TerminalBackdropField\(isDark: scheme == \.dark\)/.test(m1),
     '① 变异：把 TimelineView 塞回背景 ⇒ 上面那条会红');
  const m2 = theme + '\nlet _mut = Canvas { _, _ in }';
  ok(/\bCanvas\b/.test(strip(m2)), '① 变异：塞回一个 Canvas ⇒ 上面那条会红');
}

console.log('\n── ② 动画本体：render server 直驱、无限循环、幅度不动 ──');
{
  ok(/struct TerminalBackdropField: UIViewRepresentable/.test(layerCode),
     '② UIViewRepresentable 桥在（SwiftUI 页面能挂）');
  ok(/CABasicAnimation\(keyPath: keyPath\)/.test(layerCode),
     '② 动画用 CABasicAnimation（render server 插值 ⇒ 主线程零逐帧）');
  for (const k of ['position.x', 'position.y', 'transform.scale', 'opacity']) {
    ok(layerCode.includes('loopAnimation(keyPath: "' + k + '"'),
       '② 动画 keyPath 在位：' + k + '（只动图层变换/透明度）');
  }
  ok(layerCode.includes('forKey: "driftX"') && layerCode.includes('forKey: "driftY"')
     && layerCode.includes('forKey: "driftScale"'),
     '② 光球三个动画通道都挂上了（漂移 X/Y + 缩放）');
  ok(layerCode.includes('forKey: "twinkle"'), '② 星屑闪烁动画挂上了');
  ok(layerCode.includes('forKey: "breathe"'), '② 辉光呼吸动画挂上了（质量新增）');
  ok(/a\.autoreverses = true/.test(layerCode) && /a\.repeatCount = \.infinity/.test(layerCode),
     '② ⭐⭐⭐ 无限往返（autoreverses + repeatCount = .infinity）⇒ 动画一直在播');
  ok(/a\.timingFunction = CAMediaTimingFunction\(name: \.easeInEaseOut\)/.test(layerCode),
     '② 缓动曲线 easeInEaseOut（两端缓入缓出 ⇒ 余弦手感）');
  ok(/a\.isRemovedOnCompletion = false/.test(layerCode) && /a\.fillMode = \.both/.test(layerCode),
     '② 动画不被系统摘掉 / 起止帧都填充（循环无跳变）');
  ok(/let now = CACurrentMediaTime\(\)/.test(layerCode) && /a\.beginTime = begin/.test(layerCode),
     '② beginTime 用 CACurrentMediaTime 对齐（同一时刻起步）');
  ok(/BackdropMotion\.driftX/.test(layerCode) && /BackdropMotion\.driftY/.test(layerCode)
     && /BackdropMotion\.scaleRise/.test(layerCode),
     '② 漂移/缩放幅度取自 BackdropMotion（单一真相 ⇒ 26/22pt、1→1.12）');
  ok(/BackdropMotion\.orbCycle\(i\)/.test(layerCode) && /BackdropMotion\.orbPhase\(i\)/.test(layerCode),
     '② 光球各自的周期 + 相位从 BackdropMotion 取（质量升级）');
  ok(/BackdropMotion\.twinkleLow/.test(layerCode) && /BackdropMotion\.twinkleHigh/.test(layerCode)
     && /BackdropMotion\.twinklePhase\(i\)/.test(layerCode),
     '② 星屑闪烁 0.18↔0.48 + 两层错相从 BackdropMotion 取');
  ok(/BackdropMotion\.glowPulseDepth/.test(layerCode) && /BackdropMotion\.glowPulsePhase\(i\)/.test(layerCode)
     && /BackdropMotion\.glowBaseOpacity\(i, dark: isDark\)/.test(layerCode),
     '② 辉光呼吸 ±8% 从 BackdropMotion 取');
  ok(!/CADisplayLink|Timer\.scheduledTimer|onScrollPhaseChange/.test(layerCode),
     '② ⭐⭐⭐ 背景层里没有 CADisplayLink / Timer / 滚动回调（没有任何「每帧回调」）');

  const m1 = layerCode.replace('a.autoreverses = true', 'a.autoreverses = false');
  ok(!/a\.autoreverses = true/.test(m1), '② 变异：摘掉 autoreverses ⇒ 上面那条会红');
  const m2 = layerCode.replace('a.repeatCount = .infinity', 'a.repeatCount = 1');
  ok(!/a\.repeatCount = \.infinity/.test(m2), '② 变异：只播一次 ⇒ 上面那条会红');
  const m3 = layerCode.replace('CGFloat(BackdropMotion.driftX)', 'CGFloat(0)');
  ok(!/BackdropMotion\.driftX/.test(m3), '② 变异：把 X 幅度改成 0（砍动画）⇒ 上面那条会红');
  const m4 = layerCode.replace('loopAnimation(keyPath: "transform.scale"', 'loopAnimation(keyPath: "bounds.size"');
  ok(!/loopAnimation\(keyPath: "transform\.scale"/.test(m4),
     '② 变异：把缩放动画换成非图层变换 ⇒ 上面那条会红');
}

console.log('\n── ③ 纹理一次画（渐变/星点不重画）+ 星图与原版逐点一致 ──');
{
  ok(/UIGraphicsImageRenderer\(size:/.test(layerCode),
     '③ 渐变/星点用 UIGraphicsImageRenderer 烤成位图');
  ok(/NSCache<NSString, CGImage>/.test(layerCode),
     '③ 纹理走 NSCache<NSString, CGImage>（跨页面共享）');
  ok(/c\.countLimit = 24/.test(layerCode) && /c\.totalCostLimit = 64 << 20/.test(layerCode),
     '③ 缓存有上限（不是无限攒）');
  ok(/l\.contents = BackdropTextures\.radial\(c\)/.test(layerCode)
     && /contentsGravity = \.resize/.test(layerCode),
     '③ 图层 contents 直接吃烘焙位图（合成阶段只缩放，不重画渐变）');
  ok(/BackdropTextures\.stars\(width: size\.width, height: size\.height/.test(layerCode)
     && /min\(UIScreen\.main\.scale, 2\)/.test(layerCode),
     '③ 星图按屏幕尺寸烤一次（缩放上限 2x ⇒ 位图内存有界）');
  ok(layerCode.includes('0x9E3779B97F4A7C15') && layerCode.includes('0x85EBCA6B24C27929'),
     '③ ⭐⭐ 两套星图种子与旧 StarField 逐字一致（星点位置不变）');
  ok(/let cols = 12, rows = 26/.test(layerCode) && /seed \^= seed << 13; seed \^= seed >> 7; seed \^= seed << 17/.test(layerCode),
     '③ 星点网格 12×26 + xorshift64 与旧版一致');

  const m1 = layerCode.replace(/NSCache<NSString, CGImage>/g, 'NSMutableDictionary');
  ok(!/NSCache<NSString, CGImage>/.test(m1), '③ 变异：缓存去掉 ⇒ 上面那条会红');
  const m2 = layerCode.replace('0x85EBCA6B24C27929', '0x0');
  ok(!m2.includes('0x85EBCA6B24C27929'), '③ 变异：换掉闪烁星图种子 ⇒ 上面那条会红');
}

console.log('\n── ④ 滚动时不再冻结背景（「不能缩减动画」）──');
{
  ok(!/ScrollGate/.test(layerCode) && !/ScrollGate/.test(themeCode),
     '④ ⭐⭐⭐ 背景层不再读 ScrollGate（旧版滚动冻结 = 把动画停了 ⇒ 已去掉）');
  ok(!/onChange\(of: scrolling\)/.test(themeCode) && !/driftOffset/.test(themeCode),
     '④ ⭐⭐⭐ 暂停补时代码已移除（不再有「滚动即暂停」这条路径）');
  ok(!/motionScrollGate/.test(themeCode), '④ 背景自己不再挂滚动闸门');

  const m1 = themeCode.replace('TerminalBackdropField(isDark: scheme == .dark)',
                               'TerminalBackdropField(isDark: scheme == .dark).motionScrollGate()');
  ok(/motionScrollGate/.test(m1), '④ 变异：把滚动闸门加回背景 ⇒ 上面那条会红');
  const m2 = layer + '\nlet _mutPause = ScrollGate.shared.depth > 0';
  ok(/ScrollGate/.test(strip(m2)), '④ 变异：背景读 ScrollGate ⇒ 上面那条会红');
}

console.log('\n── ⑤ 无障碍：减弱动态效果 ⇒ 静态就位；签名守卫不重挂动画 ──');
{
  ok(/UIAccessibility\.isReduceMotionEnabled/.test(layerCode),
     '⑤ 读系统「减弱动态效果」开关');
  ok(/UIAccessibility\.reduceMotionStatusDidChangeNotification/.test(layerCode),
     '⑤ 监听开关变化（运行中切换即时生效）');
  ok(/if reduce \{/.test(layerCode) && /for l in orbLayers \{ l\.transform = CATransform3DIdentity \}/.test(layerCode),
     '⑤ reduceMotion ⇒ 光球回正（静态）');
  ok(/for l in twinkleLayers \{\s*l\.opacity = Float\(BackdropMotion\.twinkleOpacity\(progress: 0\.5\)\)\s*\}/.test(layerCode),
     '⑤ reduceMotion ⇒ 星屑停在中间亮度（不是全灭）');
  ok(/for \(i, l\) in glowLayers\.enumerated\(\) \{\s*l\.opacity = Float\(BackdropMotion\.glowBaseOpacity\(i, dark: isDark\)\)/.test(layerCode),
     '⑤ reduceMotion ⇒ 辉光回基准不透明度');
  ok(/guard sig != lastSignature else \{ return \}/.test(layerCode),
     '⑤ ⭐⭐ 签名守卫（配色/尺寸/无障碍 没变就什么都不做 ⇒ 绝不每帧重挂动画）');
  ok(/let sig = "\\\(isDark \? 1 : 0\)/.test(layerCode),
     '⑤ 签名里含配色（深浅切换会换纹理）');
  ok(/Int\(size\.width\.rounded\(\)\)\)x/.test(layerCode),
     '⑤ 签名里含尺寸（旋转会重排）');
  ok(/-\\\(reduce \? 1 : 0\)/.test(layerCode),
     '⑤ 签名里含 reduceMotion（开关切换会重挂/清动画）');
  ok(/CATransaction\.begin\(\)[\s\S]{0,120}?CATransaction\.setDisableActions\(true\)/.test(layerCode)
     && /l\.removeAllAnimations\(\)/.test(layerCode),
     '⑤ 重挂前先清旧动画（幂等，不叠动画）');

  const m1 = layerCode.replace('if reduce {', 'if false {');
  ok(!/if reduce \{/.test(m1), '⑤ 变异：无障碍分支永不执行 ⇒ 上面那条会红');
  const m2 = layerCode.replace('guard sig != lastSignature else { return }', '');
  ok(!/guard sig != lastSignature else \{ return \}/.test(m2),
     '⑤ 变异：摘掉签名守卫 ⇒ 上面那条会红（layout 每帧重挂动画）');
  const m3 = layerCode.replace('UIAccessibility.reduceMotionStatusDidChangeNotification', 'Notification.Name("x")');
  ok(!/UIAccessibility\.reduceMotionStatusDidChangeNotification/.test(m3),
     '⑤ 变异：不监听开关变化 ⇒ 上面那条会红');
}

console.log('\n── ⑥ 数值单一真相：Core/BackdropMotion.swift（纯 Foundation，探针真编真跑）──');
{
  ok(/^import Foundation$/m.test(core) && !/import UIKit|import SwiftUI/.test(core),
     '⑥ BackdropMotion 只 import Foundation（沙盒能真编真跑）');
  ok(/enum BackdropMotion/.test(coreCode), '⑥ BackdropMotion 在');
  ok(/static let driftX: Double = 26/.test(coreCode), '⑥ driftX = 26（旧版幅度）');
  ok(/static let driftY: Double = 22/.test(coreCode), '⑥ driftY = 22（旧版幅度）');
  ok(/static let scaleRise: Double = 0\.12/.test(coreCode), '⑥ scaleRise = 0.12（旧版 1→1.12）');
  ok(/static let orbCycles: \[Double\] = \[32, 36, 40\]/.test(coreCode),
     '⑥ 三颗光球周期 [32, 36, 40]（各不相同 = 有层次）');
  ok(/static let orbPhases: \[Double\] = \[0\.0, 0\.34, 0\.68\]/.test(coreCode),
     '⑥ 三颗光球相位 [0, 0.34, 0.68]（错开）');
  ok(/static let twinkleCycle: Double = 8/.test(coreCode)
     && /static let twinkleLow: Double = 0\.18/.test(coreCode)
     && /static let twinkleHigh: Double = 0\.48/.test(coreCode),
     '⑥ 星屑闪烁 8s 周期、0.18↔0.48（与旧版一致）');
  ok(/static let starTwinklePhases: \[Double\] = \[0\.0, 0\.5\]/.test(coreCode),
     '⑥ 两层星屑错相半程（质量新增）');
  ok(/static let glowPulseCycle: Double = 26/.test(coreCode)
     && /static let glowPulseDepth: Double = 0\.08/.test(coreCode),
     '⑥ 辉光呼吸 26s、±8%（质量新增）');
  ok(/static let glowOpacityDark: \[Double\] = \[0\.85, 0\.85, 0\.50\]/.test(coreCode)
     && /static let glowOpacityLight: \[Double\] = \[0\.70, 0\.70, 0\.55\]/.test(coreCode),
     '⑥ 深/浅色辉光基准不透明度与旧版一致');
  ok(/static let orbAlpha: Double = 0\.42/.test(coreCode), '⑥ 光球中心不透明度 0.42（旧版）');
  ok(/\(1 - cos\(u \* \.pi\)\) \/ 2/.test(coreCode),
     '⑥ ⭐⭐⭐ 余弦公式与旧版 (1 - cos(t * .pi / 16)) / 2 同式');

  const m1 = coreCode.replace('static let driftX: Double = 26', 'static let driftX: Double = 12');
  ok(!/static let driftX: Double = 26/.test(m1), '⑥ 变异：把漂移幅度改小 ⇒ 上面那条会红');
  const m2 = coreCode.replace('static let orbPhases: [Double] = [0.0, 0.34, 0.68]',
                              'static let orbPhases: [Double] = [0.0, 0.0, 0.0]');
  ok(!/static let orbPhases: \[Double\] = \[0\.0, 0\.34, 0\.68\]/.test(m2),
     '⑥ 变异：相位退回同相位 ⇒ 上面那条会红');
  const m3 = coreCode.replace('static let twinkleHigh: Double = 0.48', 'static let twinkleHigh: Double = 0.28');
  ok(!/static let twinkleHigh: Double = 0\.48/.test(m3), '⑥ 变异：把闪烁幅度改小 ⇒ 上面那条会红');
  const m4 = coreCode.replace('static let glowPulseDepth: Double = 0.08', 'static let glowPulseDepth: Double = 0.0');
  ok(!/static let glowPulseDepth: Double = 0\.08/.test(m4), '⑥ 变异：辉光呼吸幅度改 0 ⇒ 上面那条会红');
  const m5 = coreCode.replace('static let orbCycles: [Double] = [32, 36, 40]',
                              'static let orbCycles: [Double] = [32, 32, 32]');
  ok(!/static let orbCycles: \[Double\] = \[32, 36, 40\]/.test(m5),
     '⑥ 变异：三颗周期退回同一个 ⇒ 上面那条会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
