#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：站方线路（sourceHosts）+ 401 鉴权引导 + 自检面板的「假错误」**（2026-11-30）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/source-host-token.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **真机实证（2026-11-30 用户截图）**：
 *   ① 发现页：「「explore」结果不可信：书单 0 本（站方返回 HTTP 401 ⇒ 站方接口问题）」
 *      ⇒ **归因对，但没用** ⇒ 用户不知道该做什么 ⇒ 反复重试也修不好 ⭐⭐⭐
 *   ② 引擎自检：「新引擎跑「sourceHosts」失败：engineFailed("新引擎不支持「sourceHosts」这个操作")」
 *      ⇒ **真 bug**：柴阅没有这个 op ⇒ 宿主还在调老引擎的 op ⭐⭐⭐⭐⭐
 *      ⇒ 而 `try?` 吞掉 ⇒ **线路测速 / 自动挑快线路 / 登录面板选线 三处静默残废** ⭐⭐⭐
 *   ③ 自检面板「⚠️ 22」= 日志里出现「失败/异常/错误/超时/不可用/崩」的条数
 *      ⇒ 「[封面] 请求失败：已取消」**被算成错误** ⇒ 其实「取消」是正常的（视图先走了）⭐⭐⭐
 *      ⇒ 「★ 柴阅无 sourceVars op」是**自责式措辞** ⇒ 看着像故障 ⇒ 误导 ⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉的四件事**：
 *   ① `sourceHosts` op 存在 ⇒ 且**用 `web.evalJS` 取站方线路**（不是硬编码）
 *      ⇒ 且**那段 JS 真跑一遍**：hosts 数组 / host 字符串 / getHosts() / ssh_getHosts() / 取不到 ⇒ 全对 ⭐⭐⭐⭐⭐
 *   ② 401/403 的归因文案必须带**可操作的下一步**（去该源登录面板取 token）⭐⭐⭐
 *   ③ 封面「取消」不再判成「失败」（自检面板的错误计数要干净）⭐⭐⭐
 *   ④ 「★ 柴阅无 sourceVars op」这类**自责式措辞**不许再出现 ⭐⭐⭐
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const probe = require('./source-hosts-probe.test.js');

/** 找 swiftc（沙盒里装在 /workspace/.toolchain/…） */
function findSwiftc() {
  const cands = [];
  const tc = path.join(__dirname, '..', '..', '.toolchain');
  if (fs.existsSync(tc)) {
    for (const e of fs.readdirSync(tc)) {
      if (/swift-6\.[2-9]/.test(e)) cands.push(path.join(tc, e, 'usr', 'bin', 'swiftc'));
    }
  }
  cands.push(path.join(__dirname, '..', '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'));
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
}

const root = path.join(__dirname, '..');
const read = (rel) => {
  const p = path.join(root, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};

// 剥注释（项目纪律：注释里写的东西不算代码）
const stripComments = (src) => src
  .split('\n')
  .map((l) => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  })
  .join('\n');

const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const backendCode = stripComments(backend);
const service = read('QiReaderLite/Core/SourceService.swift');
const serviceCode = stripComments(service);
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
const appCode = stripComments(app);

// ── ① sourceHosts op ───────────────────────────────────────────
console.log('=== ① sourceHosts op（柴阅没有 ⇒ 老引擎的 op 断了）===');
ok(backendCode.length > 0, '① LegadoEngineBackend.swift 在');
ok(/case\s+"sourceHosts"\s*:/.test(backendCode),
   '⭐ backend 的 op 分发里有 "sourceHosts"');
ok(/web\.evalJS\(/.test(backendCode),
   '⭐ 它用 web.evalJS 取线路（⇒ 跑一次 jsLib 就能读到站方的全局量）');
ok(/return\s*\["hosts":/.test(backendCode),
   '⭐ 返回形状是 ["hosts": [...]]（宿主按这个键读）');
// ⭐⭐⭐ 那段 JS **真跑**（从 Swift 源码抽出来 ⇒ 单一真相 ⇒ 不会漂）
const script = probe.extractScript(root);
ok(!!script, '⭐ 能从 Swift 源码抽出 sourceHostsScript');
if (script) {
  const a = probe.runHosts('let hosts = ["uaa010.com", "uameta.ai"];', script);
  ok(Array.isArray(a) && a.length === 2 && a[0] === 'uaa010.com',
     '⭐ JS：顶层数组变量 hosts 能取到', JSON.stringify(a));
  const b = probe.runHosts('function getHosts() { return ["https://v1.x"]; }', script);
  ok(Array.isArray(b) && b.length === 1 && b[0] === 'https://v1.x',
     '⭐ JS：函数 getHosts() 能取到', JSON.stringify(b));
  const c = probe.runHosts('let unrelated = 1;', script);
  ok(Array.isArray(c) && c.length === 0,
     '⭐ JS：取不到时返回空数组（不抛异常 ⇒ 宿主不会整条链炸）', JSON.stringify(c));
}
// ⭐ 三处调用点都还在（说明不是把功能删了，而是把 op 补回来了）
// ⚠️⭐⭐⭐ **2026-12-01**：「登录面板选线路」搬去了【书源详情面板 → 变量设置】
//   ⇒ 调用点现在在 `SourceVariablesSheet.swift`（登录页不再放书源级的东西）⭐⭐⭐
for (const [file, code, needle, name] of [
  ['QiReaderLite/Core/SourceService.swift', serviceCode, 'sourceHosts(source:', '自动挑最快线路'],
  ['QiReaderLite/Features/Sources/SourceVariablesSheet.swift',
   stripComments(read('QiReaderLite/Features/Sources/SourceVariablesSheet.swift')),
   'sourceHosts(source:', '变量面板选线路'],
]) {
  ok(code.includes(needle), `⭐ ${name} 的调用点还在（${file}）`);
}

// ── ② 401/403 的可操作引导（**行为级**）────────────────────────────
console.log('\n=== ② 401/403 的归因必须带「下一步做什么」（行为级：真跑判定）===');
ok(/ExploreDiagnostics\.reason\(/.test(serviceCode),
   '⭐ 宿主归因走 ExploreDiagnostics.reason（判定在纯逻辑文件里 ⇒ 门禁能真跑）');
ok(fs.existsSync(path.join(root, 'QiReaderLite', 'Core', 'ExploreDiagnostics.swift')),
   '⭐ ExploreDiagnostics.swift 在（纯 Foundation ⇒ Linux 可编）');
// ⭐⭐⭐⭐⭐ **真跑**：编 `ExploreDiagnostics.swift` + 探针 ⇒ 验判定本身（不是文本）⭐⭐⭐⭐⭐
const swiftc = findSwiftc();
if (!swiftc) {
  console.log('  ⏭ 跳过行为级验证：没找到 swiftc');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'exp-diag-'));
  const wl = path.join(path.dirname(path.dirname(swiftc)), 'lib', 'swift', 'linux');
  const env = Object.assign({}, process.env);
  if (fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');
  fs.writeFileSync(path.join(tmp, 'ExploreDiagnostics.swift'),
    fs.readFileSync(path.join(root, 'QiReaderLite', 'Core', 'ExploreDiagnostics.swift'), 'utf8'), 'utf8');
  fs.writeFileSync(path.join(tmp, 'main.swift'),
    fs.readFileSync(path.join(root, 'test', 'explore-diagnostics-probe.swift'), 'utf8'), 'utf8');
  const exe = path.join(tmp, 'probe');
  const c = spawnSync(swiftc, ['-swift-version', '5', 'ExploreDiagnostics.swift', 'main.swift', '-o', exe],
    { encoding: 'utf8', env, cwd: tmp });
  if (c.status !== 0) {
    ok(false, '⭐ 归因判定 + 探针编译通过', (c.stdout || '') + (c.stderr || ''));
  } else {
    const r = spawnSync(exe, [], { encoding: 'utf8', env, cwd: tmp });
    const bad = (r.stdout || '').split('\n').filter(l => l.startsWith('BAD'));
    const good = (r.stdout || '').split('\n').filter(l => l.startsWith('OK'));
    ok(bad.length === 0,
       `⭐ 归因判定行为验证全过（${good.length} 项）—— 401/403 带可操作引导 / 其它状态码不给误导引导`,
       bad.join(' | '));
    for (const b of bad) console.log(`     ${b}`);
  }
}

// ── ③ 封面「取消」不再判成失败 ─────────────────────────────────
console.log('\n=== ③ 自检面板的错误计数要干净（取消≠失败）===');
// ⭐⭐⭐ 2026-12-21（图片引擎 ①）：取消判定搬进 Core/ImageEngine.swift ⇒ 两边都看 ⭐⭐⭐
const engineCode = read('QiReaderLite/Core/ImageEngine.swift');
ok(/NSURLErrorCancelled/.test(appCode) || /NSURLErrorCancelled/.test(engineCode),
   '⭐ 封面请求区分了「已取消」');
ok(/\[封面\] 请求已取消/.test(appCode),
   '⭐ 取消时打的是「请求已取消」（不含「失败」⇒ 不进错误计数）');
ok(/\[封面\] 请求失败/.test(appCode),
   '⭐ 真失败仍然照报「请求失败」（没把真错误一起吞掉）');

// ── ④⑤ 当前线路：读【站方变量】（柴阅口径）────────────────────────
console.log('\n=== ④⑤ 当前线路：柴阅口径（站方变量优先）===');
const sv = read('QiReaderLite/Core/SourceVariables.swift');
ok(/static func currentLine\(for sourceUrl: String\) -> String/.test(sv),
   '⭐ SourceVariables 有 currentLine（当前线路的单一入口）');
const currentLineBody = (sv.match(/static func currentLine\(for sourceUrl: String\) -> String \{[\s\S]*?\n    \}/) || [''])[0];
const stationFirst = currentLineBody.indexOf('stationVarObject');
const varsSecond = currentLineBody.indexOf('varsMap');
ok(stationFirst >= 0 && varsSecond > stationFirst,
   '⭐ currentLine **先读站方变量、后读书源变量**（= 柴阅 `WolfCenter.base` 的口径 ⇒ 读的是站方自己写的那份）',
   `站方变量位置=${stationFirst} 书源变量位置=${varsSecond}`);
ok(/SourceVariables\.currentLine\(for: url\)/.test(serviceCode),
   '⭐ 自动挑线路那条链用的是 currentLine（不再自己解析变量）');

// ── ④ 自责式措辞不许再出现 ─────────────────────────────────────
console.log('\n=== ④ 自责式措辞清理（看着像故障 ⇒ 误导用户）===');
ok(!/柴阅无 sourceVars op/.test(serviceCode),
   '⭐ 「★ 柴阅无 sourceVars op」这类自责式措辞没了');
ok(!/★\s*柴阅无/.test(serviceCode) && !/★\s*柴阅无/.test(stripComments(service)),
   '⭐ 自责式措辞（★ 柴阅无…）不再出现');

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
