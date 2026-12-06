#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：顶栏边缘必须是【柔和模糊】，不许是硬边色带** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/navbar-scroll-edge-soft.test.js
 *
 * 2026-12-06 用户（真机对比截图）：「顶部的这个能不能改成这种渐进的效果」
 *   → 第一版我改成自定义渐变 .toolbarBackground(LinearGradient…) ⇒ **真机「还是一样」**
 *   → 用户：「这个是系统的原因，27 就变成这样了，说是要改个 api 就可以了」
 *
 * ⚠️⚠️⚠️ **根因**（Apple 开发者论坛 831168 + Apple 文档）：⭐⭐⭐
 *   iOS 27 把「顶栏背景色带」**带回来了**，系统在我们自己的 toolbarBackground **之上**
 *   再画一层滚动边缘效果 ⇒ 自定义背景被盖掉 / 互相干扰
 *   （Apple：「自定义背景 might overlay or interfere with … the scroll edge effect」）
 *
 * ✅ **正解 = 改系统那个 API**：
 *   ScrollEdgeEffectStyle（Apple 文档原文）
 *     · .hard = 「线性、**近乎不透明**的边界」  ← 硬边色带
 *     · .soft = 「在固定控件和滚动内容之间形成一道**微妙的模糊边界**」← 渐进
 *   ⇒ .scrollEdgeEffectStyle(.soft, for: .top)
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
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const root = strip(read('QiReaderLite/App/RootView.swift'));
const store = strip(read('QiReaderLite/App/AppThemeStore.swift'));

console.log('\n── ① 顶栏边缘：必须 .soft，不许 .hard / .automatic ──');
{
  ok(/\.scrollEdgeEffectStyle\(\.soft, for: \.top\)/.test(root),
     '① ⭐⭐⭐ 顶栏边缘 = .scrollEdgeEffectStyle(.soft, for: .top)（微妙的模糊边界 = 渐进）');
  ok(!/\.scrollEdgeEffectStyle\(\.hard/.test(root),
     '① ⭐⭐⭐ 不许 .hard（线性、近乎不透明 = 你截图里那条硬边带子）');
  ok(!/\.scrollEdgeEffectStyle\(\.automatic/.test(root),
     '① ⭐⭐ 不许 .automatic（系统自己决定 ⇒ iOS 27 上就是硬边）');
  const m1 = root.split('.scrollEdgeEffectStyle(.soft, for: .top)').join('.scrollEdgeEffectStyle(.hard, for: .top)');
  ok(!/\.scrollEdgeEffectStyle\(\.soft, for: \.top\)/.test(m1),
     '① 变异：改回 .hard ⇒ 会被上面那条抓住（真机上就是硬边）');
}

console.log('\n── ② 不许再自己画顶栏背景（会被系统的边缘效果盖掉 / 互相干扰）──');
{
  ok(!/\.toolbarBackground\(\s*LinearGradient\(/.test(root),
     '② ⭐⭐⭐ 不许自定义渐变 toolbarBackground（上一版就是这么「还是一样」的）');
  ok(!/\.toolbarBackground\(\.ultraThinMaterial, for: \.navigationBar\)/.test(root),
     '② ⭐⭐⭐ 不许 .ultraThinMaterial 硬边磨砂带');
  ok(/\.toolbarBackground\(\.visible, for: \.navigationBar\)/.test(root),
     '② ⭐⭐ 顶栏自己的背景仍然 .visible（否则标题后面什么都没有）');
  ok(/\.toolbarColorScheme\(scheme, for: \.navigationBar\)/.test(root),
     '② ⭐ 标题/按钮的配色方案保留');
  const m2 = root.replace('.toolbarBackground(.visible, for: .navigationBar)',
                          '.toolbarBackground(.ultraThinMaterial, for: .navigationBar)');
  ok(!/\.toolbarBackground\(\.visible, for: \.navigationBar\)/.test(m2),
     '② 变异：换回 .ultraThinMaterial ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 上一版为「自己画渐变」加的那套死代码必须清掉 ──');
{
  ok(!/topScrim/.test(root) && !/topScrim/.test(store),
     '③ ⭐⭐ RootView / AppThemeStore 里不许再留 topScrim');
  ok(!/wallpaperTopColor/.test(store) && !/topEdgeColor/.test(store),
     '③ ⭐⭐ AppThemeStore 里不许再留 wallpaperTopColor / topEdgeColor（已经不用了）');
  ok(!/cg\.cropping\(to: CGRect\(x: 0, y: 0, width: cg\.width, height: h\)\)/.test(store),
     '③ ⭐ 不许留着「取壁纸顶边平均色」那段');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
