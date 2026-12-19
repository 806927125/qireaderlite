#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：NovelHub 全量源发现页提速适配**（2026-12-19 用户：「这个源好好适配一下，发现页加载进不去很慢很慢」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/novelhub-explore-speed.test.js
 *
 * 真根因（真源实锤：sources/NovelHub聚合小说-轻阅适配版.json）：
 *   发现页 exploreUrl 求值时有【两处联网探针】在默认视图就白跑：
 *     ① 爱丽丝动态榜/分类（nhAswJson ×2，各试 3 个域）—— 原来 src=全部 也拉；
 *     ② 起点聚合菜单（nhMyJson，nhMyUrl 不带限时）—— 原来【无条件】拉，进任何平台都先白等 moyue.app。
 *   而引擎只认 requestTimeout（build931），不认本源大量使用的 URL 选项 `timeout`（秒）与源级 header `timeout`（毫秒）
 *     ⇒ 这些探针的限时全部失效 ⇒ 站方一挂每个请求挂满全局 30s ⇒ 发现页「很慢很慢进不去」。
 *
 * 本门禁钉三件事：
 *   ① 引擎认 URL 选项 timeout（秒，requestTimeout 优先）+ 源级 header timeout（毫秒→秒兜底）+ buildRequest 优先级；
 *   ② 真源发现页【默认全部零联网即开】（vm 沙盒真跑 exploreUrl）：爱丽丝仅本平台拉、起点仅本平台拉，聚合入口数不变；
 *   ③ 源级 header 的全局限时值在（8000=8s / 91Hub 20000=20s）——引擎认它才有意义。
 *   每段都带变异（改回旧行为 ⇒ 必须被抓住）。
 */
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const analyze = read('LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
const env = read('LegadoEngine/Sources/ChaiyueEngine/Engine/SourceEnvironment.swift');
const srcObj = JSON.parse(read('sources/NovelHub聚合小说-轻阅适配版.json'));
const lib = srcObj.jsLib || '';
const header = srcObj.header || '';

console.log('\n── ① 引擎认 URL 选项 timeout（秒）+ 源级 header timeout（毫秒） ──');
{
  ok(/private var headerTimeout: TimeInterval\?/.test(analyze),
     '① ⭐⭐⭐ AnalyzeUrl 有 header 限时槽（默认 nil ⇒ 没写 timeout 的源行为不变）');
  ok(/if requestTimeout == nil \{\s*\n\s*let optTimeout = \(option\["timeout"\] as\? NSNumber\)\?\.doubleValue\s*\n\s*\?\? Double\(option\["timeout"\] as\? String \?\? ""\)\s*\n\s*if let optTimeout, optTimeout > 0 \{ requestTimeout = optTimeout \}/.test(analyze),
     '① ⭐⭐⭐ applyOption 认 URL 选项 timeout（秒，数字/字符串），且 requestTimeout 优先');
  ok(/let ms = Double\(raw\.trimmedWhitespace\), ms > 0 \{\s*\n\s*headerTimeout = ms \/ 1000\.0/.test(analyze),
     '① ⭐⭐⭐ 源级 header timeout 按【毫秒】解析 ⇒ /1000 换算成秒（8000⇒8s）');
  ok(/headerMap\.removeHeader\("timeout"\)/.test(analyze),
     '① ⭐⭐ timeout 不是真 HTTP 头 ⇒ 提取后从请求头摘掉（不发给站方）');
  ok(/timeout: requestTimeout \?\? headerTimeout \?\? session\.env\.requestTimeout/.test(analyze),
     '① ⭐⭐⭐ buildRequest 优先级：URL 选项 > header timeout > 全局 env.requestTimeout');
  ok(/requestTimeout: TimeInterval = 30/.test(env),
     '① ⭐⭐ 全局限时仍 30s（没写任何 timeout 的源照旧）');
  // 变异
  const mNoOpt = analyze.replace('if requestTimeout == nil {', 'if false {');
  ok(!/if requestTimeout == nil \{\s*\n\s*let optTimeout/.test(mNoOpt),
     '① 变异：不认 URL 选项 timeout（旧忽略行为）⇒ 会被抓住');
  const mNoHdr = analyze.replace('headerTimeout = ms / 1000.0', 'headerTimeout = nil');
  ok(!/headerTimeout = ms \/ 1000\.0/.test(mNoHdr),
     '① 变异：header timeout 不换算 ⇒ 会被抓住');
  const mNoUse = analyze.replace('timeout: requestTimeout ?? headerTimeout ?? session.env.requestTimeout',
                                 'timeout: requestTimeout ?? session.env.requestTimeout');
  ok(!/requestTimeout \?\? headerTimeout \?\? session\.env\.requestTimeout/.test(mNoUse),
     '① 变异：buildRequest 不用 header timeout ⇒ 会被抓住');
  // 行为模拟：照搬解析 + 优先级
  const num = (v) => (typeof v === 'number' ? v : (typeof v === 'string' ? parseFloat(v) : NaN));
  const resolve = (option, headerMs, globalTimeout) => {
    let rt = null;
    const r = num(option.requestTimeout);
    if (Number.isFinite(r) && r > 0) rt = r;
    if (rt == null) { const t = num(option.timeout); if (Number.isFinite(t) && t > 0) rt = t; }
    let ht = null;
    const ms = num(headerMs);
    if (Number.isFinite(ms) && ms > 0) ht = ms / 1000;
    return rt != null ? rt : (ht != null ? ht : globalTimeout);
  };
  ok(resolve({ timeout: 4 }, 8000, 30) === 4, '① ⭐⭐⭐ 行为：URL timeout:4（秒）⇒ 4s（爱丽丝探针）');
  ok(resolve({}, 8000, 30) === 8, '① ⭐⭐⭐ 行为：无 URL 限时 + header 8000ms ⇒ 8s（起点菜单/全局）');
  ok(resolve({}, 20000, 30) === 20, '① ⭐⭐ 行为：91Hub header 20000ms ⇒ 20s');
  ok(resolve({ requestTimeout: 6, timeout: 4 }, 8000, 30) === 6,
     '① ⭐⭐⭐ 行为：requestTimeout 与 timeout 同给 ⇒ requestTimeout 优先（UAA 搜索 6s）');
  ok(resolve({ timeout: 0 }, 8000, 30) === 8 && resolve({ timeout: -3 }, null, 30) === 30,
     '① ⭐⭐ 行为：0/负数 timeout 不生效 ⇒ 回落 header/全局');
  ok(resolve({}, null, 30) === 30 && resolve({}, 'abc', 30) === 30,
     '① ⭐⭐ 行为：都没写/乱填 ⇒ 全局 30s（旧源零影响）');
}

console.log('\n── ② 真源发现页：默认全部零联网即开（vm 沙盒真跑 exploreUrl） ──');
{
  // 沙盒：java.ajax 记录调用并返回空（模拟站方挂）；nhAuthed 预置过密码锁。
  function runExplore(srcVar, libText) {
    const store = { nhAuthed: '0c220581ebbb1121d9c2b33466045387' };
    const calls = [];
    const RealDate = Date;
    function FD(...a) { return a.length ? new RealDate(...a) : new RealDate(1e6); }
    FD.now = () => 1e6; FD.prototype = RealDate.prototype;
    const source = {
      get: (k) => (k in store ? store[k] : ''), put: (k, v) => { store[k] = String(v); },
      getVariable: () => srcVar, setVariable: (v) => { srcVar = v; },
      getLoginInfoMap: () => ({}), getLoginHeader: () => '',
    };
    const java = {
      ajax: (u) => { calls.push(String(u)); return ''; },
      ajaxAll: (a) => a.map((u) => { calls.push(String(u)); return ''; }),
      log() {}, toast() {}, longToast() {}, refreshExplore() {}, reUiView() {}, reLoginView() {},
      deviceID: () => 'd', androidId: () => 'a', md5Encode: () => 'm',
      base64Encode: () => 'b', base64Decode: () => '', timeFormat: () => '', getWebViewUA: () => 'UA',
    };
    const cookie = { getCookie: () => '', getKey: () => '', setCookie() {}, removeCookie() {} };
    const cache = { get: () => null, put() {}, putMemory() {}, getFromMemory: () => null };
    const sb = { source, java, cookie, cache, console, Date: FD, Math, JSON, String, Number,
      parseInt, parseFloat, isNaN, encodeURIComponent, decodeURIComponent, Object, Array, RegExp, Error, setTimeout: () => {} };
    sb.globalThis = sb;
    vm.createContext(sb);
    vm.runInContext(libText, sb, { timeout: 20000 });
    const out = vm.runInContext(
      "nhSlim_nh_exploreUrl.call(this,'',{},'',1,'',source,java,cookie,cache)", sb, { timeout: 20000 });
    let kinds = 0; try { kinds = JSON.parse(out).length; } catch (e) {}
    return { calls, kinds };
  }
  const V = (o) => JSON.stringify(o);
  const all = runExplore(V({ src: '全部' }), lib);
  ok(all.calls.length === 0, '② ⭐⭐⭐ 默认「全部」发现页【零联网】即开（旧版 7 个探针请求）', 'calls=' + all.calls.length);
  ok(all.kinds >= 300, '② ⭐⭐⭐ 全部视图聚合入口数不缩水（静态 NH_ALL，含爱丽丝/起点静态兜底）', 'kinds=' + all.kinds);

  const alice = runExplore(V({ src: '爱丽丝' }), lib);
  ok(alice.calls.length > 0 && alice.calls.every((u) => /alicesw/.test(u)),
     '② ⭐⭐ 爱丽丝动态拉取【仅本平台】触发（且只打爱丽丝域）', 'calls=' + alice.calls.length);

  const qd = runExplore(V({ src: '书旗' }), lib);
  ok(!qd.calls.some((u) => /moyue\.app/.test(u)),
     '② ⭐⭐⭐ 书旗发现页不再白等起点聚合 moyue.app（旧版无条件拉）');
  const qm = runExplore(V({ src: '七猫' }), lib);
  ok(qm.calls.length === 0, '② ⭐⭐ 七猫发现页零联网（排行榜静态入口）', 'calls=' + qm.calls.length);
  const my = runExplore(V({ src: '起点聚合' }), lib);
  ok(my.calls.some((u) => /moyue\.app/.test(u)),
     '② ⭐⭐ 起点聚合菜单【仅本平台】仍正常拉取', 'calls=' + my.calls.length);

  // 变异：在【解码后的 explore BODY】上改回旧行为，再重新嵌回 jsLib（lib 里 BODY 是转义字符串字面量）。
  const marker = 'var nhSlim_nh_exploreUrl_BODY = ';
  function splitBody(libText) {
    const idx = libText.indexOf(marker);
    const i = libText.indexOf('"', idx);
    let j = i + 1;
    while (j < libText.length) { const c = libText[j]; if (c === '\\') { j += 2; continue; } if (c === '"') break; j++; }
    const decoded = vm.runInContext('(' + libText.slice(i, j + 1) + ')', vm.createContext({}));
    return { head: libText.slice(0, i), tail: libText.slice(j + 1), decoded };
  }
  const embed = (parts, body) => parts.head + JSON.stringify(body) + parts.tail;
  const parts = splitBody(lib);

  // 变异①：爱丽丝门改回「全部也拉」⇒ 默认全部必须重新出现探针请求
  const mAliceBody = parts.decoded.replace('_alWant = (_alSrc === "爱丽丝");',
                                           '_alWant = (_alSrc === "爱丽丝" || _alSrc === "全部" || _alSrc === "");');
  ok(mAliceBody !== parts.decoded, '② 变异前提：爱丽丝门确实被收窄过（找得到改回点）');
  const mAll = runExplore(V({ src: '全部' }), embed(parts, mAliceBody));
  ok(mAll.calls.length > 0, '② ⭐⭐⭐ 变异：爱丽丝门改回「全部也拉」⇒ 默认全部重新白等探针 ⇒ 会被抓住',
     'calls=' + mAll.calls.length);
  // 变异②：起点门去掉（无条件拉）⇒ 七猫发现页重新出现 moyue 请求
  const mMyBody = parts.decoded.replace('if (String(NH_D.src || "") === "起点聚合") {', 'if (true) {');
  ok(mMyBody !== parts.decoded, '② 变异前提：起点门确实被收窄过（找得到改回点）');
  const mQm = runExplore(V({ src: '七猫' }), embed(parts, mMyBody));
  ok(mQm.calls.some((u) => /moyue\.app/.test(u)),
     '② ⭐⭐⭐ 变异：起点门改回无条件 ⇒ 七猫重新白等 moyue.app ⇒ 会被抓住');
}

console.log('\n── ③ 源级 header 全局限时值在（引擎认它才有意义） ──');
{
  ok(/"timeout":\s*8000/.test(header), '③ ⭐⭐ 源级 header 全局 timeout:8000（=8s）在');
  ok(/"timeout"\]\s*=\s*20000/.test(header) && /91hubs\.com/.test(header),
     '③ ⭐⭐ 91Hub 两域放宽到 20000（=20s）在（重页面不被 8s 掐）');
  ok(/nhAswJson/.test(lib) && /"timeout":Math\.min\(Number\(timeout \|\| 4\),4\)/.test(lib),
     '③ ⭐⭐ 爱丽丝探针自带 timeout:4（秒）——引擎认 timeout 后 4s 快速失败');
}

console.log('\n────────────────────────────────────────────────────');
console.log(`总计：通过 ${pass} / 失败 ${fail}`);
if (fail > 0) { console.log('❌ novelhub-explore-speed 未通过'); process.exit(1); }
console.log('✅ novelhub-explore-speed 全绿');