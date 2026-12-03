#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：cookie 写回不许再看 enabledCookieJar**（2026-12-04 · 真机「重启掉登录」真凶）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **真凶回顾**：
 *   站方源 enabledCookieJar = false ⇒ 引擎写回 cookie 的两处都被 guard 挡住
 *   ⇒ 站方种的 cookie **全被丢掉** ⇒ 重启后站方认不出人 ⇒ 必掉登录
 *   （柴阅官方没事 ⇒ 它那边这个字段开着；轻阅照搬了「看字段」这道门）
 *   ⇒ 修复 = 两处写回**一律写回**：AnalyzeUrl.saveCookies + RuleSession.rawRequest
 *
 * 本门禁钉四件事（每条都能被 test/mutation-cookie-jar-writeback.sh 打红）：
 *   ① AnalyzeUrl.swift 的**代码**里 0 处 enabledCookieJar（读/写两条路都不许加门）
 *   ② RuleSession.swift 里 enabledCookieJar 只剩「声明 + 初始化赋值」，不许进任何条件
 *   ③ 两处写回**必须还在**（删掉写回 = 另一种回归：cookie 永远存不下来）
 *   ④ 模型字段与站方 JS 可见性**不许被顺手删掉**（柴阅语义：字段还在，只是不再当门用）
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const F = {
  analyze: 'LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift',
  session: 'LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift',
  model: 'LegadoEngine/Sources/ChaiyueModels/BookSource.swift',
  js: 'LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift',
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

const analyze = codeOf(F.analyze);
const session = codeOf(F.session);
const model = codeOf(F.model);
const js = codeOf(F.js);

console.log('\n── ① AnalyzeUrl：读/写 cookie 两条路都不许看 enabledCookieJar ──');
const aHits = analyze.split('\n').map((l, i) => [i + 1, l]).filter((p) => p[1].includes('enabledCookieJar'));
ok(aHits.length === 0,
   '① AnalyzeUrl.swift 代码里 0 处 enabledCookieJar（注释不算）',
   aHits.map((p) => p[0] + ': ' + p[1].trim()).join(' | '));
ok(/func\s+saveCookies[\s\S]{0,400}?replaceCookie\(url:\s*domain/.test(analyze),
   '① ⭐ saveCookies 真的写回 cookie（replaceCookie(url: domain …) 还在）');
ok(/func\s+applyCookies[\s\S]{0,400}?getCookie\(/.test(analyze),
   '① applyCookies 读 cookie 的路还在（且没加门）');

console.log('\n── ② RuleSession：只许声明/赋值，不许进条件 ──');
const decl = /^\s*(let|var)\s+enabledCookieJar\s*:\s*Bool\s*$/;
const assign = /^\s*enabledCookieJar\s*=\s*\w+\.enabledCookieJar\s*$/;
const sBad = session.split('\n').map((l, i) => [i + 1, l])
  .filter((p) => p[1].includes('enabledCookieJar') && !decl.test(p[1]) && !assign.test(p[1]));
ok(sBad.length === 0,
   '② ⭐ RuleSession.swift 里 enabledCookieJar 只剩「声明 + 初始化赋值」',
   sBad.map((p) => p[0] + ': ' + p[1].trim()).join(' | '));
ok(/replaceCookie\(url:\s*url/.test(session),
   '② ⭐ rawRequest 真的写回 cookie（replaceCookie(url: url …) 还在）');

console.log('\n── ③ 柴阅语义：字段还在，只是不再当门用 ──');
ok(/enabledCookieJar\s*:\s*Bool/.test(model), '③ BookSource 模型仍带 enabledCookieJar 字段（不许顺手删）');
ok(/enabledCookieJar/.test(js), '③ 站方 JS 仍能读到 source.enabledCookieJar（柴阅兼容）');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
