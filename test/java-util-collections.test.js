#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：Packages.java.util 容器必须真的能用**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/java-util-collections.test.js
 *
 * **真机症状**：爱丽丝书屋（路三修）发现页整页报
 *   「JS 错误：TypeError: undefined is not a constructor (evaluating 'new Packages.java.util.ArrayList()') (line 2)」
 *
 * **根因**：Packages.java.util 原来只有 Arrays / Base64 / UUID / Date / HashMap / LinkedHashMap
 *   ⇒ **没有 ArrayList / LinkedList / HashSet / Collections** ⇒ 站方一 new 就炸
 *   ⇒ **整个 jsLib 求值中断**（不是个别方法失效）⭐⭐⭐
 *
 * **本门禁为什么能真咬**：
 *   ① **不读静态文本** ⇒ 把 JSPrelude.swift 里**两段** prelude（source + packages）原文抽出来在 Node 里真跑
 *      （source 那段把 Array.prototype 补成 Java List，packages 那段装 Packages ⇒ 少跑一段就不真）
 *   ② 站方最可能用的那几个方法逐个对真值（add/get/size/remove/clear/set/iterator/去重/排序）
 *   ③ **未知类必须降级而不是打死 jsLib**（可 new 的桩 + 日志点名）⇒ 站方换版本也不至于全废
 *   ④ 顺带钉住**原有能力不许被改坏**（Arrays / HashMap / java.lang / Hutool / javax / android / org / okhttp3）
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const root = path.join(__dirname, '..');
const PRELUDE = process.env.QR_JSPRELUDE
  || path.join(root, 'LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra ? '  → ' + extra : '')); }
};
const val = (fn) => { try { return { ok: true, v: fn() }; } catch (e) { return { ok: false, err: String((e && e.message) || e) }; } };

console.log('\n=== ⓪ 前奏脚本抽取（验的是生产代码，不是复制的副本）===');
const src = fs.existsSync(PRELUDE) ? fs.readFileSync(PRELUDE, 'utf8') : '';
ok(src.length > 0, '读到前奏源码 ' + PRELUDE.replace(root + '/', ''));
function extract(text, marker) {
  const i = text.indexOf(marker);
  if (i < 0) return null;
  const start = i + marker.length;
  const end = text.indexOf('"""#', start);
  if (end < 0) return null;
  return text.slice(start, end);
}
const sourceScript = extract(src, 'static let source = #"""');
const packagesScript = extract(src, 'static let packages = #"""');
ok(!!sourceScript, '抽出第一段 prelude（source：Array.prototype 的 Java List 方法 + __makeJavaMap）');
ok(!!packagesScript, '抽出第二段 prelude（packages：装 Packages）');
if (!sourceScript || !packagesScript) {
  console.log('\n通过 ' + pass + ' / 失败 ' + fail);
  process.exit(1);
}

// ── java / __native 的 Node 独立实现（真值来源 = node，不来自被测代码）──
const logs = [];
const javaMock = {
  log: (...a) => { logs.push(a.join(' ')); },
  randomUUID: () => '1a2b3c4d-0000-4000-8000-000000000000',
  timeFormat: (ms) => new Date(Number(ms) || 0).toISOString(),
  timeFormatUTC: (ms) => new Date(Number(ms) || 0).toISOString(),
  ajax: (url) => 'BODY:' + String(url),
  get: () => '',
  post: () => ({ body: () => 'POSTED' })
};
const nativeMock = {
  strToBytes: (s) => Array.from(Buffer.from(String(s), 'utf8')),
  bytesToStr: (b) => Buffer.from(Uint8Array.from(b || [])).toString('utf8'),
  sleep: () => {},
  digest: (alg, data) => {
    const a = String(alg).toLowerCase().replace(/[^a-z0-9]/g, '');
    const h = crypto.createHash(a);
    h.update(Buffer.from(Uint8Array.from(data || [])));
    return Array.from(h.digest());
  },
  hmac: (alg, key, data) => {
    const a = String(alg).toLowerCase().replace(/[^a-z0-9]/g, '');
    const h = crypto.createHmac(a, Buffer.from(Uint8Array.from(key || [])));
    h.update(Buffer.from(Uint8Array.from(data || [])));
    return Array.from(h.digest());
  },
  base64Encode: (bytes) => Buffer.from(Uint8Array.from(bytes || [])).toString('base64'),
  base64Decode: (s) => Array.from(Buffer.from(String(s), 'base64')),
  urlEncode: (s) => encodeURIComponent(String(s)),
  urlDecode: (s) => decodeURIComponent(String(s)),
  resolveURL: (base, rel) => { try { return new URL(String(rel), String(base)).href; } catch (e) { return String(rel); } },
  topPrivateDomain: (h) => String(h),
  parseURL: (u) => { try { const p = new URL(String(u)); return { protocol: p.protocol.replace(':', ''), host: p.hostname, path: p.pathname }; } catch (e) { return null; } },
  jsoupParse: (html) => ({ text: () => String(html).replace(/<[^>]+>/g, ' ') }),
  cipher: () => { throw new Error('cipher 未在门禁里实现（本门禁不验对称加密）'); }
};

const ctx = vm.createContext({ __native: nativeMock, java: javaMock, console });
let loaded = false;
try {
  vm.runInContext(sourceScript, ctx, { filename: 'JSPrelude.source.js' });
  vm.runInContext(packagesScript, ctx, { filename: 'JSPrelude.packages.js' });
  loaded = true;
} catch (e) {
  ok(false, '两段 prelude 在 Node 里求值不抛异常', String((e && e.message) || e));
}
if (!loaded) {
  console.log('\n通过 ' + pass + ' / 失败 ' + fail);
  process.exit(1);
}
const run = (code) => val(() => vm.runInContext(code, ctx));
const P = ctx.Packages;

console.log('\n=== ① 报错原文那一句必须能跑通（★ 真机就是死在这里）===');
const station = run("var l = new Packages.java.util.ArrayList(); l.add('a'); l.add('b'); l.size() + '|' + l.get(0) + '|' + l.get(1);");
ok(station.ok && station.v === '2|a|b', '★ new Packages.java.util.ArrayList() + add/get/size 跑通', station.err || String(station.v));
ok(run("typeof Packages.java.util.ArrayList").v === 'function', 'ArrayList 在位且是构造函数');
ok(run("typeof Packages.java.util.LinkedList").v === 'function', 'LinkedList 在位');
ok(run("typeof Packages.java.util.HashSet").v === 'function', 'HashSet 在位');
ok(run("typeof Packages.java.util.Collections").v === 'object', 'Collections 在位');

console.log('\n=== ② ArrayList 的 Java List 语义（逐个对真值）===');
ok(run("var l = new Packages.java.util.ArrayList(); l.add('a'); l.isEmpty() + '|' + l.size()").v === 'false|1', 'add / isEmpty / size');
ok(run("var l = new Packages.java.util.ArrayList(['a','b','c']); l.contains('b') + '|' + l.indexOf('b') + '|' + l.toArray().join(',')").v === 'true|1|a,b,c', 'contains / indexOf / toArray');
ok(run("var l = new Packages.java.util.ArrayList(['a','b','c']); l.remove(1) + '|' + l.toArray().join(',') + '|' + l.size()").v === 'b|a,c|2', 'remove(下标) 返回被删元素');
ok(run("var l = new Packages.java.util.ArrayList(['a','b']); l.remove('a') + '|' + l.toArray().join(',')").v === 'true|b', 'remove(值) 返回 boolean');
ok(run("var l = new Packages.java.util.ArrayList(['a']); l.set(0,'z') + '|' + l.get(0)").v === 'a|z', 'set 返回旧值');
ok(run("var l = new Packages.java.util.ArrayList(['a','b']); l.clear(); l.size() + '|' + l.isEmpty()").v === '0|true', 'clear');
ok(run("var l = new Packages.java.util.ArrayList(); l.addAll(['x','y']); l.toArray().join(',')").v === 'x,y', 'addAll');
ok(run("var l = new Packages.java.util.ArrayList(['a','b']); var it = l.iterator(); var s=''; while (it.hasNext()) { s += it.next(); } s").v === 'ab', 'iterator / hasNext / next');
ok(run("var l = new Packages.java.util.ArrayList(['a']); Array.isArray(l) + '|' + l.length + '|' + l[0]").v === 'true|1|a', '它同时也是普通数组（length / 下标）');

console.log('\n=== ③ LinkedList / HashSet / Collections ===');
ok(run("var l = new Packages.java.util.LinkedList(); l.addFirst('b'); l.addLast('c'); l.addFirst('a'); l.toArray().join(',') + '|' + l.getFirst() + '|' + l.getLast()").v === 'a,b,c|a|c', 'LinkedList addFirst/addLast/getFirst/getLast');
ok(run("var l = new Packages.java.util.LinkedList(['a','b']); l.removeFirst() + '|' + l.removeLast() + '|' + l.size()").v === 'a|b|0', 'LinkedList removeFirst/removeLast');
ok(run("var s = new Packages.java.util.HashSet(); s.add('a') + '|' + s.add('a') + '|' + s.size() + '|' + s.contains('a')").v === 'true|false|1|true', 'HashSet 去重（重复 add 返回 false）');
ok(run("var s = new Packages.java.util.HashSet(['a','a','b']); s.size() + '|' + s.toArray().join(',')").v === '2|a,b', 'HashSet 初值去重');
ok(run("var s = new Packages.java.util.HashSet(['a','b']); s.remove('a') + '|' + s.size()").v === 'true|1', 'HashSet remove');
ok(run("Packages.java.util.Collections.emptyList().size() + '|' + Packages.java.util.Collections.singletonList('x').get(0)").v === '0|x', 'Collections.emptyList / singletonList');
ok(run("var l = new Packages.java.util.ArrayList(['c','a','b']); Packages.java.util.Collections.sort(l); l.toArray().join(',')").v === 'a,b,c', 'Collections.sort');
ok(run("var l = new Packages.java.util.ArrayList(['a','b','c']); Packages.java.util.Collections.reverse(l); l.toArray().join(',')").v === 'c,b,a', 'Collections.reverse');

console.log('\n=== ④ ⭐ 未知类必须【降级】而不是【打死 jsLib】⭐ ===');
const unknownNew = run("var o = new Packages.java.util.NoSuchClass(); typeof o");
ok(unknownNew.ok, '未知类 new 不抛（★ 站方换版本也不至于整个 jsLib 挂掉）', unknownNew.err);
ok(run("var o = new Packages.java.util.NoSuchClass(); o.foo('x'); o.bar.baz(); 'ok'").v === 'ok', '未知实例上任何方法都不抛');
ok(run("Packages.java.lang.NoSuchClass.staticMethod('x'); 'ok'").v === 'ok', 'java.lang 下的未知类同样降级');
ok(run("Packages.java.util.NoSuchClass.staticCall('x'); 'ok'").v === 'ok', '未知类的静态调用也降级');
ok(logs.some((l) => l.indexOf('java.util 未实现') >= 0), '未知类会在日志里点名（java.log 收到「java.util 未实现 …」）');
ok(logs.filter((l) => l.indexOf('java.util 未实现') >= 0).length <= 6,
   '未知类的日志按路径去重（不刷屏）',
   '条数=' + logs.filter((l) => l.indexOf('java.util 未实现') >= 0).length);

console.log('\n=== ⑤ 原有能力不许被这次改动弄坏（本次是加法）===');
ok(run("Packages.java.util.Arrays.asList('a','b').join(',')").v === 'a,b', 'java.util.Arrays.asList 还在');
ok(run("typeof Packages.java.lang.String").v === 'function', 'java.lang.String 还在');
ok(run("var m = new Packages.java.util.HashMap(); m.put('k','v'); m.get('k') + '|' + m.containsKey('k') + '|' + m.size()").v === 'v|true|1', 'java.util.HashMap 还能用');
ok(run("Packages.cn.hutool.crypto.SecureUtil.md5('abc')").v === '900150983cd24fb0d6963f7d28e17f72', 'Hutool 那层没被弄坏（md5 对真值）');
ok(run("typeof Packages.javax.crypto.Cipher.getInstance").v === 'function', 'javax.crypto 还在');
ok(run("typeof Packages.android.util.Base64.encodeToString").v === 'function', 'android.util.Base64 还在');
ok(run("typeof Packages.org.jsoup.Jsoup.parse").v === 'function', 'org.jsoup.Jsoup 还在');
ok(run("typeof Packages.okhttp3.HttpUrl.parse").v === 'function', 'okhttp3.HttpUrl 还在');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
