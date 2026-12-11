#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录框架五件套**（2026-12-11 · 对照 Leaflow 的登录框架）⭐⭐⭐⭐⭐
 *
 * 起因：用户拿了一个同血脉的包（Leaflow）说「你看看人家登录框架是怎么做的」⇒ 拆完发现五件我们没有的：
 *   ① **协议化登录服务层**（`LoginService` / `LoginServiceProtocol`）—— 我们面板直接调 `SourceService.shared`
 *   ② **登录头可视化**（可看 / 可删）—— 我们只有注释写着「别往槽里写 Cookie」
 *   ③ **网页登录后观察 Cookie**（`onCookieObserved`）—— 我们只有「关闭时」才交回
 *   ④ **独立登录 WebView**（`freshLoginWebView_`）—— 我们每次新建，但要**钉死**不许改成共享
 *   ⑤ **日志脱敏**（正则抹 token/cookie/bearer）—— 我们靠「写日志的人自觉」
 *
 * 跑法：node test/login-framework-parity.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');

const SHEET = 'QiReaderLite/Features/Sources/SourceLoginSheet.swift';
const SVC = 'QiReaderLite/Core/LoginServicing.swift';
const BROWSER = 'QiReaderLite/Features/Browser/BrowserSheet.swift';
const PRESENTER = 'QiReaderLite/Core/ChaiyueSourceUI.swift';
const LOGPANEL = 'QiReaderLite/Core/EngineLogPanel.swift';
const REDACTOR = 'QiReaderLite/Core/LogRedactor.swift';
const APP = 'QiReaderLite/App/QiReaderLiteApp.swift';
const READER = 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift';
const COMIC = 'QiReaderLite/Features/Reader/Chaiyue/ChaiyueComicScreen.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const sheet = read(SHEET), svc = read(SVC), browser = read(BROWSER), presenter = read(PRESENTER);
const logPanel = read(LOGPANEL), redactor = read(REDACTOR);

// ── ① 协议化登录服务层 ──────────────────────────────────────────
console.log('── ① 登录服务层（协议 + 可注入）──');
{
  ok(svc.length > 0, '① LoginServicing.swift 在');
  ok(/protocol LoginServicing/.test(svc), '① 有 LoginServicing 协议');
  ok(/struct LoginService: LoginServicing/.test(svc), '① 有默认实现 LoginService');
  for (const fn of ['func rows(', 'func viewNames(', 'func submit(', 'func runLoginScript(',
                    'func run(action:', 'func logout(', 'func probe(', 'func ensureFastLine(',
                    'func loginHeaderSnapshot(', 'func loginHeaderRaw(', 'func clearLoginHeader(']) {
    ok(svc.includes(fn), `① 协议里有 ${fn.replace('func ', '').replace('(', '')}`);
  }
  ok(/loginService: LoginServicing = LoginService\(\)/.test(sheet), '① ⭐ 面板可注入服务层（默认实现）');
  // ⭐⭐⭐ 面板**不许再直连** SourceService.shared（注释里的不算）
  const sheetCode = sheet.split('\n').filter(l => !l.trim().startsWith('//') && !l.trim().startsWith('///'));
  const direct = sheetCode.filter(l => l.includes('SourceService.shared'));
  ok(direct.length === 0, '① ⭐⭐⭐ 面板不再直连 SourceService.shared（全部走服务层）', direct.slice(0, 2).join(' | '));
}

// ── ② 登录头可视化 ──────────────────────────────────────────────
console.log('── ② 登录头可视化（可看 / 可删）──');
{
  ok(sheet.includes('loginHeaderCard'), '② 面板有「登录头卡」');
  ok(/loginService\.loginHeaderSnapshot\(for: source\)/.test(sheet), '② ⭐ 卡片读的是快照（形态 + 头名 + 年龄）');
  ok(sheet.includes('查看原文') && sheet.includes('showLoginHeaderRaw'), '② ⭐⭐⭐ 有「查看原文」');
  ok(sheet.includes('删除') && /loginService\.clearLoginHeader\(for: source\)/.test(sheet), '② ⭐⭐⭐ 有「删除」（删的是槽本身）');
  ok(sheet.includes('snap.verdict'), '② 卡片给出结论（形态/年龄一句话）');
  ok(svc.includes('LoginHeaderShape.classify') && svc.includes('loginHeaderAge'),
     '② 快照真的算了形态 + 年龄（不是摆设）');
  // ⚠️ 原文**不许进日志**
  ok(!/appendLog\(.*loginHeaderRaw/.test(svc), '② ⭐ 原文只进 UI，不进日志');
}

// ── ③ 网页登录后观察 Cookie ─────────────────────────────────────
console.log('── ③ 网页登录观察 Cookie（onCookieObserved 全链）──');
{
  ok(/var onCookieObserved: \(String\) -> Void/.test(browser), '③ BrowserSheet 有 onCookieObserved');
  ok(/onCookieObserved\(cookie\)/.test(browser), '③ ⭐⭐⭐ 每次数完 cookie 就回报（不只是关闭时）');
  ok(/let onCookieObserved: \(String\) -> Void/.test(presenter), '③ BrowserItem 带着回调');
  ok(/onCookieObserved: @escaping \(String\) -> Void = \{ _ in \}/.test(presenter),
     '③ BrowserPresenter.present 带默认回调（旧调用点不会断）');
  for (const [name, f] of [['App 根', APP], ['阅读器', READER], ['漫画', COMIC]]) {
    ok(read(f).includes('onCookieObserved: item.onCookieObserved'), `③ ${name} 呈现点把回调传进 BrowserSheet`);
  }
  ok(sheet.includes('observedCookieHeader'), '③ 登录面板接住观察到的 Cookie');
  ok(/onCookieObserved: \{ header in[\s\S]{0,120}observedCookieHeader = header/.test(sheet),
     '③ ⭐⭐⭐ 网页登录时实时写进面板状态');
  ok(!/setLoginHeader\(.*observedCookieHeader/.test(sheet),
     '③ ⭐⭐⭐ 观察到的 Cookie **不许写进登录头槽**（那个槽归站方管）');
}

// ── ④ 独立登录 WebView ──────────────────────────────────────────
console.log('── ④ 独立登录 WebView（每次新建）──');
{
  ok(/func makeUIView[\s\S]{0,300}WKWebView\(frame: \.zero, configuration: cfg\)/.test(browser),
     '④ ⭐⭐⭐ makeUIView 里**新建** WKWebView（不复用）');
  ok(browser.includes('cfg.websiteDataStore = .default()'), '④ 用共享 cookie 罐（登录态才留得住）');
  const shared = browser.split('\n').filter(l => /static (let|var).*WKWebView/.test(l));
  ok(shared.length === 0, '④ ⭐⭐⭐ 没有静态/共享的 WKWebView（登录不能污染探索用的 WebView）', shared.join(' | '));
}

// ── ⑤ 日志脱敏 ──────────────────────────────────────────────────
console.log('── ⑤ 日志脱敏（唯一出口）──');
{
  ok(redactor.length > 0, '⑤ LogRedactor.swift 在');
  ok(logPanel.includes('LogRedactor.redact(line)'), '⑤ ⭐⭐⭐⭐⭐ appendLog 先脱敏（引擎/宿主/java.log 全走这一条）');
  for (const k of ['token=', 'sessionid', 'authorization', 'cookie']) {
    ok(redactor.includes(k), `⑤ 脱敏规则覆盖 ${k}`);
  }
  ok(redactor.includes('tokenish'), '⑤ ⭐ 值必须「像凭据」才抹（否则诊断行会被误伤）');
  const engineLog = read('QiReaderLite/Core/ChaiyueRuntime.swift');
  ok(/EngineLogPanel\.shared\.appendLog/.test(engineLog), '⑤ 引擎日志确实走 appendLog（脱敏才盖得住）');
}

const NL = String.fromCharCode(10);
console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
