#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：没有 loginUi 的源必须能「网页登录」**（2026-12-04 用户实证）⭐⭐⭐⭐⭐
 *
 * ⚠️⚠️⚠️ **真机症状**：书海阁这类源 loginUi 是空的 ⇒ 面板只说「这个书源没有登录界面」+ 两个诊断按钮
 *   ⇒ **一个登录入口都没有** ⇒ 而这类源的登录恰恰就是「直接进网页」⭐⭐⭐
 *
 * **根因（沙盒读源码实证，不是猜）**：
 *   ① 柴阅的 login(formData:) 在 **formData 为空时直接 return**（还把 loginInfo 清了）⇒ 主「登录」什么都不发生
 *   ② runLogin() 在站方没有 login() 函数时 **throw('Function login not implements!!!')**
 *      ⇒ 而「登录 = 打开网页」的源往往只有一行 java.startBrowser(...) ⇒ 被误伤
 *   ③ 纯 URL 的 loginUrl 当 JS 跑会语法错 ⇒ 必须由宿主直接开浏览器
 *
 * 本门禁钉五件事（每条都能被 test/mutation-web-login-without-ui.sh 打红）：
 *   ① 引擎有「宽松版」runLoginScript（没有 login() 也不抛）
 *   ② WebBook 暴露 public runLoginScript
 *   ③ 后端有 loginRun op 且调 web.runLoginScript()
 *   ④ 服务层有 loginRun(source:)
 *   ⑤ 登录面板：识别「无表单 + 有 loginUrl」、给「打开登录网页」按钮、
 *      纯 URL 走内置浏览器且**推/拉 cookie**、JS 走 loginRun、主「登录」空表单时也转过去
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

const rs = read('LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift');
const wb = read('LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift');
const be = read('QiReaderLite/Core/LegadoEngineBackend.swift');
const svc = read('QiReaderLite/Core/SourceService.swift');
const sheet = read('QiReaderLite/Features/Sources/SourceLoginSheet.swift');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

console.log('\n── ① 引擎：宽松版登录脚本（没有 login() 也不抛）──');
const loose = /func runLoginScript\(\) throws \{[\s\S]{0,700}?\n    \}/.exec(rs);
const looseSrc = loose ? loose[0] : '';
ok(looseSrc.length > 0, '① 引擎有 runLoginScript()');
ok(!/Function login not implements/.test(looseSrc),
   '① ⭐ 宽松版：没有 login() 也不抛（不含 Function login not implements）');
ok(/typeof login=='function'/.test(looseSrc), '① 有 login() 就调');

console.log('\n── ② WebBook：公开出口 ──');
ok(/public func runLoginScript\(\) async throws/.test(wb), '② ⭐ WebBook 暴露 public runLoginScript');
ok(/session\.runLoginScript\(\)/.test(wb), '② 真的转调 session.runLoginScript');

console.log('\n── ③ 后端 op ──');
const runOp = /case "loginRun":[\s\S]{0,800}?\n        case "/.exec(be);
const runOpSrc = runOp ? runOp[0] : '';
ok(runOpSrc.length > 0, '③ 后端有 loginRun op');
ok(/web\.runLoginScript\(\)/.test(runOpSrc),
   '③ ⭐ loginRun 调 web.runLoginScript()（不是 login(formData:)，那个空表单会直接 return）');

console.log('\n── ④ 服务层 ──');
ok(/func loginRun\(source: BookSource\) async throws -> Bool/.test(svc), '④ 服务层有 loginRun(source:)');
ok(/"loginRun"/.test(svc), '④ 服务层真的调 loginRun op');

console.log('\n── ⑤ 登录面板 ──');
ok(/private var hasWebLogin: Bool/.test(sheet), '⑤ 面板识别「无表单 + 有 loginUrl」');
ok(/private var webLoginURL: String\?/.test(sheet) && /private var loginUrlIsJS: Bool/.test(sheet),
   '⑤ 区分纯 URL 与 JS 两种形态');
ok(/private func openWebLogin\(\)/.test(sheet), '⑤ 有 openWebLogin()');
ok(/打开登录网页/.test(sheet), '⑤ ⭐ 面板上有「打开登录网页」按钮');
// ⚠️ 2026-12-11：调用点改成带标签的多行形式（多了 onCookieObserved）⇒ 断言跟着放宽 ⭐⭐⭐
ok(/BrowserPresenter\.shared\.present\(\s*url: url/.test(sheet), '⑤ 纯 URL 走内置浏览器');
ok(/ChaiyueBrowserOverlayBridge\.prepareCookies/.test(sheet)
   && /ChaiyueBrowserOverlayBridge\.collectCookies/.test(sheet),
   '⑤ ⭐ 打开前推 cookie、关闭后拉 cookie（登录态回引擎）');
// ⚠️ 2026-12-11：面板改走**登录服务层**（LoginServicing）⇒ 断言跟着改（意图不变：JS 版走 loginRun op）⭐⭐⭐
ok(/loginService\.runLoginScript\(for: s\)/.test(sheet), '⑤ JS 版走 loginRun（经服务层）');
// ⚠️ 窗口要够大（这个函数有二十来行；第一版写 500 字符 ⇒ 匹配不到 ⇒ 假红）⭐⭐⭐
const submit = /private func submitLogin\(\) \{[\s\S]{0,1600}?\n    \}/.exec(sheet);
ok(!!submit && /hasWebLogin[\s\S]{0,120}?openWebLogin\(\)/.test(submit[0]),
   '⑤ ⭐ 主「登录」在空表单时也转到网页登录');

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
