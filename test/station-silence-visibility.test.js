#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：站方「没给分类」不许静默**（2026-12-04 真机「切到漫画/听书/视频只剩 1 个分类」实证）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **真机症状链**（不是猜，是日志 + 沙盒探站方实证）：
 *   ① 引擎的 java.ajax 拿到非 2xx（站方 503 / 401）⇒ **不抛异常、不记日志**，响应体原样返回
 *   ② 站方 exploreUrl 里 JSON.parse(res) 炸 ⇒ 站方自己的 catch 吞掉 ⇒ style_list 空
 *   ③ 只剩「大灰狼个人中心」⇒ 轻阅判「只解析出 1 个分类」⇒ 用户**分不清**
 *      「站方没开发这个平台」/「站方挂了」/「我们坏了」⭐⭐⭐
 *   （实测：站方对未开发的平台会回一条**空 URL 的提示行**「当前来源暂发现页未开发，敬请期待」，
 *     而适配层原来把它当装饰行**直接丢掉** ⇒ 站方原话到不了用户眼前）
 *
 * 本门禁钉五件事（每条都能被 test/mutation-station-silence-visibility.sh 打红）：
 *   ① 非 2xx 必记日志（状态码 + 响应体开头；**不许夹请求头** ⇒ 凭据不落盘）
 *   ② GET 的失败自动再试一次（5xx / 传输错误；4xx 与 POST 不重试）
 *   ③ **返回值语义不变**：失败仍返回字符串（柴阅语义 ⇒ 站方脚本行为不变）
 *   ④ 适配层把站方装饰行标题收进 titles
 *   ⑤ 宿主把「站方原话」拼进「结果不可信」的提示
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const session = read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');
const analyze = read('LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
const adapter = read('QiReaderLite/Core/ChaiyueKindsAdapter.swift');
const backend = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const m = /func ajax\(_ url: String, host: JSAnalyzerHost\?\) -> String \{[\s\S]{0,2200}?\n    \}/.exec(session);
const ajaxSrc = m ? m[0] : '';

console.log('\n── ① 引擎：非 2xx 必须记日志（不许静默）──');
ok(ajaxSrc.length > 0, '① 能定位到 ajax 的实现');
ok(/res\.status >= 400/.test(ajaxSrc) && /env\.log\([\s\S]{0,200}?HTTP/.test(ajaxSrc),
   '① ⭐ 非 2xx 会记一条日志（状态码 + 响应体开头）');
ok(!/env\.log\([\s\S]{0,200}?headerMap/.test(ajaxSrc),
   '① 日志里不夹请求头（凭据不落盘）');

console.log('\n── ② 引擎：GET 失败自动再试一次（POST 不重试）──');
ok(/let maxAttempts = 2/.test(ajaxSrc), '② ⭐ 最多 2 次（只重试 1 次）');
ok(/attempt < maxAttempts/.test(ajaxSrc) && /continue/.test(ajaxSrc), '② 真的有重试循环');
ok(/isGET/.test(ajaxSrc), '② 重试只落在 GET 上（POST 不重复副作用）');
ok(/res\.status >= 500/.test(ajaxSrc), '② 只有 5xx 才重试（4xx 重试没意义）');
ok(/var isGET: Bool/.test(analyze), '② AnalyzeUrl 暴露 isGET');

console.log('\n── ③ 引擎：返回值语义不变（失败仍返回字符串，不抛）──');
ok(/return lastMessage/.test(ajaxSrc),
   '③ ⭐ 失败仍返回字符串（柴阅语义不变 ⇒ 站方脚本行为不变）');

console.log('\n── ④ 宿主：站方原话要留下并摆到用户眼前 ──');
ok(/var titles: \[String\] = \[\]/.test(adapter), '④ 适配层 Normalized 带 titles');
ok(/out\.titles\.append\(title\)/.test(adapter), '④ ⭐ 装饰行标题被收进 titles');
ok(/"__titles": norm\.titles/.test(backend), '④ 后端把 __titles 放进结果');
ok(/__titles/.test(svc) && /站方原话/.test(svc), '④ 不可信提示里拼上「站方原话」');
// ⚠️ 必须钉在【那条 return 语句本身】上（变异 E 实证：只查「文件里有没有 stationWords」会假绿，
//   因为 \`let stationWords = …\` 就在上面 ⇒ 删掉拼接也照样绿）⭐⭐⭐
const retStmt = /return "只解析出[\s\S]{0,320}?\\\(hint\)"/.exec(svc);
ok(!!retStmt && /stationWords/.test(retStmt[0]),
   '④ ⭐ 「只解析出 …」那条 return 语句里真的拼上了 stationWords');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
