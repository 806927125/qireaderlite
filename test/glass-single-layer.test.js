#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：筛选胶囊必须是「Button + 唯一一层玻璃」**（2026-12-04 两轮真机实证）⭐⭐⭐⭐⭐
 *
 * **真机症状**：发现页筛选胶囊（平台/类型/频道/状态…）看起来是**双层玻璃**
 *   （用户原话：「分类胶囊的怎么双层玻璃，应该要单层玻璃的」；build372 装了还是双层）
 *
 * **根因**：胶囊原来是 `Menu`，而 **Menu 的 label 自带系统按钮样式**——
 *   **iOS 26 上系统按钮样式本身就是一层玻璃**，而且 `.buttonStyle(.plain)` /
 *   `.menuStyle(.borderlessButton)` **都关不掉**（build372 实证）⭐⭐⭐
 *   ⇒ 叠在我们自己的 `.glassCapsule()` 上 = 双层
 *
 * **正解**：**不许用 Menu** ⇒ 普通 Button（`.plain`）+ 我们唯一的一层玻璃；选项用 popover 自己弹。
 *
 * 本门禁钉两件事（都能被 test/mutation-glass-single-layer.sh 打红）：
 *   ① 全 App：任何 `Menu` 的 label 上**不许**叠玻璃（叠了必然双层）
 *   ② 发现页筛选胶囊：没有 Menu / 是 Button / 有 `.buttonStyle(.plain)` /
 *      `glassCapsule()` 恰好 1 处 / 选项走 `.popover` 且 iPhone 上保持 popover
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const APP = path.join(ROOT, 'QiReaderLite');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

/** 剥掉 Swift 注释（行 + 块；字符串里的 // 保留）—— 不剥会被「修复说明里的旧写法」骗过去 ⇒ 假绿 ⭐⭐⭐ */
function stripComments(src) {
  let out = '';
  let i = 0;
  let inLine = false, inBlock = false, inStr = false, quote = '';
  while (i < src.length) {
    const c = src[i];
    const n = src[i + 1];
    if (inLine) { if (c === '\n') { inLine = false; out += c; } i++; continue; }
    if (inBlock) { if (c === '*' && n === '/') { inBlock = false; i += 2; continue; } i++; continue; }
    if (inStr) {
      if (c === '\\') { out += c + (n === undefined ? '' : n); i += 2; continue; }
      out += c; if (c === quote) inStr = false; i++; continue;
    }
    if (c === '/' && n === '/') { inLine = true; i += 2; continue; }
    if (c === '/' && n === '*') { inBlock = true; i += 2; continue; }
    if (c === '"' || c === "'") { inStr = true; quote = c; out += c; i++; continue; }
    out += c; i++;
  }
  return out;
}

function swiftFiles(dir) {
  const out = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...swiftFiles(p));
    else if (e.name.endsWith('.swift')) out.push(p);
  }
  return out;
}

const GLASS = ['glassCapsule(', 'glassCircle(', 'liquidGlass(', 'glassEffectShape('];

console.log('\n── ① 全 App：Menu 的 label 上不许叠玻璃（iOS 26 关不掉 ⇒ 必然双层）──');
let bad = 0;
for (const f of swiftFiles(APP)) {
  const lines = fs.readFileSync(f, 'utf8').split('\n');
  for (let i = 0; i < lines.length; i++) {
    // ⚠️ 不能要求行首（实际写法是 `return Menu {`）⭐⭐⭐
    if (!/\bMenu\s*\{/.test(lines[i])) continue;
    const block = stripComments(lines.slice(i, i + 45).join('\n'));
    if (!GLASS.some((g) => block.includes(g))) continue;
    bad++;
    console.log('  ✗', path.relative(ROOT, f) + ':' + (i + 1), 'Menu 的 label 上叠了玻璃（必然双层）');
    fail++;
  }
}
if (bad === 0) ok(true, '① 全 App 没有任何「Menu + 玻璃」的组合');

console.log('\n── ② 发现页筛选胶囊：Button + 唯一一层玻璃 + popover ──');
const explore = fs.readFileSync(path.join(APP, 'Features/Explore/ExploreView.swift'), 'utf8');
const chip = /private func filterChip[\s\S]{0,2600}?\n    \}/.exec(explore);
const chipSrc = chip ? stripComments(chip[0]) : '';
ok(chipSrc.length > 0, '② 能定位到 filterChip');
ok(!/\bMenu\s*\{/.test(chipSrc), '② ⭐ 筛选胶囊里没有 Menu（Menu 的系统玻璃关不掉）');
ok(/Button\s*\{/.test(chipSrc), '② 是普通 Button');
ok(/\.buttonStyle\(\.plain\)/.test(chipSrc), '② ⭐ 有 .buttonStyle(.plain)（系统不画自己的底）');
const glassCount = (chipSrc.match(/glassCapsule\(\)/g) || []).length;
ok(glassCount === 1, '② ⭐ 胶囊上只有一层玻璃（glassCapsule 恰好 1 处）', '实际 ' + glassCount + ' 处');
ok(/\.popover\(item:/.test(chipSrc), '② 选项用 popover 弹（不用 Menu）');
ok(/\.presentationCompactAdaptation\(\.popover\)/.test(chipSrc), '② iPhone 上也保持 popover（不退化成整屏 sheet）');

console.log('\n── ③ 顶栏「分类按钮」（ToolbarItem）：系统那层玻璃必须显式藏掉 ──');
// ⚠️ iOS 26 会**自动**给 toolbar 项套 Liquid Glass ⇒ 我们再叠自己的 = 双层（用户第三次截图实证）⭐⭐⭐
const tb = /ToolbarItem\(placement: \.topBarTrailing\)[\s\S]{0,2600}?\n            \}/.exec(explore);
const tbSrc = tb ? stripComments(tb[0]) : '';
ok(tbSrc.length > 0, '③ 能定位到顶栏分类按钮（ToolbarItem）');
ok(/\.liquidGlass\(cornerRadius: 999\)/.test(tbSrc), '③ 我们自己那层玻璃还在（形状/浓度由我们说了算）');
ok(/\.sharedBackgroundVisibility\(\.hidden\)/.test(tbSrc),
   '③ ⭐ 系统给 toolbar 项的玻璃被显式藏掉（只剩一层）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
