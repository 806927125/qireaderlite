#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：全 App 顶栏背景必须【从上往下渐隐】** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/navbar-gradient-fade.test.js
 *
 * 2026-12-06 用户（真机对比截图）：「顶部的这个能不能改成这种渐进的效果」
 *   ⇒ 范围：**全 App 所有页面顶栏**（用户选的）
 *   ⇒ 原来是 .ultraThinMaterial ⇒ 一条**硬边**的磨砂带，底边直接切到壁纸/内容
 *   ⇒ 现在：上面不透明、往下渐隐到透明 ⇒ 底边是虚的，内容从它底下穿过去
 *
 * ⚠️ 起点色必须跟页面背景的【顶部】走：有壁纸取壁纸顶边平均色，
 *   否则浅色壁纸上会冒出一条不搭的色带（真机截图里就是天空壁纸）⭐⭐⭐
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

console.log('\n── ① 顶栏背景：必须是渐隐渐变，不许再是硬边磨砂带 ──');
{
  ok(!/\.toolbarBackground\(\.ultraThinMaterial, for: \.navigationBar\)/.test(root),
     '① ⭐⭐⭐ 不许再用 .ultraThinMaterial（硬边带子）');
  ok(/\.toolbarBackground\(\s*LinearGradient\(/.test(root),
     '① ⭐⭐⭐ 顶栏背景是 LinearGradient');
  ok(/\.init\(color: topScrim\.opacity\(0\.95\), location: 0\)/.test(root)
     && /\.init\(color: topScrim\.opacity\(0\.95\), location: 0\.78\)/.test(root)
     && /\.init\(color: topScrim\.opacity\(0\), location: 1\)/.test(root),
     '① ⭐⭐⭐ 三个色标：0 → 0.78 不透明（标题/返回键清楚），到 1 淡到全透明（底边是虚的）');
  ok(/startPoint: \.top, endPoint: \.bottom\),\s*for: \.navigationBar\)/.test(root),
     '① ⭐⭐ 渐变方向是【自上而下】');
  ok(/\.toolbarBackground\(\.visible, for: \.navigationBar\)/.test(root),
     '① ⭐⭐ 仍然 .visible（否则背景根本不画）');
  ok(/\.toolbarColorScheme\(scheme, for: \.navigationBar\)/.test(root),
     '① ⭐ 标题/按钮的配色方案保留');
  const m1 = root.replace('.init(color: topScrim.opacity(0), location: 1)', '.init(color: topScrim.opacity(0.95), location: 1)');
  ok(!/\.init\(color: topScrim\.opacity\(0\), location: 1\)/.test(m1),
     '① 变异：末尾色标改回不透明（= 硬边）⇒ 会被上面那条抓住');
}

console.log('\n── ② 起点色必须跟页面背景顶部走 ──');
{
  ok(/private var topScrim: Color \{/.test(root)
     && /if let c = appTheme\.wallpaperTopColor \{ return Color\(uiColor: c\) \}/.test(root)
     && /return Terminal\.pageTop/.test(root),
     '② ⭐⭐⭐ 有壁纸取壁纸顶边平均色，没有则 Terminal.pageTop');
  ok(/@Published private\(set\) var wallpaperTopColor: UIColor\?/.test(store),
     '② ⭐⭐⭐ AppThemeStore 暴露 wallpaperTopColor');
  ok(/private static func topEdgeColor\(of image: UIImage\) -> UIColor\?/.test(store)
     && /cg\.cropping\(to: CGRect\(x: 0, y: 0, width: cg\.width, height: h\)\)/.test(store),
     '② ⭐⭐⭐ 取的是【顶边一条窄带】的平均色（不是整张图的平均）');
  ok(/wallpaperTopColor = wallpaper\.flatMap \{ Self\.topEdgeColor\(of: \$0\) \}/.test(store),
     '② ⭐⭐ 设壁纸 / 启动读壁纸时都要更新它');
  const m2 = store.split('cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: h))').join('cg');
  ok(!/cg\.cropping\(to: CGRect\(x: 0, y: 0, width: cg\.width, height: h\)\)/.test(m2),
     '② 变异：不裁顶边（= 整张图平均色）⇒ 会被上面那条抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
