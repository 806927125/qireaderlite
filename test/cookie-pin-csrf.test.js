#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：站方显式写的 cookie 键必须「钉住」**（2026-12-17 · 真机「发现页内容不可空」真凶）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **真凶回顾**：
 *   qimo 发现页 JS `cookie.setCookie("https://m.qidian.com","_csrfToken=8")` 与榜单 URL 的
 *   `_csrfToken=8` 必须成对（站方校验 cookie 与 query 一致，实测不一致回 {"code":1,"msg":"失败"}）
 *   ⇒ 登录浏览器把起点真实随机 `_csrfToken`（域 .qidian.com）写进宿主罐 ⇒ 902 落盘回灌后
 *   ⇒ 每个 op 开头 cookieSnapshot 注入（replaceCookie 合并）把 8 覆盖成随机真值
 *   ⇒ 书单空 ⇒ 详情页兜底 init "$.Data" 取不到 ⇒ setContent(nil) ⇒ 「内容不可空」⇒ 发现页全挂
 *   ⇒ 修复 = CookieStore 钉住表：站方 JS 显式写过的键，后台合并不许覆盖
 *
 * 本门禁钉六件事（每条都能被 test/mutation-cookie-pin-csrf.sh 打红）：
 *   ① setCookie（站方整罐写）必须同时写钉住表
 *   ② replaceCookie（后台合并）必须让钉住值**最后**覆盖（顺序不许反）
 *   ③ replaceCookie 不许内部转调 setCookie（否则后台写会误钉住）
 *   ④ JS cookie.replaceCookie 走 replaceCookieBySource（显式写 ⇒ 更新钉住表）
 *   ⑤ removeCookie 必须连钉住表一起清（退出登录要能清干净）
 *   ⑥ exploreKinds 缓存 stamp 带版本盐（升级后强制重跑一次发现页 JS 修复被污染的罐）
 *   ⑦ 宿主快照注入必须还在（番茄 sessionid 主路径，不许靠删注入来"修"）
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const F = {
  store: 'LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift',
  js: 'LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift',
  webbook: 'LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift',
  backend: 'QiReaderLite/Core/LegadoEngineBackend.swift',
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

const store = codeOf(F.store);
const js = codeOf(F.js);
const webbook = codeOf(F.webbook);
const backend = codeOf(F.backend);

/** 取某个函数体（到下一个 func/结尾为止的粗略窗口，够钉正则） */
function body(src, name) {
  const m = src.match(new RegExp('func\\s+' + name + '\\b[\\s\\S]*?\\{([\\s\\S]*?)\\n    \\}'));
  return m ? m[1] : '';
}

console.log('\n── ① setCookie：站方整罐写必须同时写钉住表 ──');
ok(/pinnedPrefix\s*=\s*"cookiePinned_"/.test(store),
   '① 钉住表键前缀 cookiePinned_ 还在（与 cookie 罐同库持久化）');
const setBody = body(store, 'setCookie');
ok(/store\.set\([\s\S]{0,120}?forKey:\s*domainKey\(url\)\)/.test(setBody),
   '① setCookie 仍写 cookie 罐');
ok(/store\.set\([\s\S]{0,120}?forKey:\s*pinnedKey\(url\)\)/.test(setBody),
   '① ⭐ setCookie 同时写钉住表（站方显式写的键从此钉住）');

console.log('\n── ② replaceCookie：后台合并，钉住值最后覆盖 ──');
const repBody = body(store, 'replaceCookie');
ok(/pinnedKey\(url\)/.test(repBody),
   '② ⭐ replaceCookie 读钉住表');
ok(/Self\.merge\(\s*merged\s*,\s*Self\.cookieToMap\(pinned\)\s*\)/.test(repBody),
   '② ⭐ 钉住值作为 override 最后合并（顺序不许反：merged 在前、pinned 在后）');
ok(!/\bsetCookie\(/.test(repBody),
   '② ⭐ replaceCookie 不许内部转调 setCookie（后台写不许误钉住）');
ok(/store\.set\(Self\.mapToCookie\(merged\),\s*forKey:\s*domainKey\(url\)\)/.test(repBody),
   '② replaceCookie 直接落罐（不经过钉住入口）');

console.log('\n── ③ replaceCookieBySource：显式写要更新钉住表 ──');
const bySrc = body(store, 'replaceCookieBySource');
ok(/replaceCookie\(url:\s*url,\s*cookie:\s*cookie\)/.test(bySrc),
   '③ replaceCookieBySource 先走合并');
ok(/Self\.merge\(\s*Self\.cookieToMap\(pinned\)\s*,\s*Self\.cookieToMap\(cookie\)\s*\)/.test(bySrc),
   '③ ⭐ 显式写的键覆盖进钉住表（pinned 在前、cookie 在后）');
ok(/store\.set\(Self\.mapToCookie\(merged\),\s*forKey:\s*pinnedKey\(url\)\)/.test(bySrc),
   '③ 钉住表落库');

console.log('\n── ④ JS 桥：setCookie/replaceCookie 都走站方显式写入口 ──');
ok(/func\s+setCookie\(_\s*url:\s*String,\s*_\s*cookie:\s*JSValue\)\s*\{\s*store\.setCookie\(/.test(js),
   '④ JS cookie.setCookie → store.setCookie');
ok(/func\s+replaceCookie\(_\s*url:\s*String,\s*_\s*cookie:\s*JSValue\)\s*\{\s*store\.replaceCookieBySource\(/.test(js),
   '④ ⭐ JS cookie.replaceCookie → store.replaceCookieBySource（不许退回普通合并）');

console.log('\n── ⑤ removeCookie：连钉住表一起清 ──');
const rmBody = body(store, 'removeCookie');
ok(/forKey:\s*pinnedKey\(url\)/.test(rmBody),
   '⑤ ⭐ removeCookie 清钉住表（domainKey 对应的）');
ok(/forKey:\s*Self\.pinnedPrefix\s*\+\s*url/.test(rmBody),
   '⑤ removeCookie 清钉住表（原样 url 键，与 cookie 罐对称）');

console.log('\n── ⑥ exploreKinds：stamp 版本盐（升级自愈） ──');
ok(/let\s+stamp\s*=\s*environment\.loginStamp\(source\.bookSourceUrl\)\s*\+\s*"\\u\{2\}ck2\\u\{2\}"/.test(webbook),
   '⑥ ⭐ stamp 带 ck2 版本盐（升级后强制重跑一次发现页 JS ⇒ 重新种下并钉住配套 cookie）');

console.log('\n── ⑦ 宿主快照注入必须还在（番茄 sessionid 主路径） ──');
ok(/cookieSnapshot[\s\S]{0,200}?env\.cookies\.replaceCookie\(url:\s*host/.test(backend),
   '⑦ ⭐ cookieSnapshot → env.cookies.replaceCookie 注入还在（不许靠删注入来修）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);