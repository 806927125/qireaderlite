#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录态检测的【整条链】不许再断**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-status-probe.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **2026-12-05 实锤的真 bug**（用户问「登录状态检测是不是过时了」）：
 *   · 引擎侧（`LegadoEngineBackend.loginProbe`）返回的是 `ok` / `msgs` / `error`
 *   · 而消费端（`SourceService.probeLogin`）读的是 `baseUrl` / `messages` / `stationCheck`
 *   ⇒ **三个键一个都读不到** ⇒ 面板永远「不确定（拿不到服务器地址）」⭐⭐⭐⭐⭐
 *   · 站方**只用 `java.toast` 报登录结果** ⇒ 原文从来没被收回来 ⇒ 判定没依据
 *   · `/user_api` 是 🍅大灰狼系的私有接口 ⇒ 别的源打过去 404 ⇒ 以前报成「服务器异常」
 *   · 站方 token 走 **loginHeader 槽** ⇒ 独立验证没带 ⇒ 假「未登录」
 *
 * **本门禁钉五件事**：
 *   ① 消费端读的键 = 引擎真的返回的键（`msgs` / `ok` / `error`）
 *   ② 站方原文（toast）被收回来：收集器 + 跑之前清 / 跑之后取
 *   ③ 服务器地址有兜底（站方变量 → 书源变量 → header）
 *   ④ 404/405 ⇒ notApplicable（不谎报「未登录」/「服务器异常」）
 *   ⑤ 拿不到服务器地址 ⇒ 结论退回站方自检（面板不再永远「不确定」）
 *   ⇒ **变异对照**：每条改坏必须红
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const service = read('QiReaderLite/Core/SourceService.swift');
const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const runtime = read('QiReaderLite/Core/ChaiyueRuntime.swift');
const status = read('QiReaderLite/Core/LoginStatus.swift');
const compat = read('QiReaderLite/Core/LegadoCompat.swift');

console.log('\n── ① 消费端读的键 = 引擎真返回的键 ──');
{
  ok(/dict\[.msgs.\] as\? \[String\]/.test(service),
     '① probeLogin 读 msgs（站方原文）');
  ok(/dict\[.ok.\] as\? Bool/.test(service),
     '① probeLogin 读 ok（站方自检跑没跑成）');
  ok(/dict\[.error.\] as\? String/.test(service),
     '① probeLogin 读 error（失败原因）');
  // ⚠️ **不许再只读旧键**（那三个键引擎根本不返回 ⇒ 读了个寂寞）
  const probeBody = (service.match(/func probeLogin[\s\S]{0,2600}?\n    \}/) || [''])[0];
  ok(probeBody.length > 0, '① 能定位到 probeLogin');
  ok(!/baseUrl: \(dict\[.baseUrl.\] as\? String\) \?\? ""/.test(probeBody),
     '① ⭐ 不再只读 baseUrl（引擎不返回它 ⇒ 恒空 ⇒ 面板永远「不确定」）');
  ok(!/messages: \(dict\[.messages.\] as\? \[String\]\) \?\? \[\]/.test(probeBody),
     '① ⭐ 不再只读 messages（引擎返回的是 msgs）');
  // ⚠️ 2026-12-12：`login` 也改成读 msgs 了 ⇒ 这里要**全部替换**才算真的「改回去」
  //   （String.replace 只换第一处 ⇒ 另一处还在 ⇒ 断言会误判成「没抓住」）⭐⭐⭐
  const m1 = service.split('dict["msgs"] as? [String]').join('dict["messages"] as? [String]');
  ok(!/dict\[.msgs.\] as\? \[String\]/.test(m1), '① 变异：键名改回 messages ⇒ 会被上面那条抓住');
}

console.log('\n── ② 站方原文（toast）要收回来 ──');
{
  ok(/enum ToastCollector/.test(compat) && /static func append/.test(compat) && /static func drain/.test(compat),
     '② 有 ToastCollector（收 / 取 / 清空）');
  ok(/ToastCollector\.append\(message\)/.test(runtime),
     '② ⭐ onToast 顺手收集（站方只用 java.toast 报登录结果）');
  ok((backend.match(/ToastCollector\.drain\(\)/g) || []).length >= 3,
     '② ⭐ loginProbe：跑之前清一次、跑完（成功/失败）各取一次',
     `只有 ${(backend.match(/ToastCollector\.drain\(\)/g) || []).length} 处`);
  ok(/let msgs = ToastCollector\.drain\(\)/.test(backend) && /"msgs": msgs/.test(backend),
     '② ⭐ 站方原文真的放进 msgs 带回来');
  const m2 = runtime.replace('ToastCollector.append(message)', '/* 变异：不收 */');
  ok(!/ToastCollector\.append\(message\)/.test(m2), '② 变异：摘掉收集 ⇒ 会被上面那条抓住');
}

console.log('\n── ③ 服务器地址有兜底 ──');
{
  ok(/static func stationBaseURL\(for source: BookSource\) -> String/.test(service),
     '③ ⭐ 有 stationBaseURL（站方变量 → 书源变量 → header）');
  const fn = (service.match(/static func stationBaseURL[\s\S]{0,2000}?\n    \}/) || [''])[0];
  ok(/SourceVariables\.variable\(for:/.test(fn) && /varsMap\(for:/.test(fn) && /HeaderCodec\.decode/.test(fn),
     '③ 三处兜底都在（站方变量 / 书源变量 / header 的 Referer）');
  ok(/Self\.stationBaseURL\(for: source\)/.test(service),
     '③ ⭐ probeLogin 真的用它（不然还是恒空）');
}

console.log('\n── ④ 404/405 ⇒ 不适用（不许谎报）──');
{
  ok(/case notApplicable\(String\)/.test(compat),
     '④ ProbeResult 有 notApplicable');
  ok(/code == 404 \|\| code == 405/.test(compat),
     '④ ⭐ classify 认 404 / 405（/user_api 是大灰狼系的私有接口）');
  ok(/case \.notApplicable\(let msg\)/.test(status),
     '④ ⭐ 面板认这个分支（跳过独立验证，不报「未登录」）');
  ok(/SourceVariables\.loginHeader\(for: source\.bookSourceUrl\)/.test(status),
     '④ ⭐ 独立验证带站方 loginHeader（不然服务器不认 ⇒ 假「未登录」）');
  // ⭐⭐⭐ 2026-12-11：探针的注入规则必须与**引擎**一致（否则「自检说 OK、真机 403」）⭐⭐⭐
  //   以前探针自己解析（只认「名称: 值」行）⇒ 与引擎（只认 JSON 头表）**不是同一套头** ⭐⭐⭐
  ok(/LoginHeaderShape\.headerMap\(lh\)/.test(status),
     '④ ⭐⭐⭐ 探针用与引擎同一套注入规则（LoginHeaderShape.headerMap）');
  ok(!/LegadoCompat\.parseLoginHeader\(lh\)/.test(status),
     '④ ⭐⭐⭐ 探针不许再自己解析（那会与引擎算出不同的头 ⇒ 假「已登录」）');
}

console.log('\n── ⑤ 拿不到服务器地址 ⇒ 结论退回站方自检 ──');
{
  ok(/依据：站方自检/.test(status),
     '⑤ ⭐ 面板不再永远「不确定」⇒ 退回站方自检的结论');
  ok(/stationText\.contains\("登录成功"\)/.test(status),
     '⑤ ⭐ 认站方最常见的说法（java.toast("登录成功")）');
  // ⚠️ 必须 replaceAll（结论里有两个分支都写了「依据：站方自检」）
  const m3 = status.split('依据：站方自检').join('不确定（拿不到服务器地址）');
  ok(!/依据：站方自检/.test(m3), '⑤ 变异：结论改回「不确定」⇒ 会被上面那条抓住');
}

console.log('\n── ⑥ ★ 真跑：收集器 / classify / loginHeader 的真值表 ──');
{
  const cands = ['/tmp/swift/usr/bin/swiftc', '/workspace/.toolchain/swift/usr/bin/swiftc',
                 '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc'];
  const swiftc = cands.find(c => fs.existsSync(c)) || '';
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    const libDir = path.join(path.dirname(path.dirname(swiftc)), 'usr/lib/swift/linux');
    if (fs.existsSync(libDir)) process.env.LD_LIBRARY_PATH = libDir + ':' + (process.env.LD_LIBRARY_PATH || '');
    const TMP = fs.mkdtempSync('/tmp/lsp-');
    try {
      const main = path.join(TMP, 'main.swift');
      fs.copyFileSync(path.join(ROOT, 'test/login-status-probe-test.swift'), main);
      const bin = path.join(TMP, 'lsp');
      const out = execFileSync(swiftc, ['-O', main, path.join(ROOT, 'QiReaderLite/Core/LegadoCompat.swift'), '-o', bin],
                               { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
      const res = execFileSync(bin, [], { encoding: 'utf8' });
      ok(/LOGINPROBE OK/.test(res), '⑥ ★ 真跑：11 格真值表全对');
      if (!/LOGINPROBE OK/.test(res)) console.log(res.split('\n').filter(x => x.includes('✗')).join('\n'));
    } catch (e) {
      ok(false, '⑥ ★ 真跑：真值表', String((e.stdout || '') + (e.message || e)).slice(0, 300));
    } finally {
      try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
    }
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
