#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：Menu 的 label 不许叠系统玻璃**（2026-12-04 用户截图实证）⭐⭐⭐⭐⭐
 *
 * **真机症状**：发现页筛选胶囊看起来是**双层玻璃**（用户原话：「分类胶囊的怎么双层玻璃，应该要单层玻璃的」）
 *
 * **根因**：`Menu` 的 label 会自带**系统按钮样式**，而 iOS 26 上**系统按钮样式本身就是一层玻璃**
 *   ⇒ 叠在我们自己的 `.glassCapsule()` 上 = **双层**
 *   （全 App 其它地方都是「按钮 `.buttonStyle(.plain)` + 一层玻璃」⇒ 只有 Menu 这处漏了）⭐⭐⭐
 *
 * **本门禁钉两件事**（都能被 test/mutation-glass-single-layer.sh 打红）：
 *   ① 任何 `Menu` 只要 label 链上有玻璃修饰符，就必须关掉系统那层
 *      （`.buttonStyle(.plain)` 或 `.menuStyle(.borderlessButton)`）
 *   ② 发现页的筛选胶囊（`filterChip`）必须**两个都写**（双保险）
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

function swiftFiles(dir) {
  const out = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...swiftFiles(p));
    else if (e.name.endsWith('.swift')) out.push(p);
  }
  return out;
}

/**
 * 剥掉 Swift 注释（行注释 + 块注释）；字符串字面量里的 // 保留。
 * ⚠️ 必须剥：修复说明的注释里就写着 .buttonStyle(.plain) / glassCapsule()
 *   ⇒ 不剥的话，变异把**代码**删了，断言还能在**注释**里匹配到 ⇒ 假绿 ⭐⭐⭐
 */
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

const GLASS = ['glassCapsule(', 'glassCircle(', 'liquidGlass(', 'glassEffectShape('];
const files = swiftFiles(APP);

console.log('\n── ① Menu + 玻璃 ⇒ 必须关掉系统那层 ──');
let menuWithGlass = 0;
for (const f of files) {
  const text = fs.readFileSync(f, 'utf8');
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    // ⚠️ 不能要求行首（实际写法是 `return Menu {`）⇒ 第一版扫到 0 处 = 门禁形同虚设 ⭐⭐⭐
    if (!/\bMenu\s*\{/.test(lines[i])) continue;
    const block = stripComments(lines.slice(i, i + 45).join('\n'));
    const hasGlass = GLASS.some((g) => block.includes(g));
    if (!hasGlass) continue;
    menuWithGlass++;
    const rel = path.relative(ROOT, f);
    const killed = block.includes('.buttonStyle(.plain)') || block.includes('.menuStyle(.borderlessButton)');
    ok(killed, '⭐ ' + rel + ':' + (i + 1) + ' 的 Menu 关掉了系统按钮样式（只剩一层玻璃）');
  }
}
ok(menuWithGlass >= 1, '① 至少扫到一处「Menu + 玻璃」（否则这条门禁是空的）', '扫到 ' + menuWithGlass + ' 处');

console.log('\n── ② 发现页筛选胶囊：两个保险都要在 ──');
const explore = fs.readFileSync(path.join(APP, 'Features/Explore/ExploreView.swift'), 'utf8');
const chip = /private func filterChip[\s\S]{0,2400}?\n    \}/.exec(explore);
// ⚠️ 断言前必须剥注释（见上面 stripComments 的说明）⭐⭐⭐
const chipSrc = chip ? stripComments(chip[0]) : '';
ok(chipSrc.length > 0, '② 能定位到 filterChip');
ok(/\.menuStyle\(\.borderlessButton\)/.test(chipSrc), '② ⭐ 有 .menuStyle(.borderlessButton)');
ok(/\.buttonStyle\(\.plain\)/.test(chipSrc), '② ⭐ 有 .buttonStyle(.plain)');
ok(/glassCapsule\(\)/.test(chipSrc), '② 我们自己那层玻璃还在（没为了单层把玻璃删掉）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
