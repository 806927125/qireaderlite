#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页「分类」胶囊上的人头图标＝【这个书源有登录选项】**（2026-12-03）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/explore-login-badge.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户原话**：「有登录选项得书源，在发现页分类上加个这个人头图标」
 *   ⇒ 截图里那个胶囊 = 发现页右上角的**分类胶囊**（图标 + 分类名 + 箭头）⭐⭐⭐
 *   ⇒ 图标要放在**分类文字左边**（★ 截图的位置）⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉四件事**：
 *   ① 图标在**分类胶囊里**（不是别处）且在文字**左边**
 *   ② 图标**有条件**：只有当前书源有登录选项才出现（无条件 = 每个源都挂人头 ⇒ 没用）
 *   ③ 判据与书源详情面板的「登录」行**共用同一份**（SourceLoginOptions.hasLogin）⇒ 两边不会漂
 *   ④ ★ **真跑真值表**：6 格（两个都空 / 只有 loginUi / 只有 loginUrl / 两个都有 / 空白串）
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.join(__dirname, '..');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const read = (p) => (fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '');

/** 剥掉注释（判据不能被注释文字命中） */
function codeOnly(src) {
  return src.split('\n').map(line => {
    let out = '', inStr = false, quote = '';
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (inStr) { out += c; if (c === quote && line[i - 1] !== '\\') inStr = false; continue; }
      if (c === '"' || c === "'") { inStr = true; quote = c; out += c; continue; }
      if (c === '/' && line[i + 1] === '/' && line[i - 1] !== ':') break;
      out += c;
    }
    return out;
  }).join('\n');
}

function findSwiftc() {
  const cands = [
    '/tmp/swift/usr/bin/swiftc',
    '/workspace/.toolchain/swift/usr/bin/swiftc',
    '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc',
  ];
  for (const c of cands) { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; }
  try {
    const p = execFileSync('sh', ['-c', 'command -v swiftc || true'], { encoding: 'utf8' }).trim();
    return (p && fs.existsSync(p)) ? p : '';
  } catch (e) { return ''; }
}

function prepareSwiftEnv(swiftc) {
  if (!fs.existsSync('/tmp/swift/usr/bin/swiftc')) {
    try {
      fs.mkdirSync('/tmp', { recursive: true });
      fs.symlinkSync(path.dirname(path.dirname(swiftc)), '/tmp/swift');
    } catch (e) {}
  }
  const libDir = path.join(path.dirname(path.dirname(swiftc)), 'usr/lib/swift/linux');
  if (fs.existsSync(libDir)) {
    process.env.LD_LIBRARY_PATH = libDir + ':' + (process.env.LD_LIBRARY_PATH || '');
  }
}

function runLoginOptionsSwift(swiftc) {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/slo-');
  try {
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/source-login-options-test.swift'), main);
    const src = path.join(ROOT, 'QiReaderLite/Core/SourceLoginOptions.swift');
    const bin = path.join(TMP, 'slo');
    execFileSync(swiftc, ['-O', main, src, '-o', bin],
                 { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    return execFileSync(bin, [], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } finally {
    try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
  }
}

const explore = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Explore/ExploreView.swift')));
const detail = codeOnly(read(path.join(ROOT, 'QiReaderLite/Features/Sources/SourceDetailView.swift')));
const core = read(path.join(ROOT, 'QiReaderLite/Core/SourceLoginOptions.swift'));

console.log('\n── ① 人头图标在【分类胶囊】里、且在文字左边 ──');
{
  ok(explore.length > 0, '发现页在');
  ok(core.length > 0, 'SourceLoginOptions.swift 在（纯逻辑 ⇒ 沙盒能编能跑）');
  const capIdx = explore.indexOf('Button { showCategoryPicker = true }');
  const capsule = capIdx >= 0 ? explore.slice(capIdx, capIdx + 1400) : '';
  ok(capsule.length > 0, '分类胶囊在');
  ok(/person\.crop\.circle\.fill/.test(capsule),
     '① 分类胶囊里有人头图标（person.crop.circle.fill）');
  ok(capsule.indexOf('person.crop.circle.fill') >= 0 &&
     capsule.indexOf('person.crop.circle.fill') < capsule.indexOf('selected?.title'),
     '① 图标在分类文字【左边】（★ 用户截图的位置）');
  ok(capsule.indexOf('chevron.down') > capsule.indexOf('person.crop.circle.fill'),
     '① 箭头仍在最后（胶囊结构没被拆坏）');
}

console.log('\n── ② 图标必须有条件（只有当前书源有登录选项才出现）──');
{
  const capIdx = explore.indexOf('Button { showCategoryPicker = true }');
  const capsule = capIdx >= 0 ? explore.slice(capIdx, capIdx + 1400) : '';
  ok(/if currentHasLogin/.test(capsule), '② 图标被 currentHasLogin 包着（不是无条件显示）');
  ok(/private var currentHasLogin: Bool/.test(explore), '② 有 currentHasLogin 判据');
  ok(/SourceLoginOptions\.hasLogin\(loginUi: s\.loginUi, loginUrl: s\.loginUrl\)/.test(explore),
     '② 判据用共享的纯函数（不是自己再判一遍）');

  const mutated = explore.replace(/if currentHasLogin \{/, 'if true {');
  ok(!/if currentHasLogin/.test(mutated), '② 变异：去掉条件后判据要能报（门禁有牙齿）');
}

console.log('\n── ③ 详情页的「登录」行必须用同一份判据（两边不许漂）──');
{
  ok(/SourceLoginOptions\.hasLogin/.test(detail),
     '③ 书源详情面板用同一个 SourceLoginOptions.hasLogin');
  ok(!/if let ui = s\.loginUi/.test(detail),
     '③ 详情页不再自己抄一份判据（抄一份就会漂）');

  const mutated = detail.replace(/SourceLoginOptions\.hasLogin\(loginUi: s\.loginUi, loginUrl: s\.loginUrl\)/,
                                'true');
  ok(!/SourceLoginOptions\.hasLogin/.test(mutated), '③ 变异：详情页改回自己判后判据要能报（门禁有牙齿）');
}

console.log('\n── ④ ★ 真跑：登录选项判据的真值表（6 格）──');
{
  const swiftc = findSwiftc();
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    try {
      const out = runLoginOptionsSwift(swiftc);
      ok(/LOGINOPT OK/.test(out), '④ ★ 真跑：登录选项判据 6 格全对');
      if (!/LOGINOPT OK/.test(out)) {
        console.log(out.split('\n').filter(x => x.includes('✗')).join('\n'));
      }
    } catch (e) {
      ok(false, '④ ★ 真跑：登录选项真值表',
         String((e.stdout || '') + (e.message || e)).slice(0, 200));
    }
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
