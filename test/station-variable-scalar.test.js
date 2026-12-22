#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：站方变量写【标量 token】必须留着**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/station-variable-scalar.test.js
 *
 * **真机症状**（✿UAA四合一（知秋））：「获取Token」成功后再点「查询Token」永远报「请输入有效token」
 *
 * **根因**：mergeStationVariable 用 decodeStringMap(value).isEmpty 判「引擎那份是不是空」
 *   ⇒ 而 decodeStringMap 要求以 { 开头 ⇒ **标量 token 也解不出 map** ⇒ 被当成「站方清空了这一格」
 *   ⇒ **token 每次写进去就被我们清掉** ⭐⭐⭐
 *   （站方 queryToken() 读 source.getVariable()，长度 ≤ 60 就报「请输入有效token」）
 *
 * **本门禁为什么能真咬**：把 SourceVariables / SourceStateMerge / StationVarForm **真编出来跑真值表**
 *   （不是文本匹配）⇒ 标量留着 / 空串真清 / map 仍整份写穿 / 形态证据记成 credential
 */
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra ? '  → ' + extra : '')); }
};

function findSwiftc() {
  const cands = ['/tmp/swift/usr/bin/swiftc', '/workspace/.toolchain/swift/usr/bin/swiftc',
                 '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc'];
  for (const c of cands) { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; }
  try {
    const r = spawnSync('sh', ['-c', 'command -v swiftc || true'], { encoding: 'utf8' });
    const p = (r.stdout || '').trim();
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

console.log('\n── ① ★ 真跑：标量 token / 空串 / map / 形态证据 ──');
const swiftc = findSwiftc();
if (!swiftc) {
  console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
} else {
  prepareSwiftEnv(swiftc);
  const TMP = fs.mkdtempSync('/tmp/svs-');
  try {
    const main = path.join(TMP, 'main.swift');
    fs.copyFileSync(path.join(ROOT, 'test/station-variable-scalar-test.swift'), main);
    const files = ['QiReaderLite/Core/SourceVariables.swift', 'QiReaderLite/Core/SourceStateMerge.swift',
                   'QiReaderLite/Core/StationVarForm.swift', 'QiReaderLite/Core/EngineLog.swift',
                   'QiReaderLite/Core/LoginKeychain.swift'].map(f => path.join(ROOT, f));
    const bin = path.join(TMP, 'svs');
    const c = spawnSync(swiftc, ['-O', main, ...files, '-o', bin], { encoding: 'utf8' });
    if (c.status !== 0) {
      fail++;
      console.log('  ✗ Swift 编译失败 → ' + String((c.stderr || c.stdout || '')).slice(0, 400));
    } else {
      const r = spawnSync(bin, [], { encoding: 'utf8' });
      const out = (r.stdout || '') + (r.stderr || '');
      const lines = out.split('\n').filter((l) => /^\s+[✓✗]/.test(l));
      for (const l of lines) {
        if (l.indexOf('✓') >= 0) { pass++; console.log(l); } else { fail++; console.log(l); }
      }
      if (!/通过 \d+ \/ 失败 \d+/.test(out)) { fail++; console.log('  ✗ Swift 侧没有汇总行（疑似提前退出）'); }
      if (lines.length === 0) { fail++; console.log('  ✗ Swift 侧一条断言都没有 → ' + out.slice(0, 300)); }
      if (r.status !== 0 && !lines.some((l) => l.indexOf('✗') >= 0)) {
        fail++; console.log('  ✗ Swift 侧退出码非 0 但没有 ✗ 行（可疑）');
      }
    }
  } finally { try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {} }
}

console.log('\n── ② 静态：判空必须看【原串】，不能看「能不能解成 map」──');
const vars = fs.readFileSync(path.join(ROOT, 'QiReaderLite/Core/SourceVariables.swift'), 'utf8');
const fn = /static func mergeStationVariable[\s\S]{0,1600}?\n    \}/.exec(vars);
const fnSrc = fn ? fn[0] : '';
ok(fnSrc.length > 0, '② 能定位到 mergeStationVariable');
// ⚠️ 判「代码里还有没有旧写法」必须**剥掉注释**（修复说明的注释里就写着旧写法 ⇒ 不剥会假红）⭐⭐⭐
const fnCode = fnSrc.split('\n').filter((l) => !l.trim().startsWith('//')).join('\n');
ok(!/decodeStringMap\(value\)\.isEmpty/.test(fnCode),
   '② ⭐ 不再用 decodeStringMap(value).isEmpty 判空（标量 token 会被误判成空）');
ok(/value\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/.test(fnSrc),
   '② ⭐ 改成看原串是否空白');
ok(/setVariable\(value, for: sourceUrl, origin: \.station\)/.test(fnSrc),
   '② 非空 ⇒ 原样整份写（站方独占这一格）');
ok(/setVariable\("", for: sourceUrl, origin: \.station\)/.test(fnSrc),
   '② 空白 ⇒ 真清空（站方 logout 仍生效）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
