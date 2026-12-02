#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：`Packages.cn.hutool.*` 垫层必须真的能用**（2026-12-03）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/packages-hutool.test.js
 *
 * ────────────────────────────────────────────────────────────
 * **真机症状（build352）**：登录页报
 *   `JS 错误：TypeError: undefined is not an object (evaluating 'Packages.cn.hutool') (line 248)`
 *
 * **根因**：站方（NovelHub 系）新版 jsLib 用了 `Packages.cn.hutool.*`，
 *   而引擎的 `Packages` 只有 okhttp3 / java / javax / android / org **五个前缀** ⇒ **没有 `cn`**
 *   ⇒ `Packages.cn.hutool` 是 undefined ⇒ **不是个别方法失效，是整个 jsLib 求值中断**
 *   ⇒ 站方登录逻辑（nhAuth / 令牌 / 平台按钮）全废
 *
 * ────────────────────────────────────────────────────────────
 * **本门禁为什么能真咬**：
 *   ① **不读静态文本** ⇒ 把 `JSPrelude.swift` 里的 `packages` 脚本**原文抽出来**在 Node 里真跑
 *   ② `__native` 用 **Node crypto 独立实现** ⇒ 摘要/HMAC/AES 的真值来自 node，不来自被测代码
 *   ③ 站方最可能调的那几个入口逐个对真值（md5 / sha256 / base64 / hmac / AES 往返）
 *   ④ **未知 Hutool API 必须不打死 jsLib**（降级 + 日志点名）⇒ 这是「站方换了新版本也不至于全废」的保险
 *   ⑤ 顺带钉住**原有五个前缀不许被改坏**（本次是加法，不是重写）
 *
 * ⚠️ **抽取的是 Swift 源码里的字面量** ⇒ 引擎真跑的就是这段 JS ⇒ 门禁验的是**生产代码**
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
  if (c) { pass++; console.log(`  ✓ ${m}`); }
  else { fail++; console.log(`  ✗ ${m}${extra ? '  → ' + extra : ''}`); }
};
const val = (fn) => { try { return { ok: true, v: fn() }; } catch (e) { return { ok: false, err: String((e && e.message) || e) }; } };

console.log('\n=== ⓪ 前奏脚本抽取（验的是生产代码，不是复制的副本）===');
const src = fs.existsSync(PRELUDE) ? fs.readFileSync(PRELUDE, 'utf8') : '';
ok(src.length > 0, `读到前奏源码 ${PRELUDE.replace(root + '/', '')}`);

function extractPackages(text) {
  const marker = 'static let packages = #"""';
  const i = text.indexOf(marker);
  if (i < 0) return null;
  const start = i + marker.length;
  const end = text.indexOf('"""#', start);
  if (end < 0) return null;
  return text.slice(start, end);
}
const script = extractPackages(src);
ok(!!script, '从 JSPrelude.swift 里抽出 packages 脚本');
ok(!!script && script.indexOf('Packages') >= 0, '抽出来的脚本确实在装 Packages');
if (!script) {
  console.log(`\n通过 ${pass} / 失败 ${fail}`);
  process.exit(1);
}

// ── __native 的 Node 独立实现（真值来源 = node crypto，不来自被测代码）──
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
  base64Encode: (bytes, flags) => {
    let out = Buffer.from(Uint8Array.from(bytes || [])).toString('base64');
    const f = flags || 0;
    if (f & 8) out = out.replace(/\+/g, '-').replace(/\//g, '_');
    if (f & 1) out = out.replace(/=+$/, '');
    return out;
  },
  base64Decode: (s) => {
    let t = String(s).replace(/-/g, '+').replace(/_/g, '/');
    while (t.length % 4) t += '=';
    return Array.from(Buffer.from(t, 'base64'));
  },
  urlEncode: (s) => encodeURIComponent(String(s)),
  urlDecode: (s) => decodeURIComponent(String(s)),
  resolveURL: (base, rel) => { try { return new URL(String(rel), String(base)).href; } catch (e) { return String(rel); } },
  topPrivateDomain: (h) => String(h),
  parseURL: (u) => {
    try {
      const p = new URL(String(u));
      return { protocol: p.protocol.replace(':', ''), host: p.hostname, port: p.port ? Number(p.port) : -1,
               path: p.pathname, query: p.search ? p.search.slice(1) : null,
               ref: p.hash ? p.hash.slice(1) : null, authority: p.host };
    } catch (e) { return null; }
  },
  jsoupParse: (html) => ({ text: () => String(html).replace(/<[^>]+>/g, ' ') }),
  cipher: (transformation, opmode, key, iv, tLen, aad, data) => {
    const spec = String(transformation || 'AES').split('/');
    const alg = String(spec[0] || 'AES').toUpperCase();
    const mode = String(spec[1] || 'ECB').toUpperCase();
    const keyBuf = Buffer.from(Uint8Array.from(key || []));
    let nodeAlg;
    if (alg === 'AES') nodeAlg = 'aes-' + (keyBuf.length * 8) + '-' + mode.toLowerCase();
    else if (alg === 'DES') nodeAlg = 'des-' + mode.toLowerCase();
    else if (alg === 'DESEDE') nodeAlg = 'des-ede3-' + mode.toLowerCase();
    else throw new Error('unsupported ' + alg);
    const ivBuf = (iv && iv.length) ? Buffer.from(Uint8Array.from(iv))
                                    : (mode === 'ECB' ? null : Buffer.alloc(16));
    const buf = Buffer.from(Uint8Array.from(data || []));
    const c = opmode === 2 ? crypto.createDecipheriv(nodeAlg, keyBuf, ivBuf)
                          : crypto.createCipheriv(nodeAlg, keyBuf, ivBuf);
    return Array.from(Buffer.concat([c.update(buf), c.final()]));
  }
};

const ctx = vm.createContext({ __native: nativeMock, java: javaMock, console });
let loaded = false;
try {
  vm.runInContext(script, ctx, { filename: 'JSPrelude.packages.js' });
  loaded = true;
} catch (e) {
  ok(false, 'packages 脚本在引擎里求值不抛异常', String((e && e.message) || e));
}
if (!loaded) {
  console.log(`\n通过 ${pass} / 失败 ${fail}`);
  process.exit(1);
}
const P = ctx.Packages;
const hex = (buf) => buf.toString('hex');
const md5Hex = (s) => hex(crypto.createHash('md5').update(s).digest());
const sha256Hex = (s) => hex(crypto.createHash('sha256').update(s).digest());
const hmacMd5Hex = (k, s) => hex(crypto.createHmac('md5', k).update(s).digest());
const aesEcbB64 = (key, text) => {
  const c = crypto.createCipheriv('aes-' + key.length * 8 + '-ecb', key, null);
  return Buffer.concat([c.update(Buffer.from(text, 'utf8')), c.final()]).toString('base64');
};

console.log('\n=== ① `Packages.cn` 这一层必须存在（★ 就是报错里缺的那一层）===');
ok(!!P && !!P.cn, 'Packages.cn 存在');
ok(!!P && !!P.cn && !!P.cn.hutool, 'Packages.cn.hutool 存在（★ 报错就出在这一行）');
ok(!!P && !!P.cn && typeof P.cn.hutool === 'object', 'Packages.cn.hutool 是对象（不是 undefined）');

console.log('\n=== ② 站方最可能调的几个入口 ⇒ 跟 Node crypto 对真值 ===');
const SU = () => P.cn.hutool.crypto.SecureUtil;
const DU = () => P.cn.hutool.crypto.digest.DigestUtil;
ok(val(() => SU().md5('abc')).v === md5Hex('abc'), 'SecureUtil.md5("abc") == md5 hex', String(val(() => SU().md5('abc')).v));
ok(val(() => SU().md5('abc')).v === '900150983cd24fb0d6963f7d28e17f72', 'SecureUtil.md5("abc") == 已知常量 900150983cd24fb0d6963f7d28e17f72');
ok(val(() => DU().md5('abc')).v === md5Hex('abc'), 'DigestUtil.md5("abc") == md5 hex');
ok(val(() => DU().md5Hex('abc')).v === md5Hex('abc'), 'DigestUtil.md5Hex("abc") == md5 hex');
ok(val(() => DU().sha256('abc')).v === sha256Hex('abc'), 'DigestUtil.sha256("abc") == sha256 hex');
ok(val(() => DU().sha256Hex('abc')).v === sha256Hex('abc'), 'DigestUtil.sha256Hex("abc") == sha256 hex');
ok(val(() => SU().hmacMd5('key', 'data')).v === hmacMd5Hex('key', 'data'), 'SecureUtil.hmacMd5("key","data") == hmac-md5 hex');
const md5Bytes = val(() => DU().md5(Uint8Array.from(Buffer.from('abc'))));
ok(md5Bytes.ok && Array.isArray(md5Bytes.v) && hex(Buffer.from(md5Bytes.v)) === md5Hex('abc'),
   'DigestUtil.md5(byte[]) == md5 字节');

console.log('\n=== ③ Base64 ===');
const B64 = () => P.cn.hutool.core.util.Base64Util;
ok(val(() => B64().encodeStr('hello')).v === 'aGVsbG8=', 'Base64Util.encodeStr("hello") == aGVsbG8=');
ok(val(() => B64().decodeStr('aGVsbG8=')).v === 'hello', 'Base64Util.decodeStr("aGVsbG8=") == hello');
ok(val(() => P.cn.hutool.core.codec.Base64.encodeStr('hello')).v === 'aGVsbG8=', 'core.codec.Base64.encodeStr 同源可用');

console.log('\n=== ④ 对称加密（hutool SymmetricCrypto 形态）===');
const key = Buffer.from('0123456789abcdef', 'utf8');
const SC = () => P.cn.hutool.crypto.symmetric.SymmetricCrypto;
const aesEcbHex = (key, text) => {
  const c = crypto.createCipheriv('aes-' + key.length * 8 + '-ecb', key, null);
  return hex(Buffer.concat([c.update(Buffer.from(text, 'utf8')), c.final()]));
};
const cryptoObj = val(() => new (SC())('AES', Array.from(key)));
ok(cryptoObj.ok, 'new SymmetricCrypto("AES", key) 造得出来', cryptoObj.err);
ok(val(() => new (SC())('AES', Array.from(key)).encryptBase64('hello')).v === aesEcbB64(key, 'hello'),
   'SymmetricCrypto.encryptBase64 == node aes-128-ecb base64');
ok(val(() => new (SC())('AES', Array.from(key)).encryptHex('hello')).v === aesEcbHex(key, 'hello'),
   'SymmetricCrypto.encryptHex == node aes-128-ecb hex');
const enc = val(() => new (SC())('AES', Array.from(key)).encryptBase64('hello')).v;
ok(val(() => new (SC())('AES', Array.from(key)).decryptStr(enc)).v === 'hello',
   'SymmetricCrypto.decryptStr(encryptBase64(x)) == x（往返自洽）');
ok(val(() => SU().aes(Array.from(key)).encryptBase64('hello')).v === aesEcbB64(key, 'hello'),
   'SecureUtil.aes(key) == SymmetricCrypto 同一实现');
ok(SC().SymmetricAlgorithm !== undefined && P.cn.hutool.crypto.symmetric.SymmetricAlgorithm.AES === 'AES',
   'SymmetricAlgorithm.AES == "AES"');

console.log('\n=== ⑤ 其它常用类必须在位 ===');
ok(val(() => P.cn.hutool.core.util.StrUtil.isBlank('   ')).v === true, 'StrUtil.isBlank("   ") == true');
ok(val(() => P.cn.hutool.core.util.StrUtil.isNotBlank('a')).v === true, 'StrUtil.isNotBlank("a") == true');
ok(val(() => P.cn.hutool.core.util.IdUtil.uuid()).v === '1a2b3c4d-0000-4000-8000-000000000000', 'IdUtil.uuid() 有值');
ok(typeof val(() => P.cn.hutool.http.HttpUtil.get).v === 'function', 'http.HttpUtil.get 在位');
ok(val(() => P.cn.hutool.http.HttpUtil.get('https://x/y')).v === 'BODY:https://x/y', 'http.HttpUtil.get 走引擎请求');
ok(typeof val(() => P.cn.hutool.extra.servlet.JsoupUtil.clean).v === 'function', 'extra.servlet.JsoupUtil 在位');
ok(typeof val(() => P.cn.hutool.core.io.FileUtil.readUtf8String).v === 'function', 'core.io.FileUtil 在位');

console.log('\n=== ⑥ ⭐ 未知 Hutool API 必须【降级】而不是【打死 jsLib】⭐ ===');
const unknownClass = val(() => P.cn.hutool.crypto.NoSuchClass.someMethod('x'));
ok(unknownClass.ok, '未知类调用不抛异常（★ 站方换版本也不至于整个 jsLib 挂掉）', unknownClass.err);
ok(unknownClass.ok && unknownClass.v === '', '未知类调用返回空串（不留 undefined）');
const unknownMethod = val(() => SU().noSuchMethod('x'));
ok(unknownMethod.ok && unknownMethod.v === '', '已知类里的未知方法也降级为空串', unknownMethod.err);
const unknownDeep = val(() => P.cn.hutool.core.util.a.b.c.d());
ok(unknownDeep.ok, '多层未知路径也不抛异常', unknownDeep.err);
ok(logs.some((l) => l.indexOf('Hutool 未实现') >= 0), '未知 API 会在日志里点名（java.log 收到「Hutool 未实现 …」）');
ok(logs.filter((l) => l.indexOf('Hutool 未实现') >= 0).length <= 3,
   '未知 API 的日志按路径去重（不会刷屏）',
   '日志条数=' + logs.filter((l) => l.indexOf('Hutool 未实现') >= 0).length);
ok(val(() => P.cn.hutool.crypto.SecureUtil.md5('abc')).v === md5Hex('abc'),
   '降级垫片没有把已知 API 弄坏');

console.log('\n=== ⑦ 原有五个前缀不许被这次改动弄坏（本次是加法）===');
ok(typeof val(() => P.java.lang.String).v === 'function', 'Packages.java.lang.String 还在');
ok(typeof val(() => P.javax.crypto.Cipher.getInstance).v === 'function', 'Packages.javax.crypto.Cipher 还在');
ok(typeof val(() => P.android.util.Base64.encodeToString).v === 'function', 'Packages.android.util.Base64 还在');
ok(typeof val(() => P.org.jsoup.Jsoup.parse).v === 'function', 'Packages.org.jsoup.Jsoup 还在');
ok(typeof val(() => P.okhttp3.HttpUrl.parse).v === 'function', 'Packages.okhttp3.HttpUrl 还在');
ok(typeof val(() => ctx.JavaImporter).v === 'function', 'JavaImporter 还在');
ok(typeof val(() => ctx.importPackage).v === 'function', 'importPackage 还在');

console.log('\n=== ⑧ 站方视角：整段站方写法不再抛「undefined is not an object」===');
const stationLike = val(() => vm.runInContext(
  "var h = Packages.cn.hutool.crypto.SecureUtil.md5('abc'); h + '|' + Packages.cn.hutool.core.util.Base64Util.encodeStr('x');",
  ctx));
ok(stationLike.ok && typeof stationLike.v === 'string' && stationLike.v.indexOf('|') > 0,
   '站方那句连写在同一个上下文里能跑通（★ 报错原文就是这一句）', stationLike.err);

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
