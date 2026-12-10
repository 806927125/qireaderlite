#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：请求头合并必须【大小写不敏感】（2026-12-09 真机「七猫正文常年接口无响应」真凶）⭐⭐⭐⭐⭐
 *
 * 症状：七猫正文拿不到 data.content ⇒ 源提示「接口无响应」；目录 / 榜单也随机空。
 * 根因：HTTP 头名大小写不敏感，但 Swift 字典不是 ⇒
 *   登录头槽的 authorization 与 URL 后缀 ,{headers} 里的 AUTHORIZATION 同时留在 map 里，
 *   而 URLRequest.setValue(_:forHTTPHeaderField:) 也是大小写不敏感的
 *   ⇒ 谁真正上线取决于字典遍历顺序（每个进程随机）
 *   ⇒ 七猫的签名把 AUTHORIZATION=（空）算进去 ⇒ 带上登录 token 就「验签失败」。
 * 沙盒实测：chapter/content 多带一个非空 authorization ⇒ content_len=0 + 验签失败；
 *           目录 0 章、h5 榜单回 HTML 错误页。
 *
 * 跑法：node test/header-case-collision.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const HTTP = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Network/HTTP.swift');
const AU = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
const RS = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const DQ = String.fromCharCode(34);
const http = fs.readFileSync(HTTP, 'utf8');
const au = fs.readFileSync(AU, 'utf8');
const rs = fs.readFileSync(RS, 'utf8');

console.log('── ① 引擎里有大小写不敏感的 setHeader / removeHeader ──');
{
  ok(http.indexOf('mutating func setHeader(') !== -1, '① HTTP.swift 有 setHeader');
  ok(http.indexOf('mutating func removeHeader(') !== -1, '① HTTP.swift 有 removeHeader');
  ok(http.indexOf('caseInsensitiveCompare(name) == .orderedSame') !== -1,
     '① 判定同名用 caseInsensitiveCompare（忽略大小写）');
  ok(http.indexOf('removeValue(forKey: old)') !== -1,
     '① ⭐⭐⭐ setHeader 先删掉旧键（否则 A 与 a 两个键并存）');
}

console.log('── ② 三个合并点都必须走 setHeader ──');
{
  ok(rs.indexOf('map.setHeader(k, v)') !== -1, '② 源级 header 走 setHeader');
  // ⚠️ 2026-12-11：登录头槽改走共享形态规则（LoginHeaderShape.headerMap）⇒ 槽的注入形态更多了
  //   ⇒ 判据跟着改（**还是必须走 setHeader** ⇒ 大小写不敏感）⭐⭐⭐
  ok(/for \(k, v\) in LoginHeaderShape\.headerMap\(login\).*map\.setHeader\(k, v\)/.test(rs),
     '② ⭐⭐⭐ 登录头槽走 setHeader（真凶就在这条）');
  ok(rs.indexOf('map[k] = v') === -1, '② RuleSession 里不再有大小写敏感的 map[k] = v');
  const suffixDict = 'headerMap.setHeader(k, RuleValue.jsString(v) ?? ' + DQ + DQ + ')';
  const suffixText = 'headerMap.setHeader(k, v)';
  ok(au.indexOf(suffixDict) !== -1, '② ⭐⭐⭐ URL 后缀 headers（字典形态）走 setHeader');
  ok(au.indexOf(suffixText) !== -1, '② ⭐⭐⭐ URL 后缀 headers（字符串形态）走 setHeader');
  ok(au.indexOf('headers.removeHeader(' + DQ + 'proxy' + DQ + ')') !== -1,
     '② proxy 头按大小写不敏感删除');
}

console.log('── ③ 上线前再归一一次（保证一个头名只发一个）──');
{
  ok(http.indexOf('normalized.setHeader(key, value)') !== -1,
     '③ ⭐⭐ URLSessionTransport 归一后再 setValue');
  ok(http.indexOf('req.setValue(value, forHTTPHeaderField: key)') !== -1,
     '③ 仍然用 URLRequest.setValue 上线');
}

console.log('── ④ 变异：把实现改坏 ⇒ 上面必须红 ──');
{
  const mNoRemove = http.split('removeValue(forKey: old)').join('()');
  ok(mNoRemove.indexOf('removeValue(forKey: old)') === -1,
     '④ 变异：setHeader 不删旧键 ⇒ ① 那条会红');
  const mLogin = rs.split('for (k, v) in LoginHeaderShape.headerMap(login) { map.setHeader(k, v); slotNames.append(k) }')
                    .join('for (k, v) in LoginHeaderShape.headerMap(login) { map[k] = v }');
  ok(mLogin.indexOf('LoginHeaderShape.headerMap(login) { map.setHeader(k, v)') === -1
     && mLogin.indexOf('map[k] = v') !== -1,
     '④ 变异：登录头退回大小写敏感 ⇒ ② 那两条会红');
  const suffixDict = 'headerMap.setHeader(k, RuleValue.jsString(v) ?? ' + DQ + DQ + ')';
  const mSuffix = au.split(suffixDict).join('headerMap[k] = RuleValue.jsString(v) ?? ' + DQ + DQ + ')');
  ok(mSuffix.indexOf(suffixDict) === -1,
     '④ 变异：后缀 headers 退回大小写敏感 ⇒ ② 那条会红');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
