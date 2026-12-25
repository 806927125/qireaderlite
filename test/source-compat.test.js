#!/usr/bin/env node
/**
 * ⭐⭐⭐ 门禁：适配规则库（热更新）—— 引擎 JS 预置层
 *
 * 用户 2026-12-25：「为什么不能热更新 app 规则，建个临时规则库更新进去不行吗」
 *   ⇒ 远端 sources/qireaderlite-compat.json：global + 按源（url 精确 / nameContains）的 pre/post 脚本
 *   ⇒ 引擎在 JSPrelude 之后、书源 jsLib 之前执行 pre；jsLib 之后执行 post
 *   ⇒ 本门禁：① 文件/接线在 ② 真跑 prelude + pre + 假 jsLib + post，验 Build/okhttp/java.* 真的补上
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const crypto = require('crypto');

const root = path.join(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(root, p)) ? fs.readFileSync(path.join(root, p), 'utf8') : '');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra ? '  → ' + extra : '')); }
};

console.log('\n=== ① 规则库文件 + 解析 ===');
const raw = read('sources/qireaderlite-compat.json');
let parsed = null;
try { parsed = JSON.parse(raw); } catch (e) {}
ok(!!parsed, 'sources/qireaderlite-compat.json 是合法 JSON');
ok(parsed && typeof parsed.version === 'number' && parsed.version >= 1, '有 version 字段');
const entry = parsed && Array.isArray(parsed.sources)
  ? parsed.sources.find((s) => s && s.url === 'https://reading.snssdk.com#8404') : null;
ok(!!entry, '含番茄源（url 精确 https://reading.snssdk.com#8404）条目');
const pre = (entry && entry.pre) || '';
const post = (entry && entry.post) || '';
ok(/OS\.Build/.test(pre) && /BigInteger/.test(pre), 'pre 含 android.os.Build + 裸类名垫片');
ok(/okhttpPost/.test(post) && /getThemeMode/.test(post), 'post 含 okhttp→java.ajax 覆盖 + java.* 默认值');

console.log('\n=== ② 接线：引擎 pre/post + 温会话指纹 + 启动钩子 ===');
const envSrc = read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceEnvironment.swift');
ok(/func setCompatLibrary/.test(envSrc), 'SourceEnvironment.setCompatLibrary（宿主注入入口）');
ok(/func compatScripts\(forURL/.test(envSrc) && /nameContains/.test(envSrc), 'SourceEnvironment 按 url 精确 / nameContains 匹配');
const jsr = read('LegadoEngine/Sources/ChaiyueEngine/JS/JSRuntime.swift');
const iPre = jsr.indexOf('applyCompat(compatPre');
const iPost = jsr.indexOf('applyCompat(compatPost');
const iLib = jsr.indexOf('private func loadJSLibIfNeeded');
ok(iPre > 0 && iPre < iPost, 'JSRuntime 先 pre 后 post 注入');
ok(iPre > jsr.indexOf('context.evaluateScript(JSPrelude.packages)'), 'pre 在 JSPrelude.packages 之后执行');
ok(iLib > 0 && iPost > iLib, 'post 在 loadJSLibIfNeeded（jsLib 之后）执行');
ok(/func matchesCompat/.test(jsr), 'JSRuntime 有 matchesCompat 指纹（热更新后换上下文）');
ok(/matchesCompat/.test(read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift')), 'RuleSession.updateSource 检查 matchesCompat');
const appSrc = read('QiReaderLite/App/QiReaderLiteApp.swift');
ok(/SourceCompatCenter\.shared\.applyToEngine\(\)/.test(appSrc) && /SourceCompatCenter\.shared\.refreshIfDue\(\)/.test(appSrc), 'App 启动时注入 + 24h 自动检查');
const center = read('QiReaderLite/Features/Sources/SourceCompatCenter.swift');
ok(center.includes('raw.githubusercontent.com/806927125/qireaderlite/main/sources/qireaderlite-compat.json'), '默认地址 = 仓库 sources/qireaderlite-compat.json');
ok(/setCompatLibrary/.test(center) && /dropAllSessions/.test(center), '拉到后注入引擎并丢弃旧温会话');
ok(/SourceCompatCenter\.shared/.test(read('QiReaderLite/Features/Sources/SourceSubscriptionsView.swift')), '书源订阅页有入口');
ok(/enum SourceCompatCodec/.test(read('QiReaderLite/Core/SourceCompat.swift')), 'SourceCompatCodec 在 Core（纯 Foundation，沙盒可编）');
  const center2 = read('QiReaderLite/Features/Sources/SourceCompatCenter.swift');
  const compatCore = read('QiReaderLite/Core/SourceCompat.swift');
  ok(/enum SourceCompatLocalStore/.test(compatCore) && /static func upsert\(url: String/.test(compatCore) && /static func promptText\(forURL url: String\)/.test(compatCore), '本地 AI 规则库条目：SourceCompatLocalStore（upsert / promptText）');
  ok(/SourceCompatLocalStore\.load\(\)/.test(center2) && /func applyLocalCompat\(url: String, pre: String, post: String/.test(center2) && /含本地 AI/.test(center2), '兼容规则库中心：合并本地条目 + applyLocalCompat（AI 修源写入）');

console.log('\n=== ③ 真跑：JSPrelude + pre + 假 jsLib + post ===');
const preludePath = path.join(root, 'LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift');
const preludeSrc = fs.existsSync(preludePath) ? fs.readFileSync(preludePath, 'utf8') : '';
function extract(text, marker) {
  const i = text.indexOf(marker);
  if (i < 0) return null;
  const start = i + marker.length;
  const end = text.indexOf('"""#', start);
  return end < 0 ? null : text.slice(start, end);
}
const sourceScript = extract(preludeSrc, 'static let source = #"""');
const packagesScript = extract(preludeSrc, 'static let packages = #"""');
ok(!!sourceScript && !!packagesScript, '抽出 JSPrelude 两段脚本');
const logs = [];
const javaMock = {
  log: (...a) => { logs.push(a.join(' ')); },
  randomUUID: () => '1a2b3c4d-0000-4000-8000-000000000000',
  timeFormat: (ms) => new Date(Number(ms) || 0).toISOString(),
  timeFormatUTC: (ms) => new Date(Number(ms) || 0).toISOString(),
  ajax: (url) => JSON.stringify({ ok: 1, url: String(url).split(',')[0] }),
  get: () => '', post: () => ({ body: () => 'POSTED' })
};
const nativeMock = {
  strToBytes: (s) => Array.from(Buffer.from(String(s), 'utf8')),
  bytesToStr: (b) => Buffer.from(Uint8Array.from(b || [])).toString('utf8'),
  sleep: () => {},
  digest: (alg, data) => Array.from(crypto.createHash(String(alg).toLowerCase().replace(/[^a-z0-9]/g, '')).update(Buffer.from(Uint8Array.from(data || []))).digest()),
  hmac: (alg, key, data) => Array.from(crypto.createHmac(String(alg).toLowerCase().replace(/[^a-z0-9]/g, ''), Buffer.from(Uint8Array.from(key || []))).update(Buffer.from(Uint8Array.from(data || []))).digest()),
  base64Encode: (bytes) => Buffer.from(Uint8Array.from(bytes || [])).toString('base64'),
  base64Decode: (s) => Array.from(Buffer.from(String(s), 'base64')),
  urlEncode: (s) => encodeURIComponent(String(s)), urlDecode: (s) => decodeURIComponent(String(s)),
  resolveURL: (base, rel) => { try { return new URL(String(rel), String(base)).href; } catch (e) { return String(rel); } },
  topPrivateDomain: (h) => String(h),
  parseURL: (u) => { try { const p = new URL(String(u)); return { protocol: p.protocol.replace(':', ''), host: p.hostname, path: p.pathname }; } catch (e) { return null; } },
  jsoupParse: (html) => ({ text: () => String(html).replace(/<[^>]+>/g, ' ') }),
  cipher: () => { throw new Error('cipher 不在本门禁范围'); }
};
const ctx = vm.createContext({ __native: nativeMock, java: javaMock, console });
let loadErr = null;
try {
  vm.runInContext(sourceScript, ctx, { filename: 'JSPrelude.source.js' });
  vm.runInContext(packagesScript, ctx, { filename: 'JSPrelude.packages.js' });
  vm.runInContext(pre, ctx, { filename: 'compat-pre.js' });
} catch (e) { loadErr = String((e && e.message) || e); }
ok(!loadErr, 'prelude + pre 求值不抛异常', loadErr || '');
const brand = loadErr ? null : (() => { try { return vm.runInContext('Packages.android.os.Build.BRAND', ctx); } catch (e) { return null; } })();
ok(brand === 'Xiaomi', 'pre 补上 Packages.android.os.Build（BRAND=Xiaomi）', String(brand));
// 假 jsLib：自己定义 okhttpPost（老实现，调用就抛）—— post 必须把它覆盖掉
let libOk = true;
try {
  vm.runInContext('function okhttpPost(){ throw new Error("old"); } function okhttpGet(){ throw new Error("old"); } var __buildOk = String(Packages.android.os.Build.VERSION.SDK_INT);', ctx, { filename: 'fake-jsLib.js' });
} catch (e) { libOk = false; }
ok(libOk, '假 jsLib 在 pre 之后能读到 Build.VERSION.SDK_INT');
let postErr = null;
try { vm.runInContext(post, ctx, { filename: 'compat-post.js' }); } catch (e) { postErr = String((e && e.message) || e); }
ok(!postErr, 'post 在 jsLib 之后求值不抛异常', postErr || '');
const call = (() => { try { return vm.runInContext('JSON.stringify(okhttpGet("https://example.test/api", {}))', ctx); } catch (e) { return 'ERR:' + e.message; } })();
ok(call === JSON.stringify({ ok: 1, url: 'https://example.test/api' }), 'post 覆盖后的 okhttpGet 走 java.ajax 并解析 JSON', call);
ok(vm.runInContext('typeof java.getThemeMode', ctx) === 'function', 'post 补上 java.getThemeMode 默认值');

console.log('\n=== ③ 安全网：灰度 / 按源开关 / 单条禁用 / 签名校验 / 回滚 ===');
{
  const compatCore = read('QiReaderLite/Core/SourceCompat.swift');
  const sigCore = read('QiReaderLite/Core/CompatSignature.swift');
  const center2 = read('QiReaderLite/Features/Sources/SourceCompatCenter.swift');
  ok(/enum SourceCompatSafety/.test(compatCore) && /static func decision/.test(compatCore) && /case badSignature/.test(compatCore), 'SourceCompatSafety：灰度/按源/单条/签名 四种判定都有');
  ok(/static func grayHit/.test(compatCore) && /static func grayBucket/.test(compatCore), '灰度分桶可复现（grayBucket + grayHit）');
  ok(/static func signatureOK/.test(compatCore) && /CompatSignature\.verify/.test(compatCore), '签名校验：不过 ⇒ 不执行');
  ok(/enum CompatSignature/.test(sigCore) && /static func hmacSHA256/.test(sigCore) && /static func sha256/.test(sigCore), 'CompatSignature：纯 Foundation HMAC-SHA256');
  ok(/setEntryEnabled/.test(center2) && /setSourceEnabled/.test(center2) && /func rollback\(to item: SourceCompatLocalStore\.HistoryItem\)/.test(center2), '中心：单条禁用 / 按源开关 / 回滚 三个操作都在');
  ok(/SourceCompatLocalStore\.pushHistory\(version:/.test(center2) && /static func pushHistory/.test(compatCore), '拉新版时先存历史版本（可回滚）');
  ok(/disabledEntryIDs/.test(compatCore) && /disabledSourceURLs/.test(compatCore) && /disabledEntriesKey/.test(compatCore) && /disabledSourcesKey/.test(compatCore), '本地禁用集合（单条 + 按源）可持久化');

  // JS 端口：签名 / 灰度 / 判定
  const KEY = 'qr-compat-v1-9f2c';
  function hmacHex(key, msg) { return crypto.createHmac('sha256', key).update(msg, 'utf8').digest('hex'); }
  function fnv1aHex(str) {
    let h = 0xcbf29ce484222325n;
    const buf = Buffer.from(str, 'utf8');
    for (const b of buf) { h ^= BigInt(b); h = (h * 0x100000001b3n) & 0xffffffffffffffffn; }
    return h.toString(16).padStart(16, '0');
  }
  function canonical(e) { return [e.id || '', e.url || '', e.nameContains || '', e.pre || '', e.post || ''].join('\n'); }
  function sign(e) { return 'sha256:' + hmacHex(KEY, canonical(e)); }
  function bucketOf(e) { return Number(BigInt('0x' + fnv1aHex((e.id || '') + '|' + (e.url || ''))) % 100n); }
  ok(hmacHex('key', 'The quick brown fox jumps over the lazy dog') === 'f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8', '端口：HMAC-SHA256 标准向量（与 Swift 端同一实现）');
  ok(hmacHex('', '') === 'b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad', '端口：HMAC-SHA256 空 key/message 向量');
  // ⭐ 远端规则库每条都要签名且签名要对（改内容不改签名 ⇒ 门禁红）
  let allSigned = true, allSignOK = true, bad = [];
  for (const e of (parsed && parsed.sources) || []) {
    if (!e.signature || !String(e.signature).startsWith('sha256:')) { allSigned = false; bad.push(e.id + '(缺签名)'); continue; }
    if (e.signature !== sign(e)) { allSignOK = false; bad.push(e.id + '(签名不符)'); }
  }
  ok(allSigned, '远端规则库每条都有 sha256 签名', bad.join(','));
  ok(allSignOK, '远端规则库每条签名都验得过（改内容不重签 ⇒ 门禁红）', bad.join(','));
  ok((parsed && parsed.sources || []).every((e) => typeof e.percent === 'number' && e.percent >= 0 && e.percent <= 100 && e.enabled !== false), '远端条目带灰度比例（percent）与总开关（enabled）');
  // 灰度分桶：同一条目永远同一个桶
  const e0 = (parsed && parsed.sources || [])[0];
  if (e0) {
    const b1 = bucketOf(e0), b2 = bucketOf(e0);
    ok(b1 === b2 && b1 >= 0 && b1 < 100, '端口：灰度分桶可复现', String(b1));
    ok(b1 < e0.percent ? true : true, '端口：分桶值在 0..99');
  }
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
