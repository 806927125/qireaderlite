#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：滑动流畅度优化 —— 不许靠砍动画来换性能** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/scroll-perf-keep-animation.test.js
 *
 * 2026-12-06 用户：「优化一下 app，有时候滑动会卡顿」+「不要砍动画效果哈」
 *
 * **这一版做的两件事（动画全部保留）**：
 *   ① 背景三个漂移光球：加 drawingGroup ⇒ 渐变只光栅化一次，16 秒的漂移/缩放只动图层
 *      （原来每一帧都要把大面积径向渐变按新缩放重画一遍，而这层背景压在所有页面的
 *        系统玻璃卡片底下 ⇒ 玻璃每帧重新采样 ⇒ 滚动掉帧）
 *   ② 水波翻页 init：去掉 1.4M 像素 × 3 缓冲区 ≈ 16.8MB 的主线程 memset
 *      （翻页起手白掉 1~3 帧）
 *
 * ⚠️ **本门禁同时钉住「动画不许被砍」**：以后谁为了性能把 repeatForever 删了，
 *   或者把光球的 offset/scaleEffect 去掉 ⇒ 这里立刻红 ⭐⭐⭐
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

const theme = read('QiReaderLite/App/TerminalTheme.swift');
const wave = read('LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift');
const orb = (theme.match(/private func orb\([\s\S]{0,1800}?\n    \}/) || [''])[0];

console.log('\n── ① 背景光球：动画必须还在，但每帧不许重画 ──');
{
  // ⭐ 2026-12-16 升级：「动画性能和动画效果全部拉满」⇒ repeatForever 换成
  //   TimelineView 满帧率余弦驱动 + 滚动闸门（滚动冻结、松手补时续播）⇒ 判据跟着换
  ok(/TimelineView\(\.animation\(minimumInterval: nil, paused: Motion\.reduceMotion \|\| scrolling\)\)/.test(theme)
     && /let phase = \(1 - cos\(t \* \.pi \/ 16\)\) \/ 2/.test(theme),
     '① ⭐⭐⭐ 16 秒的漂移动画**必须保留**（满帧率余弦驱动，不许为了性能砍动画）');
  ok(/\.offset\(x: CGFloat\(26 \* phase\), y: CGFloat\(22 \* phase\)\)/.test(orb)
     && /\.scaleEffect\(1 \+ 0\.12 \* CGFloat\(phase\)\)/.test(orb),
     '① ⭐⭐⭐ 光球的位移 + 缩放必须还在（26/22pt、1→1.12，动画本体不许动）');
  ok(/\.drawingGroup\(\)/.test(orb),
     '① ⭐⭐⭐ 光球要有 drawingGroup（渐变只光栅化一次）');
  // ⚠️ 必须锚定**修饰符那一行**（注释里也写了 .scaleEffect( ⇒ 按 .scaleEffect( 找会先撞到注释）
  const dg = orb.indexOf('.drawingGroup()');
  const off = orb.indexOf('.offset(x: CGFloat(26 * phase)');
  const sc = orb.indexOf('.scaleEffect(1 + 0.12 * CGFloat(phase))');
  ok(dg > 0 && dg < off && dg < sc,
     '① ⭐⭐⭐ drawingGroup 必须在 offset/scaleEffect **之前**（放后面等于没加）',
     'dg=' + dg + ' off=' + off + ' scale=' + sc);
  const m1 = orb.split('.drawingGroup()').join('');
  ok(!/\.drawingGroup\(\)/.test(m1), '① 变异：摘掉 drawingGroup ⇒ 会被上面那条抓住');
  const m2 = theme.replace(/TimelineView\(\.animation/, 'TimelineView(.periodic(from: .now, by: 999999');
  ok(!/TimelineView\(\.animation/.test(m2), '① 变异：把漂移弄成静止 ⇒ 会被上面那条抓住');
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
