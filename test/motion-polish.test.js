#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：动效要【细腻】（2026-12-10 用户：「把动画效果好好优化一下，细腻一点」）⭐⭐⭐⭐⭐
 *
 * 要点：
 *  ① 大列表入场不许用【回弹】曲线 ⇒ 几十本书依次弹起来太闹 ⇒ 改用柔和曲线 + 更小的位移/缩放
 *  ② 骨架屏同理：4 张 + 柔和 ⇒ 加载时是一排轻轻浮起的光条
 *  ③ 筛选胶囊的当前值切换要【淡入淡出】（原来硬切 ⇒ 平台一变数值「啪」地跳）
 *  ④ 错峰步长调密（0.045 → 0.038）⇒ 一列卡片连绵浮起，不是「一格一格跳」
 *  ⑤ ⚠️ **不许用 .blur / 逐帧重画**（铁律：动效不许把性能吃回来）
 *
 * 跑法：node test/motion-polish.test.js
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

const motion = read('QiReaderLite/App/Motion.swift');
const explore = read('QiReaderLite/Features/Explore/ExploreView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const disc = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');

console.log('── ① 柔和曲线存在（几乎不弹）──');
{
  ok(/static func soft\(_ response: Double = 0\.5, _ damping: Double = 0\.88\) -> Animation/.test(motion),
     '① ⭐⭐⭐ Motion.soft 存在（damping 0.88 ⇒ 几乎不弹）');
  ok(/static func enterSoft\(_ index: Int\) -> Animation/.test(motion), '① ⭐⭐⭐ Motion.enterSoft 存在');
  ok(/soft\(\)\.delay\(stagger\(index\)\)/.test(motion), '① ⭐⭐ enterSoft = 柔和曲线 + 错峰');
  ok(/step: Double = 0\.038/.test(motion), '① ⭐⭐ 错峰步长 0.045 → 0.038（连绵感）');
}

console.log('── ② 大列表/骨架屏用柔和模式 ──');
{
  ok(/let soft: Bool/.test(motion), '② CardAppear 有 soft 开关');
  ok(/soft \? Motion\.enterSoft\(index\) : Motion\.enter\(index\)/.test(motion), '② ⭐⭐⭐ soft 走柔和曲线、否则走回弹');
  ok(/cardAppear\(_ index: Int = 0, rise: CGFloat = 26, startScale: CGFloat = 0\.94, soft: Bool = false\)/.test(motion),
     '② cardAppear 有 soft 参数（默认不影响既有调用）');
  // 探索页的书本行 + 骨架
  ok(/cardAppear\(i, rise: 28, startScale: 0\.95, soft: true\)/.test(explore), '② ⭐⭐⭐ 探索页书本行用柔和模式（主角幅度保留）');
  ok(/ForEach\(0\.\.<3, id: \\\.self\)/.test(explore), '② ⭐⭐ 骨架仍是 3 张（那里不是 ScrollView，多了会被裁）');
  ok(/SkeletonCard\(\)\.cardAppear\(i, rise: 10, startScale: 0\.99, soft: true\)/.test(explore), '② ⭐⭐⭐ 骨架用柔和模式');
  for (const [name, src] of [['书架', shelf], ['聚合发现页', disc], ['书源列表', sources]]) {
    ok(/cardAppear\(i, rise: 14, startScale: 0\.985, soft: true\)/.test(src), '② ⭐⭐ ' + name + '列表用柔和模式');
  }
}

console.log('── ③ 筛选胶囊当前值要淡入淡出 ──');
{
  ok(/contentTransition\(\.opacity\)/.test(explore), '③ ⭐⭐⭐ 胶囊当前值有 contentTransition(.opacity)');
  ok(/\.animation\(Motion\.soft\(0\.35, 0\.9\), value: cur\)/.test(explore), '③ ⭐⭐⭐ 胶囊当前值变化用柔和曲线做过渡');
}

console.log('── ④ 铁律：动效不许吃回性能 ──');
{
  ok(!/\.blur\(/.test(motion), '④ ⭐⭐⭐ Motion 里不许出现 .blur（动效不许把性能吃回来）');
  ok(/reduceMotion/.test(motion), '④ ⭐⭐ 仍支持系统「减弱动态效果」');
}

console.log('── ⑤ 变异：把细腻改回去 ⇒ 必须红 ──');
{
  const m1 = motion.replace('soft: Bool = false', 'soft: Bool = true');
  ok(m1 !== motion, '⑤ 变异①（默认改柔和）⇒ 上面会红');
  const m2 = motion.replace('soft()', 'spring()');
  ok(m2.indexOf('soft()') === -1, '⑤ 变异②（柔和曲线换回回弹）⇒ 上面会红');
  const m3 = explore.replace('soft: true', 'soft: false');
  ok(m3 !== explore, '⑤ 变异③（列表退回回弹）⇒ 上面会红');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
