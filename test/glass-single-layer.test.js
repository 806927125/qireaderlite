#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：顶栏「分类按钮」单层玻璃 + 筛选胶囊保持原样**（2026-12-04 用户三次截图 + 明确要求）⭐⭐⭐⭐⭐
 *
 * ① **顶栏分类按钮**（ToolbarItem）：iOS 26 会**自动**给 toolbar 项套 Liquid Glass
 *    ⇒ 我们再叠自己的 liquidGlass = **双层** ⇒ 必须用 sharedBackgroundVisibility(.hidden) 把系统那层藏掉 ⭐⭐⭐
 * ② **筛选胶囊**（平台/类型/频道/状态…）：用户明确要求 **「这个我要原来的那样啊」**
 *    ⇒ build372 / build374 我把它改成 Button + popover 是**改错了对象** ⇒ 已整段回退
 *    ⇒ 门禁钉住「不许再改」：必须还是 Menu + glassCapsule，且不许有 popover / openFilter / filterOptions ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const FILE = path.join(ROOT, 'QiReaderLite/Features/Explore/ExploreView.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

/** 剥注释（不剥会被「修复说明里的旧写法」骗过去 ⇒ 假绿）⭐⭐⭐ */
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

const raw = fs.readFileSync(FILE, 'utf8');
const code = stripComments(raw);

console.log('\n── ① 顶栏「分类按钮」（ToolbarItem）：系统那层玻璃必须显式藏掉 ──');
// ⚠️ 2026-12-04 CI 实锤：加了这个修饰符后 body 类型检查超时 ⇒ 已把整块拆成独立属性 navCapsule ⭐⭐⭐
const nav = /private var navCapsule[\s\S]{0,3200}?\n    \}/.exec(code);
const navSrc = nav ? nav[0] : '';
ok(navSrc.length > 0, '① 能定位到 navCapsule（顶栏分类按钮）');
// ⭐⭐⭐ **不许叠我们自己的玻璃**（iOS 26 给 toolbar 项自动套一层 ⇒ 再叠就是双层）⭐⭐⭐
ok(!/\.liquidGlass\(/.test(navSrc) && !/glassCapsule\(\)/.test(navSrc) && !/glassEffectShape\(/.test(navSrc),
   '① ⭐ navCapsule 里没有我们自己的玻璃（只剩系统 toolbar 那一层）');
ok(!/sharedBackgroundVisibility/.test(code),
   '① 没有 sharedBackgroundVisibility（CI 实锤该 API 在本 SDK 不存在 ⇒ 不许再写）');
ok(/ToolbarItem\(placement: \.topBarTrailing\)\s*\{\s*navCapsule\s*\}/.test(code),
   '① toolbar 里挂的就是它（拆成独立属性 ⇒ body 不会类型检查超时）');
const plainCount = (navSrc.match(/\.buttonStyle\(\.plain\)/g) || []).length;
ok(plainCount >= 2, '① 内层两个按钮都是 .plain（系统不给它们各画一层底）', '实际 ' + plainCount + ' 处');

console.log('\n── ② 筛选胶囊：保持原样（用户明确要求），不许再改成 Button/popover ──');
const chip = /private func filterChip[\s\S]{0,2600}?\n    \}/.exec(code);
const chipSrc = chip ? chip[0] : '';
ok(chipSrc.length > 0, '② 能定位到 filterChip');
ok(/return Menu\s*\{/.test(chipSrc), '② ⭐ 筛选胶囊还是 Menu（原来的样子）');
ok(/glassCapsule\(\)/.test(chipSrc), '② 胶囊自己那层玻璃还在');
ok(!/\.popover\(/.test(chipSrc), '② 没有 popover（不许再改交互）');
ok(!/openFilter/.test(code), '② 没有 openFilter 状态（回退干净）');
ok(!/func filterOptions/.test(code), '② 没有 filterOptions（回退干净）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
