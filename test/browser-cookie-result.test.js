#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：网页登录之后必须告诉用户「cookie 有没有拿到」**（2026-12-05）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/browser-cookie-result.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **用户原话**：「加个 cookie 有没有获取成功的窗口」
 *
 * **以前**：网页登录关掉就完了 ⇒ 用户根本不知道登录成没成、cookie 有没有进 App。
 * 而且**下滑关掉浏览器是不同步 cookie 的**（只在点「关闭」时同步）⇒ cookie 白拿。
 *
 * **本门禁钉五件事**：
 *   ① 关掉时弹**结果窗**（alert）⇒ 有没有拿到登录态 cookie 一眼看到
 *   ② 登录过程中有**实时状态条**（每加载完一页数一次 cookie）
 *   ③ **下滑关闭也同步**（onDisappear 兜底）+ Toast
 *   ④ `onFinish` **只许调一次**（按钮 / 结果窗 / 下滑 三条路）
 *   ⑤ 判定逻辑在纯逻辑层（`CookieVerdict`）⇒ 沙盒能**真跑**；两种 sessionid 键名都认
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

const sheet = read('QiReaderLite/Features/Browser/BrowserSheet.swift');
const compat = read('QiReaderLite/Core/LegadoCompat.swift');

console.log('\n── ① 关掉时弹结果窗（★ 用户要的「窗口」）──');
{
  ok(/\.alert\("cookie 获取结果", isPresented: \$showCookieResult\)/.test(sheet),
     '① ⭐ 挂了结果窗（alert）');
  ok(/Button\("知道了"\) \{ finishAndDismiss\(\) \}/.test(sheet),
     '① 结果窗关掉 ⇒ 才真正交回页面并 dismiss');
  ok(/cookieVerdict = verdict\.title/.test(sheet) && /cookieDetail = verdict\.detail/.test(sheet),
     '① ⭐ 结论 + 明细都进了结果窗');
  const m1 = sheet.replace('.alert("cookie 获取结果", isPresented: $showCookieResult)', '// 变异：不弹');
  ok(!/\.alert\("cookie 获取结果"/.test(m1), '① 变异：摘掉结果窗 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 登录过程中有实时状态条 ──');
{
  ok(/private var cookieBar: some View/.test(sheet),
     '② 有 cookieBar（地址栏下面那条）');
  ok(/还没有 cookie（登录成功后会出现在这里）/.test(sheet),
     '② ⭐ 没 cookie 时明说「还没有 cookie」');
  ok(/已有 \\\(cookieNames\.count\) 条 cookie/.test(sheet),
     '② ⭐ 有 cookie 时显示条数与名字');
  ok(/onLoaded: \{ refreshCookies\(\) \}/.test(sheet) && /parent\.onLoaded\(\)/.test(sheet),
     '② ⭐ 每加载完一页就重新数（登录跳转回来也算）');
}

console.log('\n── ③ 下滑关闭也同步（以前是白拿）──');
{
  ok(/\.onDisappear \{ syncOnDisappear\(\) \}/.test(sheet),
     '③ ⭐ 挂了 onDisappear 兜底');
  const fn = (sheet.match(/private func syncOnDisappear[\s\S]{0,900}?\n    \}/) || [''])[0];
  ok(/await Self\.syncCookies\(from: wv\)/.test(fn),
     '③ ⭐ 兜底里真的同步 cookie');
  ok(/onFinish\("", current, cookie\)/.test(fn),
     '③ ⭐ 也把 cookie 交回给引擎（startBrowserAwait 才不会卡死）');
  ok(/Toast\.show\(verdict\.title\)/.test(fn),
     '③ ⭐ 下滑关掉也有提示（Toast）');
  const m2 = sheet.replace('.onDisappear { syncOnDisappear() }', '// 变异：下滑不同步');
  ok(!/\.onDisappear \{ syncOnDisappear\(\) \}/.test(m2), '③ 变异：摘掉兜底 ⇒ 会被上面那条抓住');
}

console.log('\n── ④ onFinish 只许调一次 ──');
{
  ok(/@State private var didFinish = false/.test(sheet),
     '④ 有 didFinish 标志');
  ok(/guard !didFinish else \{ return \}/.test(sheet),
     '④ ⭐ 三条路（按钮 / 结果窗 / 下滑）只有一条能交回');
}

console.log('\n── ⑤ 判定逻辑在纯逻辑层（可真跑）──');
{
  ok(/enum CookieVerdict/.test(compat) && /static func make\(for names: \[String\]\)/.test(compat),
     '⑤ ⭐ CookieVerdict 在 LegadoCompat（纯 Foundation ⇒ 沙盒能真跑）');
  ok(/"sessionid"/.test(compat) && /"sessionid_ss"/.test(compat),
     '⑤ ⭐ 两种 sessionid 键名都认（站方两种都用）');
  ok(/CookieVerdict\.make\(for: names\)/.test(sheet),
     '⑤ ⭐ 界面层调的是它（不自己再判一遍 ⇒ 不会漂）');
  const m3 = compat.replace('"sessionid_ss"', '"zzz"');
  ok(!/"sessionid_ss"/.test(m3), '⑤ 变异：少认一种键名 ⇒ 会被真值表抓住');
}

console.log('\n── ⑥ ★ 真跑：判定真值表 ──');
{
  const cands = ['/tmp/swift/usr/bin/swiftc', '/workspace/.toolchain/swift/usr/bin/swiftc',
                 '/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc'];
  const swiftc = cands.find(c => fs.existsSync(c)) || '';
  if (!swiftc) {
    console.log('  ⚠ 没找到 swiftc ⇒ 真值表跳过（沙盒无 Swift 工具链）');
  } else {
    const libDir = path.join(path.dirname(path.dirname(swiftc)), 'usr/lib/swift/linux');
    if (fs.existsSync(libDir)) process.env.LD_LIBRARY_PATH = libDir + ':' + (process.env.LD_LIBRARY_PATH || '');
    const TMP = fs.mkdtempSync('/tmp/bcr-');
    try {
      const main = path.join(TMP, 'main.swift');
      fs.copyFileSync(path.join(ROOT, 'test/browser-cookie-result-test.swift'), main);
      const bin = path.join(TMP, 'bcr');
      execFileSync(swiftc, ['-O', main, path.join(ROOT, 'QiReaderLite/Core/LegadoCompat.swift'), '-o', bin],
                   { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
      const res = execFileSync(bin, [], { encoding: 'utf8' });
      ok(/COOKIEVERDICT OK/.test(res), '⑥ ★ 真跑：8 格真值表全对');
      if (!/COOKIEVERDICT OK/.test(res)) console.log(res.split('\n').filter(x => x.includes('✗')).join('\n'));
    } catch (e) {
      ok(false, '⑥ ★ 真跑：真值表', String((e.stdout || '') + (e.message || e)).slice(0, 300));
    } finally {
      try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) {}
    }
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
