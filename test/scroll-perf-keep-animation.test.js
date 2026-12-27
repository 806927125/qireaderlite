#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：滑动流畅度优化 —— 不许靠砍动画来换性能** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/scroll-perf-keep-animation.test.js
 *
 * 2026-12-06 用户：「优化一下 app，有时候滑动会卡顿」+「不要砍动画效果哈」
 * 2026-12-27 用户：「UI 滑动有时候会掉帧」→ 更正「**我说错了是不能缩减动画**」+「动画质量要增加」
 *
 * **历次做过的事（动画全部保留）**：
 *   ① 背景（build1052 起）：从 `TimelineView` 每帧重算 SwiftUI ⇒ 换成 **Core Animation 图层**
 *      （渐变/星点烤一次位图 + `CABasicAnimation` 在 **render server** 上漂移/缩放/闪烁/呼吸）
 *      ⇒ 主线程零逐帧开销；**滚动时不再冻结背景**（旧版「滚动即暂停」= 把动画停了）
 *      ⇒ 幅度/周期/相位钉在 Core/BackdropMotion.swift（细节门禁：test/backdrop-ca.test.js）
 *   ② 水波翻页 init：去掉 1.4M 像素 × 3 缓冲区 ≈ 16.8MB 的主线程 memset
 *
 * ⚠️ **本门禁同时钉住「动画不许被砍」**：光球漂移/缩放、星屑闪烁、水波逐像素取样
 *   都得在；谁为了性能删掉 ⇒ 立刻红 ⭐⭐⭐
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
const wave = read('LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift');

console.log('\n── ① 背景：render server 直驱（动画不砍；主线程零逐帧）──');
{
  // ⭐ 2026-12-27 升级：TimelineView 每帧重算 ⇒ CA 图层（主线程零逐帧 + 滚动不冻结 = 动画一点没少）
  ok(/TerminalBackdropField\(isDark: scheme == \.dark\)/.test(themeCode)
     && !/TimelineView\(/.test(themeCode)
     && !/struct StarField/.test(themeCode),
     '① ⭐⭐⭐ 背景不再用 TimelineView 每帧重算（CA 图层场，主线程零逐帧）');
  ok(/CABasicAnimation\(keyPath: keyPath\)/.test(layerCode)
     && /a\.autoreverses = true/.test(layerCode)
     && /a\.repeatCount = \.infinity/.test(layerCode),
     '① ⭐⭐⭐ 漂移/闪烁是无限往返的 CA 动画（render server 插值）');
  ok(/loopAnimation\(keyPath: "position\.x"/.test(layerCode)
     && /loopAnimation\(keyPath: "position\.y"/.test(layerCode)
     && /loopAnimation\(keyPath: "transform\.scale"/.test(layerCode),
     '① ⭐⭐⭐ 光球位移 X/Y + 缩放三个通道都在（动画本体不许砍）');
  ok(/static let driftX: Double = 26/.test(core)
     && /static let driftY: Double = 22/.test(core)
     && /static let scaleRise: Double = 0\.12/.test(core),
     '① ⭐⭐⭐ 漂移 26/22pt、缩放 1→1.12 —— 与旧版逐字一致（幅度不许改小）');
  ok(/static let twinkleLow: Double = 0\.18/.test(core)
     && /static let twinkleHigh: Double = 0\.48/.test(core),
     '① 星屑闪烁 0.18↔0.48 保留');
  ok(layer.includes('0x9E3779B97F4A7C15') && layer.includes('0x85EBCA6B24C27929'),
     '① 两套星图种子不变（星点位置一样）');
  ok(!/ScrollGate/.test(themeCode) && !/ScrollGate/.test(layerCode),
     '① ⭐⭐⭐ 滚动时不再冻结背景（旧版「滚动即暂停」= 缩减动画 ⇒ 已去掉）');
  ok(!/drawingGroup/.test(layerCode) && !/\.blur\(/.test(layerCode)
     && !/drawingGroup/.test(themeCode) && !/\.blur\(/.test(themeCode),
     '① 背景层零 drawingGroup / blur（大面积逐帧重画）');
  ok(/UIGraphicsImageRenderer\(size:/.test(layerCode)
     && /NSCache<NSString, CGImage>/.test(layerCode),
     '① 渐变/星点烤一次位图 + NSCache 复用（之后只是图层合成）');

  const m1 = layerCode.replace('a.autoreverses = true', 'a.autoreverses = false');
  ok(!/a\.autoreverses = true/.test(m1), '① 变异：摘掉 autoreverses（只播半程）⇒ 上面那条会红');
  const m2 = core.replace('static let driftX: Double = 26', 'static let driftX: Double = 0');
  ok(!/static let driftX: Double = 26/.test(m2), '① 变异：把漂移幅度砍成 0 ⇒ 上面那条会红');
  const m3 = theme + '\nlet _mut = TimelineView(.animation) { _ in EmptyView() }';
  ok(/TimelineView\(/.test(strip(m3)), '① 变异：把 TimelineView 塞回来 ⇒ 上面那条会红');
  const m4 = theme.replace('TerminalBackdropField(isDark: scheme == .dark)',
                           'TerminalBackdropField(isDark: scheme == .dark).motionScrollGate()');
  ok(/ScrollGate/.test(strip(m4)), '① 变异：把滚动冻结加回来 ⇒ 上面那条会红');
  const m5 = layer.replace('a.repeatCount = .infinity', 'a.repeatCount = 1');
  ok(!/a\.repeatCount = \.infinity/.test(m5), '① 变异：动画只播一次 ⇒ 上面那条会红（动画被砍）');
}

console.log('\n── ② 水波翻页：起手不许在主线程白填 16.8MB ──');
{
  ok(!/oldPixels\.initialize\(repeating: 255/.test(wave)
     && !/newPixels\.initialize\(repeating: 255/.test(wave)
     && !/outPixels\.initialize\(repeating: 255/.test(wave),
     '② ⭐⭐⭐ init 里不许再预填三个缓冲区（1.4M 像素 × 3 ≈ 16.8MB memset）');
  ok(/private func fill\(/.test(wave) && /guard let image else \{ fill\(buffer\); return \}/.test(wave),
     '② ⭐⭐⭐ rasterize 拿不到位图要兜底填白（否则缓冲区是未初始化的垃圾）');
  // ⚠️ 敢不预填的前提：out 每帧被整块写满
  ok(/for y in 0\.\.<h[\s\S]{0,260}?for x in 0\.\.<w/.test(wave) && /p\[3\] = 255/.test(wave),
     '② ⭐⭐ out 缓冲区每帧被逐像素整块写满（所以才敢不预填）');
  // 水波本体不许被动（位移表 + 逐像素循环都要在）
  ok(/tabDxOld\[i\] = Int32/.test(wave) && /tabDy\[i\] = Int32/.test(wave)
     && /let po = old \+ \(sy \* w \+ ox\) \* 4/.test(wave),
     '② ⭐⭐⭐ 水波位移表 + 逐像素取样都还在（动画本体不许动）');
  const m3 = wave.split('guard let image else { fill(buffer); return }')
                 .join('guard let image else { return }');
  ok(!/guard let image else \{ fill\(buffer\); return \}/.test(m3),
     '② 变异：去掉兜底填白 ⇒ 会被上面那条抓住');
  const m4 = wave.replace('outPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)',
                          'outPixels = UnsafeMutablePointer<UInt8>.allocate(capacity: row * h)\n        outPixels.initialize(repeating: 255, count: row * h)');
  ok(/outPixels\.initialize\(repeating: 255/.test(m4),
     '② 变异：把预填加回去 ⇒ 会被「不许预填」那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
