#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：玻璃通透度滑块必须真的有用**（2026-12-06 用户：「玻璃通透度不够」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/glass-transparency.test.js
 *
 * **根因**：白纱是 `max(glassTint, minVeil)`，而各处写死了下限
 *   （卡片浅色 0.16 / 胶囊 0.10 / 面板 0.10）⇒ **滑块调到 0 也照样盖一层白纱** ⇒ 怎么调都不透。
 *   加上浅色底强制 `.regular`（自带磨砂底）⇒ 浅色下更实。
 *
 * **修法**：下限跟着滑块走（`min(minVeil, max(0.02, glassTint))`）；
 *   浅色底在滑块拉到底时换成 `.clear`。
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

const glass = read('QiReaderLite/App/LiquidGlass.swift');
const comps = read('QiReaderLite/App/Components.swift');

console.log('\n── ① 系统玻璃那条路：白纱下限要跟滑块走 ──');
{
  ok(/let floor = min\(minVeil, max\(0\.02, glassTint\)\)/.test(glass),
     '① ⭐⭐⭐ 下限 = min(minVeil, max(0.02, glassTint))（滑块调低 ⇒ 下限跟着降）');
  ok(/let veil = Color\.white\.opacity\(max\(glassTint, floor\)\)/.test(glass),
     '① ⭐⭐⭐ 白纱 = max(glassTint, floor)');
  ok(!/Color\.white\.opacity\(max\(glassTint, minVeil\)\)/.test(glass),
     '① ⭐⭐⭐ 不许退回「写死下限」（那样滑块调到 0 也不透）');
  // ⚠️ 两条路（系统 / 手搓）各有一处 ⇒ 必须全部替换（replace 只换第一处 ⇒ 假红）
  const m1 = glass.split('let floor = min(minVeil, max(0.02, glassTint))').join('let floor = minVeil');
  ok(!/let floor = min\(minVeil, max\(0\.02, glassTint\)\)/.test(m1), '① 变异：退回写死下限 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 手搓那条路：同样要一致 ──');
{
  ok(/GlassFill\(tint: tint, strength: s, veil: max\(glassTint, floor\), noMaterial: noMaterial\)/.test(glass),
     '② ⭐ 手搓版也用 floor（两条路观感一致）；noMaterial 一路传到填充层');
}

console.log('\n── ③ 浅色底：通透度拉到底时换 .clear ──');
{
  ok(/@Environment\(\\\.glassTint\) private var glassTint/.test(comps),
     '③ ⭐ GlassCard 读得到滑块');
  ok(/variant: light \? \(glassTint < 0\.08 \? \.clear : \.regular\) : variant/.test(comps),
     '③ ⭐⭐⭐ 浅色底：滑块拉到底 ⇒ .clear（真通透），否则 .regular（有磨砂底才像玻璃）');
  const m3 = comps.replace('variant: light ? (glassTint < 0.08 ? .clear : .regular) : variant',
                            'variant: light ? .regular : variant');
  ok(!/glassTint < 0\.08 \? \.clear/.test(m3), '③ 变异：退回「浅色永远 .regular」⇒ 会被上面那条抓住');
}

console.log('\n── ④ 别的门禁不许被带坏（单层玻璃那条老规矩）──');
{
  ok(!/\.liquidGlass\(/.test(read('QiReaderLite/Features/Explore/ExploreView.swift')
     .match(/private var navCapsule[\s\S]{0,3200}?\n    \}/)?.[0] || ''),
     '④ 顶栏胶囊仍然不叠自己的玻璃（单层）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
