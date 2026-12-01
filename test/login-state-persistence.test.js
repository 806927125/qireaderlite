#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **门禁：登录态【不会被并发的 op 吃掉】**（2026-12-01）⭐⭐⭐⭐⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-state-persistence.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户真机现象**：
 *   「我发现有些书源登录是有了，但是是概率性的，第二次点进去又变回原样了」⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **根因（三段，每段都静默）**：
 *   ① 柴阅的 `SourceState.loginInfo` / `.variable` 的 setter **无条件把整份写穿 store**
 *      （`RuleSession.swift`：`cache.put("userInfo_…")` / `cache.put("sourceVariable_…")`）⭐⭐⭐
 *   ② 而登录页打开时**同时**在跑好几个 op（取行 / 挑最快线路 / 用户点的站方按钮 / 检测）⭐⭐⭐
 *   ③ **先开始的 op 后结束** ⇒ 它写穿的是**它开始时读到的旧快照** ⇒ **盖掉新值** ⭐⭐⭐
 *   ⇒ ⇒ **表现正好是「概率性」**（看谁最后写）⭐⭐⭐⭐⭐
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁钉的三件事**：
 *   ① **行为级**：合并逻辑**真编真跑**（Linux swiftc）⇒ 证明「旧快照吃不掉新登录态」
 *      +「站方 logout 仍生效」⭐⭐⭐
 *   ② **接线**：宿主写穿**必须走合并**（不是整份覆盖）⭐⭐⭐
 *   ③ **变异对照**：把合并改回覆盖 ⇒ 门禁必须红 ⭐⭐⭐
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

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

const MERGE_REL = 'QiReaderLite/Core/SourceStateMerge.swift';
const VARS_REL = 'QiReaderLite/Core/SourceVariables.swift';
const RUNTIME_REL = 'QiReaderLite/Core/ChaiyueRuntime.swift';

// ── ① 接线：写穿必须走合并 ─────────────────────────────────────────
console.log('=== ① 接线：宿主写穿必须【按键级合并】（不是整份覆盖）===');
const runtime = read(RUNTIME_REL);
const vars = read(VARS_REL);
ok(runtime.length > 0, `① ${RUNTIME_REL} 在`);
ok(/case \.loginInfo\(let sourceKey\):[\s\S]{0,400}mergeLoginInfoJSON/.test(runtime),
   '⭐⭐⭐⭐⭐ 写穿【登录信息】走 `mergeLoginInfoJSON`（★ 整份覆盖 = 并发旧快照会吃掉登录态）');
ok(/case \.stationVariable\(let sourceKey\):[\s\S]{0,400}mergeStationVariable/.test(runtime),
   '⭐⭐⭐⭐⭐ 写穿【站方变量】走 `mergeStationVariable`');
ok(!/case \.loginInfo\(let sourceKey\):[\s\S]{0,200}setLoginInfoJSON/.test(runtime),
   '⭐⭐⭐⭐⭐ 登录信息**不再**整份覆盖（★ 那是概率性丢失的直接原因）');
ok(!/case \.stationVariable\(let sourceKey\):[\s\S]{0,200}setVariable\(/.test(runtime),
   '⭐⭐⭐⭐⭐ 站方变量**不再**整份覆盖');
ok(vars.length > 0, `① ${VARS_REL} 在`);
ok(/SourceStateMerge\.mergeLoginInfo/.test(vars), '⭐ `SourceVariables` 委托纯逻辑层（⇒ 可真跑）');
ok(/SourceStateMerge\.mergeStationVariable/.test(vars), '⭐ `SourceVariables` 委托纯逻辑层（站方变量）');
ok(read(MERGE_REL).length > 0, `① ${MERGE_REL} 在`);

// ── ② 行为级：合并逻辑真编真跑 ─────────────────────────────────────
console.log('\n=== ② 行为级：合并逻辑（Linux 编 Swift 真跑）===');
const findSwiftc = () => {
  const cands = [];
  const tc = path.join(root, '..', '.toolchain');
  try {
    for (const e of fs.readdirSync(tc)) {
      if (/swift-6\.[2-9]/.test(e)) cands.push(path.join(tc, e, 'usr', 'bin', 'swiftc'));
    }
  } catch (e) { /* ignore */ }
  cands.push(path.join(root, '..', '.toolchain', 'swift', 'usr', 'bin', 'swiftc'));
  const which = spawnSync('bash', ['-lc', 'command -v swiftc || true'], { encoding: 'utf8' });
  if (which.stdout && which.stdout.trim()) cands.push(which.stdout.trim());
  for (const c of cands) {
    try { if (fs.existsSync(c) && fs.statSync(c).isFile()) return c; } catch (e) { /* ignore */ }
  }
  return null;
};
const swiftc = findSwiftc();
const probeSrc = read('test/source-state-merge-probe.swift');
const mergeSrc = read(MERGE_REL);
if (!swiftc) {
  ok(false, '② 找得到 swiftc（★ 没有 ⇒ 这条门禁验不到行为）');
} else if (!probeSrc.trim() || !mergeSrc.trim()) {
  ok(false, '② 合并逻辑 / 行为探针 在');
} else {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'state-merge-'));
  const wl = path.join(path.dirname(path.dirname(swiftc)), 'lib', 'swift', 'linux');
  const env = Object.assign({}, process.env);
  if (fs.existsSync(wl)) env.LD_LIBRARY_PATH = wl + ':' + (env.LD_LIBRARY_PATH || '');
  fs.writeFileSync(path.join(tmp, 'main.swift'), probeSrc, 'utf8');
  fs.writeFileSync(path.join(tmp, 'SourceStateMerge.swift'), mergeSrc, 'utf8');
  const exe = path.join(tmp, 'probe');
  const c = spawnSync(swiftc, ['-swift-version', '5', 'main.swift', 'SourceStateMerge.swift', '-o', exe],
    { encoding: 'utf8', env, cwd: tmp });
  if (c.status !== 0) {
    ok(false, '② 合并逻辑 + 探针编译通过', (c.stdout || '') + (c.stderr || ''));
  } else {
    const r = spawnSync(exe, [], { encoding: 'utf8', env, cwd: tmp });
    const out = r.stdout || '';
    const bad = out.split('\n').filter(l => l.startsWith('BAD'));
    const good = out.split('\n').filter(l => l.startsWith('OK'));
    ok(r.status === 0 && bad.length === 0,
       `⭐ 合并行为验证全过（${good.length} 项）—— 旧快照吃不掉新登录态 / logout 仍生效 / 新键被采纳`,
       bad.join(' | '));
    for (const b of bad) console.log(`     ${b}`);
  }
}

// ── ③ ⭐⭐⭐⭐⭐ **超长不许清空（★ 清空 = 把令牌/口令一起弄没）**（2026-12-01 真机实证）⭐⭐⭐⭐⭐
console.log('\n=== ③ 超长只拒收，原值保留（★ 绝不清空）===');
const varsTxt = read('QiReaderLite/Core/SourceVariables.swift');
ok(!/UserDefaults\.standard\.set\("", forKey: varsPrefix/.test(varsTxt),
   '⭐⭐⭐⭐⭐ 书源变量超长时**不清空**（★ 以前清空 ⇒ 令牌/口令全没 ⇒「重启就没了」）');
ok(!/UserDefaults\.standard\.set\("", forKey: variablePrefix/.test(varsTxt),
   '⭐⭐⭐⭐⭐ 站方变量超长时**不清空**');
ok(/varsWriteAcceptable/.test(varsTxt), '⭐ 写入前先判长度（纯逻辑层）');
// ⚠️ **要剥注释**（★ 否则注释里写的 `setVars("", …)` 也会被匹配上 ⇒ 假红）⭐⭐⭐
const loginTxt = read('QiReaderLite/Features/Sources/SourceLoginSheet.swift')
  .split('\n').map(l => {
    const t = l.trim();
    if (t.startsWith('//')) return '';
    const i = l.indexOf('//');
    return i >= 0 ? l.slice(0, i) : l;
  }).join('\n');
ok(!/setVars\(""/.test(loginTxt),
   '⭐⭐⭐⭐⭐ 登录页**不再**因为「变量超长」就清空变量（★ 那是「重启就没了」的第二半）');
ok(/varsTooLong/.test(loginTxt), '⭐ 仍然提示用户（★ 只提示，不清空）');
// ⭐⭐⭐ 单项写入要【原子】（读-改-写加锁）⇒ 并发写不互相覆盖 ⭐⭐⭐
ok(/varsLock\.lock\(\)/.test(varsTxt),
   '⭐⭐⭐⭐⭐ 书源变量单项写入加锁（★ 读-改-写原子化 ⇒ 并发不丢键 ⇒ 不再「概率性」）');

// ── ④ ⭐⭐⭐⭐⭐ **变异脚本的备份名单必须覆盖所有被改文件**（2026-12-01 实锤踩坑两次）⭐⭐⭐⭐⭐
//   ⇒ 漏一个 ⇒ 变异跑完**没还原** ⇒ 工作区被改坏 ⇒ 后面全乱（基线直接红）⭐⭐⭐
console.log('\n=== ④ 变异脚本的备份名单（★ 漏文件 ⇒ 变异后没还原）===');
const mutSrc = read('test/mutation-login-state-persistence.sh');
for (const f of ['QiReaderLite/Core/SourceVariables.swift', 'QiReaderLite/Core/ChaiyueRuntime.swift']) {
  const base = f.split('/').pop();
  ok(mutSrc.includes(base), `⭐⭐⭐⭐⭐ 变异脚本的备份名单里有 ${base}（★ 漏了 ⇒ 变异后没还原）`);
}

// ── ⑤ ⭐⭐⭐⭐⭐⭐ **变量合并不许【按字符串截断】**（★ 概率性丢失的真正来源）⭐⭐⭐⭐⭐⭐
//   ⇒ 旧实现：「用户变量 + 默认表」合并后 `String(merged.prefix(8000))`
//     ⇒ **JSON 对象的键顺序不稳定** ⇒ 每次重建切掉的键不同 ⇒ ⇒ 令牌时有时无 ⭐⭐⭐⭐⭐
console.log('\n=== ⑤ 变量合并先保用户变量（★ 概率性丢失的真正来源）===');
ok(/mergeVarsPreservingUser/.test(varsTxt),
   '⭐⭐⭐⭐⭐ 变量合并走「先保用户变量」的纯逻辑（★ 不再按字符串截断）');
ok(!/String\(merged\.prefix\(Self\.maxVarsLength\)\)/.test(varsTxt),
   '⭐⭐⭐⭐⭐ 不再「合并后按字符串截断前 8K」（★ 那会随机切掉令牌 ⇒ 概率性丢失）');

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
