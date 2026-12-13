#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录体验补全五处**（2026-12-12 · 用户「登录那个是不是还有些可以完善的」）⭐⭐⭐⭐⭐
 *
 * ① **站方 `java.refreshExplore()` 以前是空操作** ⇒ 登录完/切平台后发现页不会自动刷新
 * ② **登录头只能看/删，不能改**（Leaflow 的 `_loginHeaderText` 是可改的）
 * ③ **打开面板不自动检测** ⇒ 永远停在「未检测。点下面的…」⇒ 用户以为坏了
 * ④ **登录成功后不自动检测** ⇒ 用户得自己再点一次
 * ⑤ **验证码 http 图片不带 UA / Referer** ⇒ 站方换个 UA 就给另一张图 ⇒ 填的码对不上；
 *    **data URL 还给「换一张」** ⇒ 点了还是同一张 ⇒ 骗人
 *
 * 跑法：node test/login-polish.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const BUS = 'QiReaderLite/Core/LoginEventBus.swift';
const EXPLORE = 'QiReaderLite/Features/Explore/ExploreView.swift';
const SHEET = 'QiReaderLite/Features/Sources/SourceLoginSheet.swift';
const SVC = 'QiReaderLite/Core/LoginServicing.swift';
// ⚠️ 2026-12-12：编辑器搬去独立文件（登录面板文件里不许有第二个 NavigationStack/标题 ⇒ reader-login-ui 门禁）
const EDITOR = 'QiReaderLite/Features/Sources/LoginHeaderEditorSheet.swift';
const UI = 'QiReaderLite/Core/ChaiyueSourceUI.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const bus = strip(read(BUS)), explore = strip(read(EXPLORE)), sheet = strip(read(SHEET));
const svc = strip(read(SVC)), ui = strip(read(UI)), editor = strip(read(EDITOR));

// ── ① 站方 refreshExplore 必须真的刷发现页 ─────────────────────
console.log('── ① refreshExplore ⇒ 发现页自动刷新 ──');
{
  ok(bus.includes('case .refreshExplore(let key)'), '① ⭐⭐⭐ 总线接住 .refreshExplore（以前落进 default = 空操作）');
  ok(bus.includes('exploreRefreshTick') && bus.includes('exploreRefreshKey'), '① 总线有刷新信号（tick + key）');
  ok(explore.includes('loginBus.exploreRefreshTick'), '① ⭐⭐⭐ 发现页监听这个信号');
  ok(/exploreRefreshKey[\s\S]{0,200}currentSourceUrl/.test(explore), '① 只刷**当前源**（别的源让刷新别把我们看的也刷了）');
  // ⚠️ 2026-12-13：tick 里不再重复调 loadBooks（loadKinds 内部就会调 ⇒ 以前双份并发 ⇒ 切平台卡死）
  //   ⇒ 断言改为：tick 强制重跑分类 + loadKinds 内部说明书单 ⭐⭐⭐
  ok(/loadKinds\(force: true\)/.test(explore), '① ⭐⭐⭐ 分类重来（登录后分类可能变）');
  ok(/private func loadKinds[\s\S]{0,4000}?await loadBooks\(\)/.test(explore),
     '① ⭐⭐⭐ 书也重来（loadKinds 内部调 loadBooks ⇒ tick 不再双份并发）');
}

// ── ② 登录头可编辑 ──────────────────────────────────────────────
console.log('── ② 登录头可编辑 ──');
{
  ok(svc.includes('func setLoginHeader(_ value: String, for source: BookSource)'), '② 服务层有 setLoginHeader');
  ok(editor.includes('struct LoginHeaderEditorSheet'), '② 有编辑器（独立文件）');
  ok(sheet.includes('loginService.setLoginHeader(text, for: source)'), '② ⭐⭐⭐ 编辑保存真的写回槽');
  ok(editor.includes('LoginHeaderShape.describe(text)'), '② 编辑器实时显示形态（写之前就知道会怎么注入）');
  ok(editor.includes('宿主旧格式') && editor.includes('JSON 头表'), '② ⭐⭐⭐ 粘「Cookie: …」要警告（它会被自愈清掉）');
  ok(!/appendLog\(.*text\)/.test(svc), '② ⚠️ 保存时日志不许打原文（只打形态）');
}

// ── ③ 打开面板自动检测 ──────────────────────────────────────────
console.log('── ③ 打开面板自动检测 ──');
{
  ok(/loadRows\(preferStation: false\)[\s\S]{0,320}probe\(\)/.test(sheet),
     '③ ⭐⭐⭐ 加载完行就自动检测一次（不再永远停在「未检测」）');
  ok(/loginHeaderSnapshot\(for: source\)\.isEmpty[\s\S]{0,160}loginInfo/.test(sheet),
     '③ ⚠️ 只在**有东西可验**时跑（没登录过的源不白等网络）');
}

// ── ④ 登录成功后自动检测 ────────────────────────────────────────
console.log('── ④ 登录成功后自动检测 ──');
{
  const probes = (sheet.match(/probe\(\)/g) || []).length;
  ok(probes >= 4, '④ ⭐⭐⭐ 提交 / 行 action / 网页登录关闭 都要自动检测', 'probe() 出现 ' + probes + ' 次');
  ok(/loginService\.submit[\s\S]{0,260}probe\(\)/.test(sheet), '④ 提交后自动检测');
  ok(/if r\.ok \{[\s\S]{0,320}probe\(\)/.test(sheet), '④ 行 action 成功后自动检测');
}

// ── ⑤ 验证码：UA/Referer + data URL 不给「换一张」──────────────
console.log('── ⑤ 验证码图片请求与「换一张」 ──');
{
  ok(ui.includes('forHTTPHeaderField: "User-Agent"'), '⑤ ⭐⭐⭐ http 图片带 UA（站方按 UA 给不同的图）');
  ok(ui.includes('forHTTPHeaderField: "Referer"'), '⑤ ⭐⭐⭐ 带 Referer（防盗链）');
  ok(ui.includes('forHTTPHeaderField: "Accept"'), '⑤ 带 Accept: image/*');
  ok(/URLSession\.shared\.data\(for: req\)/.test(ui), '⑤ 用带头的 request 拉（不是裸 data(from:)）');
  ok(/if !VerificationImage\.isDataURL\(imageURL\)[\s\S]{0,400}换一张/.test(ui),
     '⑤ ⭐⭐⭐ data URL 不给「换一张」（点了还是同一张 ⇒ 骗人）');
  ok(/一次性下发/.test(ui), '⑤ 要说清为什么换不了');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
