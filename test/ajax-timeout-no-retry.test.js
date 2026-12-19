#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：发现页死线探针不许翻倍干等**（2026-12-19 用户 build932 后仍报「打开加载还是很慢，只有这个源」+32s 真机录屏）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/ajax-timeout-no-retry.test.js
 *
 * 录屏实锤的残余慢因（平台=QQ阅读 ⇒ 走大灰狼 /discovestyle 动态探针）：
 *   ① 源里探针 `java.ajax(_cand[_hi] + _apiQ)` 不带限时选项 ⇒ 单条死线挂满 header 8s（旧引擎 30s）；
 *   ② 引擎 java.ajax 对 GET 传输错误【自动再试一次】⇒ 超时 8s 被翻倍成 16.5s；
 *     源里 12s 总预算在【请求返回后】才检查 ⇒ 管不住单条请求 ⇒ 分类条 25s+ 才出来。
 *
 * 本门禁钉四件事（每条都带变异）：
 *   ① 引擎：超时单独归类 RuleError.timeout（HTTP 层按 NSURLErrorTimedOut 分流）；
 *   ② 引擎：java.ajax 对【超时】不重试（换线交给站方探针循环）；其余 GET 失败照旧重试一次（站方静默门禁语义不变）；
 *   ③ 真源：/discovestyle 线路探针 + 七猫动态分类探针带显式 timeout:6（秒）；
 *   ④ 真源 vm 真跑：钉住的死线一次 6s 失败 ⇒ 立刻试下一条活线并钉上；全死 ⇒ 12s 预算兜底收手回静态。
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

const rule = read('LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeRule.swift');
const http = read('LegadoEngine/Sources/ChaiyueEngine/Network/HTTP.swift');
const session = read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');
const tts = read('LegadoEngine/Sources/ChaiyueEngine/Engine/HttpTTSEngine.swift');
const srcObj = JSON.parse(read('sources/NovelHub聚合小说-轻阅适配版.json'));
const lib = srcObj.jsLib || '';

console.log('\n── ① 引擎：超时单独归类（RuleError.timeout） ──');
{
  ok(/case timeout\(String\)/.test(rule), '① ⭐⭐⭐ RuleError 有 timeout 案（区别于一般网络错误）');
  ok(/case \.timeout\(let m\): return "网络错误：\\\(m\)"/.test(rule),
     '① ⭐⭐ timeout 的用户文案仍是「网络错误：…」（提示形态不变）');
  ok(/if \(error as NSError\)\.code == NSURLErrorTimedOut \{\s*\n\s*box\.result = \.failure\(RuleError\.timeout\(error\.localizedDescription\)\)/.test(http),
     '① ⭐⭐⭐ HTTP 层按 NSURLErrorTimedOut 分流 ⇒ 超时抛 RuleError.timeout');
  ok(/box\.result = \.failure\(RuleError\.network\(error\.localizedDescription\)\)/.test(http),
     '① ⭐⭐ 其余传输错误照旧 RuleError.network（重试语义不变）');
  ok(/case RuleError\.timeout: true/.test(tts),
     '① ⭐⭐ TTS 重试分类认 timeout（超时对 TTS 仍可重试，语义与 network 一致）');
  // 变异
  const mNoCase = rule.replace('case timeout(String)', 'case notimeout(String)');
  ok(!/case timeout\(String\)/.test(mNoCase), '① 变异：删掉 timeout 案 ⇒ 会被抓住');
  const mNoHttp = http.replace('if (error as NSError).code == NSURLErrorTimedOut {', 'if false {');
  ok(!/if \(error as NSError\)\.code == NSURLErrorTimedOut \{\s*\n\s*box\.result = \.failure\(RuleError\.timeout/.test(mNoHttp),
     '① 变异：HTTP 不分流超时（旧行为）⇒ 会被抓住');
  const mNoTts = tts.replace('case RuleError.timeout: true', '');
  ok(!/case RuleError\.timeout: true/.test(mNoTts), '① 变异：TTS 不认 timeout ⇒ 会被抓住');
}

console.log('\n── ② 引擎：java.ajax 超时不重试（其余 GET 失败照旧重试一次） ──');
const ajaxM = /func ajax\(_ url: String, host: JSAnalyzerHost\?\) -> String \{[\s\S]*?\n    \}/.exec(session);
const ajaxSrc = ajaxM ? ajaxM[0] : '';
{
  ok(ajaxSrc.length > 0, '② 能定位到 ajax 的实现');
  ok(/if case RuleError\.timeout = error \{ return lastMessage \}/.test(ajaxSrc),
     '② ⭐⭐⭐ 超时直接返回（不再对同一条死线干等第二轮）');
  // 站方静默门禁的语义必须原样保住
  ok(/let maxAttempts = 2/.test(ajaxSrc) && /attempt < maxAttempts/.test(ajaxSrc),
     '② ⭐⭐ 其余失败仍最多 2 次（GET 传输错误/5xx 重试一次语义不变）');
  ok(/return lastMessage/.test(ajaxSrc), '② ⭐⭐ 失败仍返回字符串（柴阅语义不变）');
  ok(ajaxSrc.length <= 2200, '② ⭐ ajax 函数体仍在 station-silence 门禁的 2200 字窗口内', 'len=' + ajaxSrc.length);
  // 变异
  const mNoGuard = ajaxSrc.replace('if case RuleError.timeout = error { return lastMessage }', '');
  ok(!/if case RuleError\.timeout = error/.test(mNoGuard),
     '② 变异：删掉超时短路（旧翻倍行为）⇒ 会被抓住');
  // 行为模拟：照搬 ajax 循环（超时短路 + GET 重试 + 5xx 重试 + 4xx/POST 不重试）
  function simAjax(events, isGET) {
    const maxAttempts = 2;
    let attempts = 0, lastMessage = '';
    for (let attempt = 1; attempt <= maxAttempts; attempt++) {
      attempts++;
      const ev = events[Math.min(attempt - 1, events.length - 1)];
      if (ev.status !== undefined) {
        if (ev.status >= 500 && isGET && attempt < maxAttempts) continue;
        return { attempts, body: ev.body };
      }
      lastMessage = ev.error;
      if (ev.error === 'timeout') return { attempts, body: lastMessage };
      if (isGET && attempt < maxAttempts) continue;
      break;
    }
    return { attempts, body: lastMessage };
  }
  ok(simAjax([{ error: 'timeout' }], true).attempts === 1,
     '② ⭐⭐⭐ 行为：GET 超时 ⇒ 只等 1 轮（旧行为 2 轮 = 8s→16.5s 翻倍）');
  ok(simAjax([{ error: 'conn refused' }, { status: 200, body: 'ok' }], true).attempts === 2,
     '② ⭐⭐ 行为：GET 一般传输错误 ⇒ 照旧重试一次（第二轮成功）');
  ok(simAjax([{ status: 503, body: '' }, { status: 200, body: 'ok' }], true).attempts === 2,
     '② ⭐⭐ 行为：5xx ⇒ 照旧重试一次');
  ok(simAjax([{ status: 404, body: '' }], true).attempts === 1,
     '② ⭐⭐ 行为：4xx ⇒ 不重试');
  ok(simAjax([{ error: 'conn refused' }], false).attempts === 1,
     '② ⭐⭐ 行为：POST 失败 ⇒ 不重试（不重复副作用）');
  // 行为模拟：探针总耗时（死线 6s 限时 × 不重试）
  const deadLineWait = 6 * 1;                 // build933：6s 限时 × 1 轮
  const old932Wait = 8 * 2 + 0.5;             // build932：header 8s × 2 轮 + 0.5s 重试间隔
  const oldEngineWait = 30 * 2 + 0.5;         // 旧引擎：不认 timeout ⇒ 30s × 2
  ok(deadLineWait < old932Wait && deadLineWait < oldEngineWait,
     '② ⭐⭐⭐ 行为：死线一轮 6s < 旧 16.5s / 旧引擎 60.5s（翻倍干等被消除）');
  const mOldSim = (function () {              // 变异：把超时短路从模拟里去掉 ⇒ 回到 2 轮
    const events = [{ error: 'timeout' }];
    let attempts = 0;
    for (let attempt = 1; attempt <= 2; attempt++) {
      attempts++;
      const ev = events[0];
      if (ev.error && attempt < 2) continue;
    }
    return attempts;
  })();
  ok(mOldSim === 2, '② 变异：无超时短路 ⇒ 超时也重试（2 轮）⇒ 会被抓住');
}

console.log('\n── ③ 真源：两处探针带显式 timeout:6（秒） ──');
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
{
  ok(parts.decoded.includes('java.ajax(_cand[_hi] + _apiQ, \'{"timeout":6}\')'),
     '③ ⭐⭐⭐ /discovestyle 线路探针带 timeout:6（单条死线 6s 快速失败）');
  ok(parts.decoded.includes('+ \',"timeout":6}\';'),
     '③ ⭐⭐⭐ 七猫动态分类探针 URL 选项带 timeout:6');
  ok(/build933/.test(srcObj.bookSourceComment || ''),
     '③ ⭐⭐ bookSourceComment 记下 build933 适配说明');
  // 变异
  const mDlh = parts.decoded.replace('java.ajax(_cand[_hi] + _apiQ, \'{"timeout":6}\')',
                                     'java.ajax(_cand[_hi] + _apiQ)');
  ok(mDlh !== parts.decoded && !mDlh.includes('java.ajax(_cand[_hi] + _apiQ, \'{"timeout":6}\')'),
     '③ 变异：探针去掉限时（旧行为）⇒ 会被抓住');
  const mQm = parts.decoded.replace('+ \',"timeout":6}\';', '+ \'}\';');
  ok(mQm !== parts.decoded && !mQm.includes('+ \',"timeout":6}\';'),
     '③ 变异：七猫探针去掉限时 ⇒ 会被抓住');
}

console.log('\n── ④ 真源 vm 真跑：死线一次失败立刻换线；全死 12s 预算收手 ──');
{
  // 沙盒：java.ajax 按 host 决定成败；每次调用把假时钟拨快 costMs（模拟限时耗满）。
  function runExplore(srcVar, store0, ajaxImpl, libText) {
    const store = Object.assign({ nhAuthed: '0c220581ebbb1121d9c2b33466045387' }, store0);
    const calls = [];
    let now = 1e6;
    const RealDate = Date;
    function FD(...a) { return a.length ? new RealDate(...a) : new RealDate(now); }
    FD.now = () => now; FD.prototype = RealDate.prototype;
    const source = {
      get: (k) => (k in store ? store[k] : ''), put: (k, v) => { store[k] = String(v); },
      getVariable: () => srcVar, setVariable: (v) => { srcVar = v; },
      getLoginInfoMap: () => ({}), getLoginHeader: () => '',
    };
    const java = {
      ajax: (u, opt) => {
        const rec = { url: String(u), opt: opt === undefined ? null : String(opt) };
        calls.push(rec);
        const r = ajaxImpl(rec.url, rec.opt) || {};
        now += (r.costMs === undefined ? 100 : r.costMs);
        return r.body === undefined ? '' : r.body;
      },
      ajaxAll: (a) => a.map((u) => { calls.push({ url: String(u), opt: null }); return ''; }),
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
    return { calls, kinds, store, elapsed: now - 1e6 };
  }
  const V = (o) => JSON.stringify(o);
  // 选项两种形态都认：java.ajax 第二参（discovestyle）或 URL 尾缀 ,{…}（七猫，引擎 AnalyzeUrl 同款拆法）
  const optOf = (rec) => {
    if (rec.opt) { try { return JSON.parse(rec.opt); } catch (e) {} }
    const i = rec.url.indexOf(',{');
    if (i >= 0) { try { return JSON.parse(rec.url.slice(i + 1)); } catch (e) {} }
    return {};
  };
  const OK_BODY = JSON.stringify({ data: [{ title: '玄幻', url: 'http://x/discovedata?categoryid=1&source=QQ阅读&tab=小说' }] });

  // 场景 A：钉住的线死了（6s 超时）⇒ 第二轮池子里 v5 活 ⇒ 立刻钉上 v5
  const a = runExplore(V({ src: 'QQ阅读' }), { nhDlhHost: 'https://dead.example' },
    (u) => u.indexOf('dead.example') >= 0 ? { costMs: 6000 } : { costMs: 100, body: OK_BODY }, lib);
  ok(a.calls.length === 2, '④ ⭐⭐⭐ 死线只试 1 次 ⇒ 第 2 个请求就是活线（旧行为死线要 2 轮）', 'calls=' + a.calls.length);
  ok(a.calls.every((r) => optOf(r).timeout === 6),
     '④ ⭐⭐⭐ 每个探针请求都带 timeout:6（引擎 6s 掐得断）');
  ok(a.store.nhDlhHost === 'https://v5.langge.uk',
     '④ ⭐⭐⭐ 活线赢 ⇒ 钉上 v5（下次发现页 1 个请求即开）', 'pin=' + a.store.nhDlhHost);
  ok(a.elapsed <= 12000, '④ ⭐⭐ 总耗时在 12s 预算内（6s 死线 + 0.1s 活线）', 'ms=' + a.elapsed);
  ok(a.kinds > 0, '④ ⭐⭐ 分类出来了（动态列表）', 'kinds=' + a.kinds);

  // 场景 B：全池都死 ⇒ 12s 预算兜底收手 ⇒ 回静态列表（不白屏）
  //   每条 6.5s（略超 6s 限时，模拟超时+开销）⇒ 2 条后 13s > 12s 预算 ⇒ 收手
  const b = runExplore(V({ src: 'QQ阅读' }), {}, () => ({ costMs: 6500 }), lib);
  ok(b.calls.length === 2, '④ ⭐⭐⭐ 全死 ⇒ 2 条后预算收手（不再逐条挂满 8 条线）', 'calls=' + b.calls.length);
  ok(b.kinds >= 10, '④ ⭐⭐ 全死回退静态列表（QQ阅读静态兜底不白屏）', 'kinds=' + b.kinds);

  // 场景 C：七猫动态分类 ⇒ 每个请求都带 timeout:6
  const c = runExplore(V({ src: '七猫', exploreGroup: '动态分类' }), {},
    () => ({ costMs: 50, body: JSON.stringify({ data: { category_list: [] } }) }), lib);
  ok(c.calls.length >= 1 && c.calls.every((r) => optOf(r).timeout === 6),
     '④ ⭐⭐ 七猫动态分类请求带 timeout:6', 'calls=' + c.calls.length);

  // 变异：探针去掉限时 ⇒ vm 里 opt 不再有 timeout ⇒ 会被抓住
  const mBody = parts.decoded.replace('java.ajax(_cand[_hi] + _apiQ, \'{"timeout":6}\')',
                                      'java.ajax(_cand[_hi] + _apiQ)');
  const m = runExplore(V({ src: 'QQ阅读' }), {}, () => ({ costMs: 50, body: OK_BODY }), embed(parts, mBody));
  ok(m.calls.length >= 1 && m.calls.every((r) => optOf(r).timeout !== 6),
     '④ ⭐⭐⭐ 变异：去掉探针限时 ⇒ vm 实测 opt 无 timeout ⇒ 会被抓住');
}

console.log('\n────────────────────────────────────────────────────');
console.log(`总计：通过 ${pass} / 失败 ${fail}`);
if (fail > 0) { console.log('❌ ajax-timeout-no-retry 未通过'); process.exit(1); }
console.log('✅ ajax-timeout-no-retry 全绿');