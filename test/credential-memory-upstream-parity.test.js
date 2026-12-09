#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ 门禁：凭据记忆必须按【柴阅上游】回退（2026-12-09 用户：「继续搬柴阅，搬搬全」）⭐⭐⭐⭐⭐
 *
 * 背景：我们自己加过一条「凭据记忆通则」（perform() / rawRequest 里往请求头塞回登录头槽的 authorization）。
 *   柴阅上游**没有**这条 ⇒ 它把 token 写进了 loginHeader 槽、又往七猫请求里塞
 *   ⇒ 七猫按空 AUTHORIZATION 算签名 ⇒ 验签失败 ⇒ 发现页 / 目录 / 正文随机空（build435 回归的真凶）。
 * 现在按上游回退：这两处**不许再出现**任何读 / 写 loginHeader 的注入逻辑。
 *
 * 跑法：node test/credential-memory-upstream-parity.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const AU = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift');
const RS = path.join(ROOT, 'LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const au = fs.readFileSync(AU, 'utf8');
const rs = fs.readFileSync(RS, 'utf8');
const NL = String.fromCharCode(10);

console.log('── ① perform() 不许再注入 / 记住 authorization ──');
{
  ok(au.indexOf('session.state.loginHeader') === -1,
     '① ⭐⭐⭐ AnalyzeUrl 里不再读 loginHeader（上游没有凭据记忆）');
  ok(au.indexOf('optionAuthExplicit') === -1,
     '① optionAuthExplicit 已随凭据记忆一起移除');
  ok(au.indexOf('let request0 = buildRequest()') === -1 && au.indexOf('let request = buildRequest()') !== -1,
     '① perform() 回到上游写法（直接 buildRequest）');
}

console.log('── ② rawRequest 不许再注入 / 记住 ──');
{
  ok(rs.indexOf('state.loginHeader = LenientJSON.serialize') === -1,
     '② ⭐⭐⭐ RuleSession 不再往 loginHeader 槽写鉴权头');
  ok(rs.indexOf('isEmptyAuth') === -1, '② 凭据记忆的判空逻辑已删');
  ok(rs.indexOf('loginCapturing') === -1, '② loginCapturing（死代码）已删');
}

console.log('── ③ 保留的差异必须还是「用户要求 + 门禁钉着」那几条 ──');
{
  ok(rs.indexOf('func runLoginScript()') !== -1, '③ 宽松登录（没有 loginUi 的源）保留');
  ok(rs.indexOf('let maxAttempts = 2') !== -1, '③ java.ajax 的非 2xx 日志 + GET 重试保留');
  ok(au.indexOf('guard !response.setCookies.isEmpty else { return }') !== -1,
     '③ cookie 一律写回（修「重启掉登录」）保留');
  ok(au.indexOf('logOutgoingHeaders(request)') !== -1, '③ 真实发出请求头的诊断日志保留');
}

console.log('── ④ 变异：把凭据记忆加回去 ⇒ 上面必须红 ──');
{
  const mAu = au + NL + '        let saved = session.state.loginHeader' + NL;
  ok(mAu.indexOf('session.state.loginHeader') !== -1 && au.indexOf('session.state.loginHeader') === -1,
     '④ 变异：perform() 再读 loginHeader ⇒ ① 那条会红');
  const mRs = rs + NL + '        state.loginHeader = LenientJSON.serialize(map)' + NL;
  ok(mRs.indexOf('state.loginHeader = LenientJSON.serialize') !== -1
     && rs.indexOf('state.loginHeader = LenientJSON.serialize') === -1,
     '④ 变异：rawRequest 再写 loginHeader 槽 ⇒ ② 那条会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
