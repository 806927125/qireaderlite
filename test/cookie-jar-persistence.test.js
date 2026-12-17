#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：宿主 cookie 罐必须落盘 + 启动回灌**（2026-12-17 · 真机「网页登录重启掉登录」真凶）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/cookie-jar-persistence.test.js
 *
 * ⚠️⚠️⚠️ **真凶回顾**：
 *   起点（qimo）网页登录拿到的 `ywkey`/`ywguid` 是**会话 cookie**（无 expiresDate）⭐⭐⭐
 *   ⇒ `HTTPCookieStorage.shared` 对会话 cookie **只存内存** ⇒ 重启 App 即失 ⭐⭐⭐
 *   ⇒ 本次会话里 `BrowserSheet.syncCookies` 写罐 + `CookieJar.snapshot()` 灌引擎 ⇒ 正常 ⭐⭐⭐
 *   ⇒ 重启后内存罐空 ⇒ snapshot 带不出登录 cookie ⇒ 站方认不出人 ⇒ **掉登录** ⭐⭐⭐
 *   ⇒ 修复 = **每次写罐后整罐序列化落盘（persist）+ 启动时回灌（restore）** ⭐⭐⭐
 *
 * 本门禁钉九件事（每条都能被 test/mutation-cookie-jar-persistence.sh 打红）：
 *   ① AppPaths 有 cookieJarFile（落盘路径）
 *   ② CookieJar.persist 真序列化（PropertyListSerialization + 原子写 + 跳过已过期）
 *   ③ CookieJar.restore 真回灌（读文件 + 重建 HTTPCookie + setCookie + 跳过已过期）
 *   ④ CookieJar.set 写罐后调 persist
 *   ⑤ CookieJar.remove 删罐后调 persist（logout 要把盘上的也清掉）
 *   ⑥ BrowserSheet.syncCookies 写罐后调 CookieJar.persist
 *   ⑦ SourceVariablesSheet.writeFanqieCookie 写罐后调 CookieJar.persist
 *   ⑧ SourceLoginSheet.writeFanqieCookie 写罐后调 CookieJar.persist
 *   ⑨ App.init 启动时调 CookieJar.restore（必须在任何引擎 op 之前）
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const F = {
  hostkit: 'QiReaderLite/Core/HostKit.swift',
  apppaths: 'QiReaderLite/Core/AppPaths.swift',
  browser: 'QiReaderLite/Features/Browser/BrowserSheet.swift',
  varsSheet: 'QiReaderLite/Features/Sources/SourceVariablesSheet.swift',
  loginSheet: 'QiReaderLite/Features/Sources/SourceLoginSheet.swift',
  app: 'QiReaderLite/App/QiReaderLiteApp.swift',
};

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

/**
 * 剥掉 Swift 注释（行注释 + 块注释）；字符串字面量里的 // 保留。
 * ⚠️ 必须认 """ 多行字面量：否则字面量里的 // 会被当成注释起点 ⇒ 漏检。
 */
function stripComments(src) {
  let out = '';
  let i = 0;
  let inLine = false, inBlock = false, inStr = false, quote = '', inRaw = false;
  while (i < src.length) {
    const c = src[i];
    const n = src[i + 1];
    if (inLine) {
      if (c === '\n') { inLine = false; out += c; }
      i++; continue;
    }
    if (inBlock) {
      if (c === '*' && n === '/') { inBlock = false; i += 2; continue; }
      i++; continue;
    }
    if (inRaw) {
      if (c === '"' && n === '"' && src[i + 2] === '"') { inRaw = false; out += '"""'; i += 3; continue; }
      out += c; i++; continue;
    }
    if (inStr) {
      if (c === '\\') { out += c + (n === undefined ? '' : n); i += 2; continue; }
      out += c;
      if (c === quote) inStr = false;
      i++; continue;
    }
    if (c === '"' && n === '"' && src[i + 2] === '"') { inRaw = true; out += '"""'; i += 3; continue; }
    if (c === '/' && n === '/') { inLine = true; i += 2; continue; }
    if (c === '/' && n === '*') { inBlock = true; i += 2; continue; }
    if (c === '"' || c === "'") { inStr = true; quote = c; out += c; i++; continue; }
    out += c; i++;
  }
  return out;
}

function codeOf(rel) {
  return stripComments(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
}

const hostkit = codeOf(F.hostkit);
const apppaths = codeOf(F.apppaths);
const browser = codeOf(F.browser);
const varsSheet = codeOf(F.varsSheet);
const loginSheet = codeOf(F.loginSheet);
const app = codeOf(F.app);

console.log('\n── ① 落盘路径 ──');
ok(/static var cookieJarFile\s*:\s*URL/.test(apppaths), '① AppPaths 有 cookieJarFile: URL');
ok(/cookie_jar\.plist/.test(apppaths), '① 落盘文件名 cookie_jar.plist');

console.log('\n── ② persist 真序列化 ──');
ok(/static func persist\(\)/.test(hostkit), '② CookieJar.persist() 存在');
ok(/PropertyListSerialization\.data\([\s\S]{0,120}?format:\s*\.binary/.test(hostkit),
   '② persist 用 PropertyListSerialization 序列化（binary）');
ok(/\.write\(to:\s*AppPaths\.cookieJarFile,\s*options:\s*\.atomic\)/.test(hostkit),
   '② persist 原子写到 cookieJarFile');
ok(/row\[k\.rawValue\]\s*=\s*v/.test(hostkit), '② persist 把 HTTPCookiePropertyKey 转成 String 键（plist 要求）');

console.log('\n── ③ restore 真回灌 ──');
ok(/static func restore\(\)/.test(hostkit), '③ CookieJar.restore() 存在');
ok(/Data\(contentsOf:\s*AppPaths\.cookieJarFile\)/.test(hostkit), '③ restore 从 cookieJarFile 读');
ok(/HTTPCookiePropertyKey\(rawValue:\s*k\)/.test(hostkit), '③ restore 把 String 键转回 HTTPCookiePropertyKey');
ok(/HTTPCookie\(properties:\s*props\)/.test(hostkit), '③ restore 重建 HTTPCookie');
ok(/HTTPCookieStorage\.shared\.setCookie\(c\)/.test(hostkit), '③ restore 写回内存罐');

console.log('\n── ②③ 过期 cookie 不存也不灌（不许复活死 cookie）──');
const expiredGuards = (hostkit.match(/if let exp = c\.expiresDate, exp <= now \{ continue \}/g) || []).length;
ok(expiredGuards >= 2, '②③ persist 与 restore 各有一处「已过期跳过」', '找到 ' + expiredGuards + ' 处');

console.log('\n── ④⑤ CookieJar 写/删后落盘 ──');
ok(/func set\(_ cookie[\s\S]{0,400}?persist\(\)/.test(hostkit), '④ CookieJar.set 写罐后调 persist');
ok(/func remove\(for[\s\S]{0,800}?persist\(\)/.test(hostkit), '⑤ CookieJar.remove 删罐后调 persist（logout 清盘）');

console.log('\n── ⑥⑦⑧ 各写入点落盘 ──');
ok(/func syncCookies[\s\S]{0,900}?CookieJar\.persist\(\)/.test(browser),
   '⑥ BrowserSheet.syncCookies 写罐后调 CookieJar.persist');
ok(/func writeFanqieCookie[\s\S]{0,500}?CookieJar\.persist\(\)/.test(varsSheet),
   '⑦ SourceVariablesSheet.writeFanqieCookie 写罐后调 CookieJar.persist');
ok(/func writeFanqieCookie[\s\S]{0,500}?CookieJar\.persist\(\)/.test(loginSheet),
   '⑧ SourceLoginSheet.writeFanqieCookie 写罐后调 CookieJar.persist');

console.log('\n── ⑨ 启动回灌 ──');
ok(/CookieJar\.restore\(\)/.test(app), '⑨ App.init 调 CookieJar.restore()');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);