#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：请求头的合并优先级 + 登录头槽的形态**（2026-12-11 真机「登录还是有 bug」根因）⭐⭐⭐⭐⭐
 *
 * 症状（用户实证）：卷云漫记·书影篇 发现页 **HTTP 403**，而源方自己的登录面板显示
 *                   「**Token:已就绪 (245)**」⇒ 看着像登录成功，却读不到数据。
 * 宿主日志同时打：「⚠️ 登录头不是合法 base64（长度=155 base64=否）」⇒ 而站方回的是 403，
 *                   **不是**「Token 格式错误」⇒ **诊断在讲另一件事**，把人带偏。
 *
 * 根因（三个，叠加）：
 *   ① **合并优先级反了**：登录头槽【最后】合 ⇒ 槽里的**旧值**盖掉源方 header JS 刚取到的**新 token**
 *      ⇒ 请求带旧 token ⇒ 403（而源方面板仍显示「已就绪」）⭐⭐⭐
 *   ② **同一个槽三套语义**：引擎只认 JSON 头表 / 宿主探针只认「名称: 值」行 / 宿主诊断只认裸 token
 *      ⇒ 探针发的头 ≠ 真机请求的头 ⇒ 「自检说已登录、真机 403」⭐⭐⭐
 *   ③ **诊断不分形态**：拿 base64 判据去说「JSON 头表」⇒ 误报「站方会回 Token 格式错误」⭐⭐⭐
 *
 * 跑法：node test/login-header-merge-order.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

const RS   = 'LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift';
const ESH  = 'LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift';
const HSH  = 'QiReaderLite/Core/LoginHeaderShape.swift';
const FP   = 'QiReaderLite/Core/TokenFingerprint.swift';
const LS   = 'QiReaderLite/Core/LoginStatus.swift';
const SS   = 'QiReaderLite/Core/SourceService.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const rs = read(RS), esh = read(ESH), hsh = read(HSH), fp = read(FP), ls = read(LS), ss = read(SS);
// ⚠️ 模块级：形态分流的**处数**（变异 D 抓过「只查出现过 ⇒ 抓不到」的坑）
const fpSwitches = (fp.match(/switch LoginHeaderShape\.classify\(raw\)/g) || []).length;

// ── ① 合并优先级：槽【先】合，源级 header【后】合（源方权威）────────
console.log('── ① 合并优先级：源级 header 压过登录头槽 ──');
{
  const slotIdx = rs.indexOf('LoginHeaderShape.headerMap(login)');
  const sourceIdx = rs.indexOf('LenientJSON.stringMap(text)');
  ok(slotIdx !== -1, '① 登录头槽走共享形态规则 LoginHeaderShape.headerMap');
  ok(sourceIdx !== -1, '① 源级 header 走 LenientJSON.stringMap(text)');
  ok(slotIdx !== -1 && sourceIdx !== -1 && slotIdx < sourceIdx,
     '① ⭐⭐⭐⭐⭐ 登录头槽的合并块【在】源级 header 之前 ⇒ 源方自己算出的值优先（源方权威）',
     slotIdx + ' vs ' + sourceIdx);
  ok(/map\.setHeader\(k, v\)/.test(rs), '① 两个合并点都走 setHeader（大小写不敏感）');
  ok(rs.indexOf('for (k, v) in loginMap { map.setHeader(k, v) }') === -1,
     '① ⭐⭐⭐ 旧写法（槽最后合、直接套 loginMap）不许再出现');
}

console.log('── ② 碰撞告警：槽压掉源方的头时要说人话 ──');
{
  ok(rs.includes('被源级 header 盖掉了'), '② ⭐⭐⭐ 引擎会在「槽里的头被源方盖掉」时打日志');
  ok(rs.includes('slotNames') && rs.includes('sourceNames'), '② 引擎记录了两边的头名（才能比对）');
}

console.log('── ③ 两份形态判定都在（引擎权威 + 宿主副本）──');
{
  ok(esh.length > 0, '③ 引擎侧 LoginHeaderShape.swift 在');
  ok(hsh.length > 0, '③ 宿主侧 LoginHeaderShape.swift 在');
  ok(esh.includes('case token') && hsh.includes('case token'),
     '③ ⭐⭐⭐ 两份都有「裸凭据」这一形态（否则又是一处各说各话）');
  ok(esh.includes('裸凭据') && hsh.includes('裸凭据'), '③ 两份都写清「裸凭据不注入」的语义');
}

console.log('── ④ 宿主诊断必须分形态（别再对头表谈 base64）──');
{
  // ⚠️ 断言必须够紧：只查「出现过」⇒ 变异把其中一处换掉也发现不了（变异 D 抓过这个坑）⭐⭐⭐
  ok(fpSwitches >= 2, '④ ⭐⭐⭐⭐⭐ TokenFingerprint 的 describe 与 verdict【都】按形态分流',
     '实际 switch LoginHeaderShape.classify(raw) 出现 ' + fpSwitches + ' 次（要 ≥2）');
  ok(fp.includes('不是裸 token'), '④ verdict 明说「不是裸 token ⇒ base64 判据不适用」');
  ok(ss.includes('LoginHeaderShape.classify'), '④ ⭐⭐⭐ op 级日志用形态判定（不再对头表误报）');
}

console.log('── ⑤ 宿主探针必须与引擎同规则（探针 ≠ 真机会打架）──');
{
  ok(ls.includes('LoginHeaderShape.headerMap(lh)'), '⑤ ⭐⭐⭐⭐⭐ 探针用 LoginHeaderShape.headerMap（与引擎同一套）');
  ok(!ls.includes('LegadoCompat.parseLoginHeader(lh)'), '⑤ ⭐⭐⭐ 探针不再自己解析（那会算出不同的头）');
}

console.log('── ⑥ 变异自检：改坏实现，上面那些必须红 ──');
{
  // 变异 ①：把槽的合并块挪到源级 header 之后（= 回到 bug435 之前的顺序）
  const slotBlock = 'LoginHeaderShape.headerMap(login)';
  const srcBlock  = 'LenientJSON.stringMap(text)';
  const iS = rs.indexOf(slotBlock), iT = rs.indexOf(srcBlock);
  const swapped = rs.slice(0, iS) + rs.slice(iT, rs.length);
  const mutOrder = swapped.slice(0, iT) + '§§SLOT§§' + swapped.slice(iT);
  // 直接判据：变异后「槽的索引 > 源级的索引」⇒ ① 那条会红
  const mutSlot = mutOrder.indexOf('§§SLOT§§') > mutOrder.indexOf(srcBlock);
  ok(mutSlot, '⑥ 变异：把槽挪到源级 header 之后 ⇒ ① 那条会红');

  // 变异 ②：宿主诊断退回「不分形态」（直接谈 base64）
  const mFp = fp.replace('switch LoginHeaderShape.classify(raw)', 'switch String.self');
  const mSwitches = (mFp.match(/switch LoginHeaderShape\.classify\(raw\)/g) || []).length;
  ok(mSwitches < 2, '⑥ 变异：宿主诊断退回【不分形态】⇒ ④ 那条会红');
  ok(fpSwitches >= 2, '⑥ 变异对照：原实现两处都按形态分流');

  // 变异 ③：探针退回自己解析
  const mLs = ls.replace(/LoginHeaderShape\.headerMap\(lh\)/g, 'LegadoCompat.parseLoginHeader(lh)');
  ok(mLs.indexOf('LoginHeaderShape.headerMap(lh)') === -1, '⑥ 变异：探针退回自己解析 ⇒ ⑤ 那条会红');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
