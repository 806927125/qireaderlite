#!/usr/bin/env node
/**
 * 门禁：影视来源登录（build 1041）
 *
 *   ① 纯逻辑：Core/VideoLogin.swift（Cookie 拆/并/存 + 登录页地址）
 *   ② 抓取带上登录态：VideoJSRuntime.performFetch 加 VideoLoginStore 的 cookie
 *   ③ 登录面板：VideoLoginSheet（内置浏览器 BrowserSheet + onCookieObserved/onFinish 都落盘）
 *   ④ 入口：影视首页工具栏「登录 / 已登录」；详情页播放失败说要会员/登录 ⇒ 弹「去登录」
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 纯逻辑（Core/VideoLogin.swift）──');
const core = read('QiReaderLite/Core/VideoLogin.swift');
ok(/struct VideoLoginBook: Codable, Equatable/.test(core), 'VideoLoginBook 可编码');
ok(/static func pairs\(_ header: String\) -> \[\(String, String\)\]/.test(core), 'pairs 拆 cookie 头');
ok(/static func header\(_ pairs: \[\(String, String\)\]\) -> String/.test(core), 'header 拼回头');
ok(/mutating func merge\(_ header: String, for sourceId: String\) -> Int/.test(core) && /if pairs\[i\]\.1 != value \{ pairs\[i\] = \(name, value\); changed \+= 1 \}/.test(core), 'merge 同名覆盖 + 计数');
ok(/mutating func clear\(_ sourceId: String\) -> Bool/.test(core) && /mutating func clearAll\(\) -> Int/.test(core), 'clear / clearAll');
ok(/func cookie\(for sourceId: String\) -> String/.test(core) && /func hasLogin\(_ sourceId: String\) -> Bool/.test(core), 'cookie / hasLogin');
ok(/static func loginURL\(baseUrl: String\) -> String/.test(core) && /index\.php\/user\/login/.test(core), '登录页 = 苹果CMS 标配 /index.php/user/login');
ok(/while base\.hasSuffix\("\/"\) \{ base\.removeLast\(\) \}/.test(core) && /guard !base\.isEmpty, base\.hasPrefix\("http"\)/.test(core), '尾斜杠削掉 + 非 http 不要');
ok(/static func decode\(_ data: Data\) -> VideoLoginBook/.test(core) && /func encoded\(\) -> Data/.test(core), '落盘 encode/decode');

console.log('── ② 抓取带登录态 ──');
const rt = read('QiReaderLite/Core/VideoJSRuntime.swift');
// ⭐ build 1044（P3-8 JS 沙盒权限）起：不允许 Cookie 就不带登录态
ok(/let login = cookiesAllowed \? VideoLoginStore\.shared\.cookie\(for: sourceId\) : ""/.test(rt)
   && /let cookiesAllowed = JSSandboxStore\.allowsCookies\(id: sourceId\)/.test(rt),
   'performFetch 里取该源登录 cookie（受 JS 沙盒的 Cookie 开关管）');
ok(/headers\["cookie"\] = existing \+ "; " \+ login/.test(rt), '登录 cookie 拼在已有 cookie 后面');
ok(/headers\["cookie"\] = login\b/.test(rt), '没别的 cookie ⇒ 直接用登录 cookie');
ok(/define\("fetchText"\) \{ a, _ in try self\.fetch\(a, index: 0, text: true, session: session, sourceId: sourceId\) \}/.test(rt), 'fetchText 把 sourceId 传进 fetch');
ok(/private func performFetch\(_ input: \[String: Any\], text: Bool, session: VideoModuleSession,\s*\n\s*sourceId: String\)/.test(rt), 'performFetch 签名带 sourceId');

console.log('── ③ 登录面板 ──');
const sheet = read('QiReaderLite/Features/Video/VideoLoginSheet.swift');
ok(/final class VideoLoginStore: ObservableObject/.test(sheet) && /static let shared = VideoLoginStore\(\)/.test(sheet), 'VideoLoginStore 单例');
ok(/appendingPathComponent\("video_login\.json"\)/.test(sheet), '落盘 Documents/video_login.json');
ok(/book = VideoLoginBook\.decode\(/.test(sheet) && /book\.encoded\(\)\.write\(to: fileURL/.test(sheet), '读写走 Core 编解码');
ok(/struct VideoLoginSheet: View/.test(sheet), 'VideoLoginSheet 在');
ok(/BrowserSheet\(url: loginURL, title: name \+ " 登录"/.test(sheet), '用内置浏览器 BrowserSheet 打开登录页');
ok(/onCookieObserved: \{ cookie in\s*\n(?:[^\n]*\n){0,3}?\s*if !cookie\.isEmpty \{\s*\n\s*let changed = store\.merge\(cookie, for: moduleId\)\s*\n\s*if changed > 0 \{ onCookie\(changed\) \}/.test(sheet), '每加载一页观察到 cookie ⇒ 落盘（onCookieObserved 里就地 merge）');
ok(/onFinish: \{ _, _, cookie in/.test(sheet), '关闭时也兜底 merge');

console.log('── ④ 入口 ──');
const home = read('QiReaderLite/Features/Video/VideoHomeView.swift');
ok(/@ObservedObject private var loginStore = VideoLoginStore\.shared/.test(home), '首页盯登录态');
ok(/ToolbarItem\(placement: \.topBarTrailing\) \{ loginButton \}/.test(home), '工具栏挂登录按钮');
ok(/loginStore\.hasLogin\(sourceId\) \? "已登录" : "登录"/.test(home), '按钮显示 登录 / 已登录');
ok(/VideoLogin\.loginURL\(baseUrl: current\?\.baseUrl \?\? ""\)/.test(home), '登录地址用当前源的 baseUrl');
const detail = read('QiReaderLite/Features/Video/VideoDetailView.swift');
ok(/if playError\.contains\("会员"\) \|\| playError\.contains\("登录"\)/.test(detail) && /Button\("去登录"\)/.test(detail), '播放失败说要会员/登录 ⇒ 弹「去登录」');
ok(/VideoLoginSheet\(moduleId: sourceId, name: module\?\.name \?\? "来源"/.test(detail), '详情页也能开登录面板');

console.log('── ⑤ 门禁登记 ──');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/VideoLogin\.swift/.test(lcg), 'Linux 编译门禁清单含 VideoLogin.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/video-login-test\.swift/.test(rst), 'swift 原生层门禁注册 video-login-test');
const rag = read('test/run-all-gates.sh');
ok(/video-login:test\/video-login\.test\.js/.test(rag), '全量门禁 node 列表登记 video-login');
ok(/mutation-video-login\.sh/.test(rag), '全量门禁变异循环登记 mutation-video-login.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
