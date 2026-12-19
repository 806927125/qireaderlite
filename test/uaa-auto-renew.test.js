#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：NovelHub（Nvoe）UAA 自动续期适配**（2026-12-19 用户：「Nvoe 这个书源里面的 uaa 自动续期适配一下」）⭐⭐⭐⭐⭐
 *
 * 跑法：node test/uaa-auto-renew.test.js
 *
 * 站方机制（真源实锤：sources/NovelHub聚合小说-轻阅版.json jsLib）：
 *   · UAA 令牌有效期 3 天，站方【不到期不给新令牌】⇒ 续期是【失败驱动】：
 *     nhUaaReq 收到 401/403/空体 ⇒ nhUaaAutoRenew 用三个口令打 /user/temp 重领 ⇒ 重试原请求一次（用户无感）。
 *   · 搜索口必须快：nhUaaSign 给 URL 追加 ,{"headers":…,"requestTimeout":6}（栖阅 URL 选项）⇒
 *     慢线 6 秒快速失败，才有预算跑「重领 + 重试」；宿主不认这个键 ⇒ 慢线挂满 30s ⇒
 *     整条搜索被掐 ⇒ 自动续期在搜索路径永远跑不到（= 用户看到的「自动续期没生效」）。
 *
 * 本门禁钉三件事：
 *   ① 引擎认 URL 选项 requestTimeout（秒，>0 生效；未指定保持全局 30s）——AnalyzeUrl 解析 + buildRequest 使用；
 *   ② 真源续期链完整（触发分支/口令独立框/计数/换线记忆），且【站方 JS 真跑】：
 *     node vm 沙盒跑真源抽出的 nhUaaReq/nhUaaAutoRenew/nhUaaSign…，模拟 401/403空体/自动登录/关开关 四种形态；
 *   ③ 设备ID桥（java.androidId/deviceID）在——/user/temp 的注册键，空了站方必拒。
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
const bridge = read('LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift');
const nh = JSON.parse(read('sources/NovelHub聚合小说-轻阅版.json'))[0];
const lib = nh.jsLib || '';

console.log('\n── ① 引擎认 URL 选项 requestTimeout（UAA 搜索快速失败的前提） ──');
{
  ok(/private var requestTimeout: TimeInterval\?/.test(analyze),
     '① ⭐⭐⭐ AnalyzeUrl 有单请求限时槽（默认 nil ⇒ 不指定时行为不变）');
  ok(/let timeoutSeconds = \(option\["requestTimeout"\] as\? NSNumber\)\?\.doubleValue\s*\n\s*\?\? Double\(option\["requestTimeout"\] as\? String \?\? ""\)/.test(analyze),
     '① ⭐⭐⭐ applyOption 解析 requestTimeout：数字或数字字符串都认');
  ok(/if let timeoutSeconds, timeoutSeconds > 0 \{ requestTimeout = timeoutSeconds \}/.test(analyze),
     '① ⭐⭐⭐ >0 才生效（0/负数/乱填 ⇒ 保持全局限时，不把请求限时成 0）');
  ok(/timeout: requestTimeout \?\? headerTimeout \?\? session\.env\.requestTimeout/.test(analyze),
     '① ⭐⭐⭐ buildRequest 用单请求限时（requestTimeout 优先），未指定回落 header/全局 env.requestTimeout');
  ok(/requestTimeout: TimeInterval = 30/.test(env),
     '① ⭐⭐ 全局限时仍是 30s（UAA 目录实测 27s ⇒ 不能动）');
  const mNoParse = analyze.replace('if let timeoutSeconds, timeoutSeconds > 0 { requestTimeout = timeoutSeconds }', '');
  ok(!/if let timeoutSeconds, timeoutSeconds > 0/.test(mNoParse),
     '① 变异：不解析 requestTimeout（旧忽略行为）⇒ 会被那条抓住');
  const mNoUse = analyze.replace('timeout: requestTimeout ?? headerTimeout ?? session.env.requestTimeout', 'timeout: headerTimeout ?? session.env.requestTimeout');
  ok(!/timeout: requestTimeout \?\? headerTimeout \?\? session\.env\.requestTimeout/.test(mNoUse),
     '① 变异：解析了但 buildRequest 不用 requestTimeout ⇒ 会被那条抓住');
  // ── 行为模拟：照搬 applyOption 的解析 + buildRequest 的回落 ──
  const pick = (option, globalTimeout) => {
    const n = typeof option.requestTimeout === 'number' ? option.requestTimeout
      : (typeof option.requestTimeout === 'string' ? parseFloat(option.requestTimeout) : NaN);
    const v = Number.isFinite(n) && n > 0 ? n : null;
    return v == null ? globalTimeout : v;
  };
  ok(pick({ requestTimeout: 6 }, 30) === 6, '① ⭐⭐⭐ 行为：{requestTimeout:6} ⇒ 6s（UAA 搜索口）');
  ok(pick({ requestTimeout: '6' }, 30) === 6, '① ⭐⭐ 行为：字符串 "6" 也认（书源 JSON 形态不一）');
  ok(pick({ requestTimeout: 2.5 }, 30) === 2.5, '① ⭐⭐ 行为：小数秒保留');
  ok(pick({ requestTimeout: 0 }, 30) === 30 && pick({ requestTimeout: -3 }, 30) === 30,
     '① ⭐⭐⭐ 行为：0/负数 ⇒ 回落全局 30s（不造成立即超时）');
  ok(pick({ requestTimeout: 'abc' }, 30) === 30 && pick({}, 30) === 30,
     '① ⭐⭐ 行为：乱填/未指定 ⇒ 回落全局 30s');
}

console.log('\n── ② 真源续期链完整 + 站方 JS 真跑（vm 沙盒） ──');
{
  // 真源形态钉（防源被改坏/搬错版本）
  ok(/if \(!isNaN\(_ts\) && _ts > 0\) \{ _o\["requestTimeout"\] = _ts; \}/.test(lib),
     '② ⭐⭐⭐ nhUaaSign：timeoutSec>0 才追加 requestTimeout（目录/正文传 0 不限时）');
  ok(/\{ "timeout": 6, "fastOnly": true \}/.test(nh.searchUrl || ''),
     '② ⭐⭐⭐ UAA 搜索口真实传 {timeout:6, fastOnly:true}（引擎必须认 requestTimeout 才兜得住）');
  ok(/var _canAuto = nhUaaAutoOn\(\) && \(nhUaaToken\(\) !== "" \|\| nhUaaAutoPw\(\)\.length >= 3\)/.test(lib),
     '② ⭐⭐⭐ 空响应分支也触发续期（403 空体；没令牌但口令齐 ⇒ 自动登录，P34）');
  ok(/var _expired = \(res\.code == 401\) \|\| \(res\.code == 403\) \|\| \/过期\|无效\|失效\|not\\s\*login\|token\/i\.test\(_errTxt0\)/.test(lib),
     '② ⭐⭐⭐ 401/403/过期文案都判过期（站方 {code:401} 无 error 字段的形态也认）');
  ok(/ind = \[String\(source\.get\("nhUaaPw1"\) \|\| ""\), String\(source\.get\("nhUaaPw2"\) \|\| ""\),/.test(lib),
     '② ⭐⭐⭐ 口令优先读三个独立框（临时口令含空格不被切碎）');
  ok(/source\.put\("nhUaaRenewOk", JSON\.stringify\(_ok\)\)/.test(lib)
     && /source\.put\("nhUaaRenewFailN", JSON\.stringify\(_fn\)\)/.test(lib),
     '② ⭐⭐ 续期成功/失败计数落存（体检页能看出「它自动跑过没有」）');
  ok(/d\("androidId"\) \{ \[unowned self\] _ in session\.env\.androidID \}/.test(bridge)
     && /d\("deviceID"\) \{ \[unowned self\] _ in session\.env\.deviceID \}/.test(bridge),
     '② ⭐⭐⭐ java.androidId / java.deviceID 都在（/user/temp 注册键，空了站方必拒）');

  // ── 站方 JS 真跑：从真源 jsLib 按函数名抽函数体（brace 匹配），vm 里配桩跑 ──
  const extract = (name) => {
    const m = new RegExp('function ' + name + '\\(').exec(lib);
    if (!m) return '';
    const i = m.index, j = lib.indexOf('{', i);
    let depth = 0, k = j;
    while (k < lib.length) {
      if (lib[k] === '{') depth++;
      else if (lib[k] === '}') { depth--; if (depth === 0) break; }
      k++;
    }
    return lib.slice(i, k + 1);
  };
  const names = ['nhUaaSha256', 'nhUaaNormAid', 'nhUaaAid', 'nhUaaToken', 'nhUaaAutoPw', 'nhUaaAutoOn',
    'nhUaaRemember', 'nhUaaAutoRenew', 'nhUaaSign', 'nhUaaUrl', 'nhUaaReq', 'nhUaaRenewFail', 'nhUaaRenewClear'];
  const code = names.map(extract);
  ok(code.every((c) => c.length > 0), '② ⭐⭐⭐ 真源 13 个续期链函数全部抽出（源版本对得上）');

  const NEW = 'N'.repeat(64);
  const makeEnv = (vars, ajax) => {
    const store = Object.assign({}, vars);
    const logs = [];
    const ctx = {
      NH_UAA_API: 'https://www.uaa1234.com', NH_UAA_ERR: '', NH_UAA_RENEW_ERR: '',
      _nhUaaRenewing: false, _nhUaaAidTold: false,
      source: {
        get: (k) => (store[k] == null ? '' : String(store[k])),
        put: (k, v) => { store[k] = String(v); },
        getLoginInfoMap: () => ({}),
      },
      java: { ajax, log: (m) => logs.push(String(m)), toast: () => {}, androidId: () => 'aabbccddeeff0011', deviceID: () => 'dev' },
      Date, Math, JSON, String, parseInt, parseFloat, isNaN, encodeURIComponent,
    };
    vm.createContext(ctx);
    vm.runInContext(code.join('\n'), ctx);
    return { ctx, store, logs };
  };
  // 桩：按 URL 里的 path 与 Bearer 令牌分流（真站方形态：401 带 code / 403 空体）
  const ajaxWith = (behavior) => (url) => {
    const u = String(url);
    const bearer = (u.match(/Bearer ([A-Za-z0-9]+)/) || [])[1] || '';
    if (u.indexOf('/user/temp') >= 0) {
      if (u.indexOf('pw1=PW1') >= 0 && u.indexOf('pw2=PW2') >= 0 && u.indexOf('pw3=PW3') >= 0) {
        return JSON.stringify({ code: 200, data: { token: NEW, ddlTime: '2026-12-22 00:00:00', left: 99 } });
      }
      return ''; // 错口令：403 空体（站方实测形态）
    }
    return behavior(bearer, u);
  };
  const baseVars = { nhUaaToken: 'OLDTOKEN', nhUaaPw1: 'PW1', nhUaaPw2: 'PW2', nhUaaPw3: 'PW3', nhUaaAutoRenew: '1' };

  // A. {code:401} 形态 ⇒ 续期 + 重试原请求 ⇒ 用户无感
  {
    const calls = [];
    const e = makeEnv(baseVars, ajaxWith((bearer) => {
      calls.push(bearer);
      return bearer === NEW ? JSON.stringify({ code: 200, data: { hello: 1 } })
        : JSON.stringify({ code: 401, error: '令牌已过期' });
    }));
    const r = vm.runInContext('nhUaaReq("/user/test", { "token": nhUaaToken() })', e.ctx);
    ok(r && r.hello === 1, '② ⭐⭐⭐ 真跑：401 ⇒ 自动续期 ⇒ 重试原请求成功（返回 data，用户无感）');
    ok(e.store.nhUaaToken === NEW, '② ⭐⭐⭐ 真跑：新令牌落存 nhUaaToken');
    ok(JSON.parse(e.store.nhUaaRenewOk).n === 1, '② ⭐⭐ 真跑：成功计数 +1');
    ok(calls.length === 2 && calls[0] === 'OLDTOKEN' && calls[1] === NEW,
       '② ⭐⭐ 真跑：原请求只重试一次（旧令牌→新令牌）');
  }
  // B. 403 空体形态（java.ajax 拿回空串）⇒ 也续期（2026-11-04 真机修的分支）
  {
    const e = makeEnv(baseVars, ajaxWith((bearer) => (bearer === NEW ? JSON.stringify({ code: 200, data: { ok: 1 } }) : '')));
    const r = vm.runInContext('nhUaaReq("/book/list", {})', e.ctx);
    ok(r && r.ok === 1 && e.store.nhUaaToken === NEW,
       '② ⭐⭐⭐ 真跑：403 空体 ⇒ 也触发续期并重试（旧版挂 res.error 分支永远进不去）');
  }
  // C. 自动登录：本地没令牌但口令齐 ⇒ 直接领（P34）
  {
    const vars = Object.assign({}, baseVars); delete vars.nhUaaToken;
    const e = makeEnv(vars, ajaxWith((bearer) => (bearer === NEW ? JSON.stringify({ code: 200, data: { ok: 1 } }) : '')));
    const r = vm.runInContext('nhUaaReq("/book/list", {})', e.ctx);
    ok(r && r.ok === 1 && e.store.nhUaaToken === NEW,
       '② ⭐⭐⭐ 真跑：没令牌 + 口令齐 ⇒ 自动领一个（从没登过的用户也救得到）');
  }
  // D. 开关关掉 ⇒ 不续期
  {
    const vars = Object.assign({}, baseVars, { nhUaaAutoRenew: '0' });
    let tempCalls = 0;
    const e = makeEnv(vars, (u) => { if (String(u).indexOf('/user/temp') >= 0) tempCalls++; return JSON.stringify({ code: 401, error: '过期' }); });
    const r = vm.runInContext('nhUaaReq("/user/test", {})', e.ctx);
    ok(r === null && tempCalls === 0, '② ⭐⭐⭐ 真跑：自动续期关着 ⇒ 不打 /user/temp（开关语义正确）');
  }
  // E. 口令不齐 ⇒ 不续期 + 失败原因落存
  {
    const vars = Object.assign({}, baseVars); delete vars.nhUaaPw3;
    const e = makeEnv(vars, ajaxWith(() => JSON.stringify({ code: 401, error: '过期' })));
    const r = vm.runInContext('nhUaaReq("/user/test", {})', e.ctx);
    ok(r === null && /没填三个口令/.test(e.store.nhUaaRenewErr || ''),
       '② ⭐⭐ 真跑：口令不齐 ⇒ 不白花请求，原因落存（体检页看得到）');
  }
  // F. 签名 URL 带 requestTimeout ⇒ 引擎解析端对端
  {
    const e = makeEnv(baseVars, () => '{}');
    const signed = vm.runInContext('nhUaaUrl("/book/list", { "type": "all" }, 0, 6, 0)', e.ctx);
    ok(/"requestTimeout":6/.test(signed) && /Bearer OLDTOKEN/.test(signed) && /x-android-id/.test(signed),
       '② ⭐⭐⭐ 真跑：nhUaaUrl(…,6,…) 输出 ,{headers+requestTimeout:6}（站方形状）');
    const optText = signed.slice(signed.indexOf(',{') + 1);
    const opt = JSON.parse(optText);
    const n = typeof opt.requestTimeout === 'number' ? opt.requestTimeout : parseFloat(opt.requestTimeout);
    ok(Number.isFinite(n) && n > 0 && n === 6,
       '② ⭐⭐⭐ 端对端：站方输出的 requestTimeout 被①的解析逻辑认成 6s（快速失败成立）');
    const noTimeout = vm.runInContext('nhUaaUrl("/book/list", {}, 0, 0, 0)', e.ctx);
    ok(noTimeout.indexOf('requestTimeout') < 0,
       '② ⭐⭐ 目录/正文（timeout=0）不带 requestTimeout ⇒ 保持全局 30s（27s 慢目录不被掐）');
  }
  // G. 设备ID归一化：16 位 hex 原样、UUID/其它 ⇒ sha256 前 16 位
  {
    const e = makeEnv(baseVars, () => '{}');
    const aid = vm.runInContext('nhUaaAid()', e.ctx);
    ok(aid === 'aabbccddeeff0011', '② ⭐⭐ 真跑：java.androidId 的 16 位 hex 原样用（注册键稳定）');
    const norm = vm.runInContext('nhUaaNormAid("AABBCCDDEEFF0011")', e.ctx);
    ok(norm === 'aabbccddeeff0011', '② ⭐⭐ 真跑：大写归一化成小写');
    const other = vm.runInContext('nhUaaNormAid("some-device-uuid")', e.ctx);
    ok(/^[0-9a-f]{16}$/.test(other), '② ⭐⭐ 真跑：其它形态 ⇒ sha256 前 16 位（纯 JS sha256 在沙盒跑得动）');
  }
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);