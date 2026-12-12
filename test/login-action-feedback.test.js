#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：登录动作的站方反馈不许被丢**（2026-12-12 真机「UAA 点模式按钮没反应」）⭐⭐⭐⭐⭐
 *
 * 真机症状：UAA 登录面板点「漫剧 / 小说 / 全部 / 最新上架 …」**全都没反应**。
 *
 * 根因（两个洞叠在一起）：
 *   ① **引擎侧**：只有 `loginProbe` 收站方 toast ⇒ `login` / `loginSubmit` / `loginRun` / `loginLogout`
 *      一律返回 `msgs: []` ⇒ 站方的 `java.longToast("✅发现页模式已切换为…")` **被整个丢掉**
 *   ② **宿主侧**：`SourceService.login` 读的是 `dict["messages"]`，而引擎给的键是 **`msgs`**
 *      ⇒ 就算 op 收回来了，宿主也**一个字都拿不到**
 *
 * 而 UAA 的模式按钮只做两件事：`source.put('type', …)` + 一个 toast
 *   ⇒ 状态其实写进去了，但**用户一个字都看不到** ⇒ 看着就是「点了没反应 / 切换不过去」⭐⭐⭐⭐⭐
 *
 * 跑法：node test/login-action-feedback.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const BACKEND = 'QiReaderLite/Core/LegadoEngineBackend.swift';
const SERVICE = 'QiReaderLite/Core/SourceService.swift';
const SHEET = 'QiReaderLite/Features/Sources/SourceLoginSheet.swift';
const BUS = 'QiReaderLite/Core/LoginEventBus.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const backend = strip(read(BACKEND)), service = strip(read(SERVICE));
const sheet = strip(read(SHEET)), bus = strip(read(BUS));

// ── ① 引擎侧：四个登录 op 都要收 toast ─────────────────────────
console.log('── ① 引擎侧：登录 op 必须收站方 toast ──');
{
  ok(/private static func loginResult\(ok: Bool/.test(backend), '① 有统一收尾 loginResult');
  ok(/ToastCollector\.drain\(\)/.test(backend), '① loginResult 真的 drain 了 toast');
  for (const [op, call] of [['login（行按钮）', 'web.runLoginAction(action, formData: formValues)'],
                           ['loginSubmit（主登录）', 'web.login(formData: formData)'],
                           ['loginRun（跑登录脚本）', 'web.runLoginScript()'],
                           ['loginLogout（退出）', 'web.runLoginAction(logout, formData: saved)']]) {
    const re = new RegExp(call.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '[\\s\\S]{0,160}?Self\\.loginResult\\(ok: true\\)');
    ok(re.test(backend), `① ⭐⭐⭐ ${op} 跑完要收 toast`);
  }
  const drains = (backend.match(/_ = ToastCollector\.drain\(\)/g) || []).length;
  ok(drains >= 5, '① ⚠️ 每个登录 op 跑之前要**先清上一轮残留**（toast 是全局的）', 'drain 出现 ' + drains + ' 次');
  // ⭐⭐⭐ 只看四个登录 op 那一段（别的 op 返回 msgs: [] 是正常的）
  const i0 = backend.indexOf('case "loginSubmit":');
  const i1 = backend.indexOf('case "loginProbe":');
  const loginRegion = i0 > 0 && i1 > i0 ? backend.slice(i0, i1) : '';
  ok(loginRegion.length > 0 && !/return \["ok": true, "msgs": \[\]\]/.test(loginRegion),
     '① ⭐⭐⭐ 四个登录 op 的成功路径不许再返回写死的 `msgs: []`');
}

// ── ② 宿主侧：读对键 ────────────────────────────────────────────
console.log('── ② 宿主侧：读对 msgs 键 ──');
{
  ok(/dict\["msgs"\] as\? \[String\]/.test(service), '② ⭐⭐⭐⭐⭐ 读 `msgs`（引擎真正给的键）');
  ok(!/let msgs = \(dict\["messages"\] as\? \[String\]\) \?\? \[\]/.test(service),
     '② ⭐⭐⭐ 不许只读 `messages`（那个键引擎根本不给 ⇒ 永远空）');
}

// ── ③ 面板：把站方原文摆出来 ────────────────────────────────────
console.log('── ③ 面板把站方原文摆出来 ──');
{
  ok(/stationMessages = r\.messages/.test(sheet), '③ ⭐⭐⭐ 行按钮跑完把站方 toast 放进 stationMessages');
}

// ── ④ 关面板时自动刷发现页 ──────────────────────────────────────
console.log('── ④ 关面板自动刷发现页 ──');
{
  ok(bus.includes('func requestExploreRefresh(_ key: String)'), '④ 总线有 requestExploreRefresh');
  ok(sheet.includes('didRunLoginAction'), '④ 面板记录「这次跑过站方动作」');
  ok(/onDisappear[\s\S]{0,260}requestExploreRefresh\(source\.bookSourceUrl\)/.test(sheet),
     '④ ⭐⭐⭐ 关掉面板时自动刷一次（站方 toast 写的是「刷新发现页后生效」⇒ 替用户刷）');
  const marks = (sheet.match(/didRunLoginAction = true/g) || []).length;
  ok(marks >= 3, '④ 提交 / 行 action / 网页登录 三处都要标记', '标记 ' + marks + ' 处');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
