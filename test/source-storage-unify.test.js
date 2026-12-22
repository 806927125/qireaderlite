#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐ **门禁：书源变量【每项一键】+ 凭据键让位 + 自动迁移**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-storage-unify.test.js
 *
 * ★ 用户原话：「把轻阅自己的关于登录的设置比如源变量这些全部删掉，把柴阅的都搬过来」
 *   ⇒ 这一版：书源变量从「一整份 JSON map」改成**柴阅那样「每项一个键」**⭐⭐⭐
 *   ⇒ 顺带两件必须一起做的：
 *     ① **保守合并对凭据键让位**（换了令牌能写进盘 ⇒ 不再「盘上永远是旧令牌」）⭐⭐⭐
 *     ② **老键自动迁移**（老用户不用重新登录）⭐⭐⭐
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

function findSwiftc() {
  const cands = ['/tmp/swift/usr/bin/swiftc', '/workspace/.toolchain/swift/usr/bin/swiftc',
                 '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc'];
  for (const c of cands) { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; }
  try {
    const p = execFileSync('sh', ['-c', 'command -v swiftc || true'], { encoding: 'utf8' }).trim();
    return (p && fs.existsSync(p)) ? p : '';
  } catch (e) { return ''; }
}
function prepareSwiftEnv(swiftc) {
  if (!fs.existsSync('/tmp/swift/usr/bin/swiftc')) {
    try { fs.mkdirSync('/tmp', { recursive: true }); fs.symlinkSync(path.dirname(path.dirname(swiftc)), '/tmp/swift'); } catch (e) {}
  }
  const libDir = path.join(path.dirname(path.dirname(swiftc)), 'usr/lib/swift/linux');
  if (fs.existsSync(libDir)) process.env.LD_LIBRARY_PATH = libDir + ':' + (process.env.LD_LIBRARY_PATH || '');
}
function runUnify(swiftc) {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/su-');
  try {
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/source-storage-unify-test.swift'), main);
    const files = ['QiReaderLite/Core/SourceVariables.swift', 'QiReaderLite/Core/SourceStateMerge.swift',
                   'QiReaderLite/Core/StationVarForm.swift',
                   'QiReaderLite/Core/LoginKeychain.swift',
                   'QiReaderLite/Core/EngineLog.swift'].map(f => path.join(ROOT, f));
    const bin = path.join(TMP, 'unify');
    execFileSync(swiftc, ['-O', main, ...files, '-o', bin], { encoding: 'utf8', stdio: ['ignore','pipe','pipe'] });
    return execFileSync(bin, [], { encoding: 'utf8', stdio: ['ignore','pipe','pipe'] });
  } finally { try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {} }
}

const vars = read(path.join(ROOT, 'QiReaderLite/Core/SourceVariables.swift'));
const merge = read(path.join(ROOT, 'QiReaderLite/Core/SourceStateMerge.swift'));

console.log('\n── ① ★ 真跑：每项一键 / 键序稳定 / 凭据键让位 / 自动迁移 ──');
{
  const swiftc = findSwiftc();
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    try {
      const out = runUnify(swiftc);
      ok(/UNIFY OK/.test(out), '① ★ 真跑：存储统一真值表全对');
      if (!/UNIFY OK/.test(out)) console.log(out.split('\n').filter(x => x.includes('✗')).join('\n'));
    } catch (e) {
      ok(false, '① ★ 真跑：存储统一真值表', String((e.stdout || '') + (e.message || e)).slice(0, 300));
    }
  }
}

console.log('\n── ② 静态：形态不许回退（每项一键 / 排序 / 让位 / 迁移）──');
{
  ok(/itemVarsPrefix = "cache_v_"/.test(vars), '② ★ 书源变量的物理键 = 柴阅的键空间（cache_v_）');
  ok(/legacyItemVarsPrefix = "sourcevars\.item\."/.test(vars), '② 老键前缀还在（迁移要用）');
  ok(/setItemValue\(v, name: k, for: sourceUrl\)/.test(vars), '② setVars 逐项写');
  const setItem = (vars.match(/static func setSourceVarItem[\s\S]*?\n    \}/) || [''])[0];
  ok(setItem.length > 0 && setItem.indexOf('mergeVarItem') < 0,
     '② ★ setSourceVarItem 不再「读整份 → 改一项 → 整份写回」（★ 并发覆盖的根因）');
  ok(/m\.keys\.sorted\(\)/.test(vars), '② 键序稳定（varsJSON 按键排序）');
  ok(/static func mergeMapPreservingLocal/.test(merge), '② ★ 合并在纯逻辑层（可真跑）');
  // ⚠️ 柴阅语义的【真身】：函数体就是 `incoming`（隐式返回 ⇒ 整份写穿）
  //   ⇒ 用「函数体取出来再比」而不是全文搜 `return incoming`（源码是隐式返回）
  const mergeFn = (merge.match(/static func mergeMapPreservingLocal[\s\S]*?\n    \}/) || [''])[0];
  ok(mergeFn.length > 0 && /^\s*incoming\s*$/m.test(mergeFn),
     '② ★ 合并 = 柴阅语义（站方新值整份写穿 ⇒ 换令牌/logout 立刻生效）');
  ok(!/mergeVarItem|mergeMapPreservingLocal\(local: local, incoming: incoming\)[\s\S]{0,200}local\[/m.test(mergeFn),
     '② ★ 合并里没有「本地赢」的按键级分支（★ 不许复活保守合并）');
  ok(!/looksLikeCredentialKey/.test(merge), '② ★ 凭据键判定已删（2026-12-03 用户「只剩门面」⇒ 不再按键级保留本地）');
  ok(/migrateLegacyVarsIfNeeded/.test(vars), '② 有老键自动迁移');
  ok(/legacyVarsPrefix = "sourcevars\."/.test(vars), '② 老键前缀（迁移读的就是它）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);