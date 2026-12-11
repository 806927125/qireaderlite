#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：验证码弹窗必须真的把图画出来**（2026-12-12 · 真机截图）⭐⭐⭐⭐⭐
 *
 * 真机症状：站方 `java.getVerificationCode(imageUrl)` 给的是 `data:image/png;base64,iVBOR…`
 *   ⇒ 旧实现把 URL 直接塞进 alert.message ⇒ 用户看到**一长串 base64**，**图片根本没画出来**
 *   ⇒ 用户原话：「这个验证码是啥都不知道」⇒ 登录卡死 ⭐⭐⭐
 *
 * 跑法：node test/verification-code-dialog.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => (fs.existsSync(path.join(ROOT, p)) ? fs.readFileSync(path.join(ROOT, p), 'utf8') : '');
const NL = String.fromCharCode(10);

/** 剥【整行】注释（注释里写了「旧实现把 imageURL 塞进 alert.message」⇒ 不剥就是假红） */
const stripComments = (t) => t.split(NL)
  .map((l) => (l.trimStart().startsWith('//') ? '' : l))
  .join(NL);

const UI = 'QiReaderLite/Core/ChaiyueSourceUI.swift';
const HELPER = 'QiReaderLite/Core/VerificationImage.swift';

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

const ui = stripComments(read(UI)), helper = stripComments(read(HELPER));

// ── ① 老 bug 不许回来：不能把 URL 当文本显示 ────────────────────
console.log('── ① 老 bug 不许回来 ──');
{
  ok(!/alert\.message\s*=\s*imageURL/.test(ui),
     '① ⭐⭐⭐⭐⭐ 不许再把 imageURL 塞进 alert.message（那就是「一长串 base64」的元凶）');
  ok(!/UIAlertController\(title: "请输入验证码"/.test(ui),
     '① 不用系统 alert 装验证码（它画不了图）');
}

// ── ② 真的把图画出来 ────────────────────────────────────────────
console.log('── ② 真的把图画出来 ──');
{
  ok(ui.includes('struct VerificationCodeSheet'), '② 有验证码面板 VerificationCodeSheet');
  ok(ui.includes('UIHostingController(rootView: VerificationCodeSheet'), '② ⭐ 弹的是它（不是 alert）');
  ok(/Image\(uiImage: image\)/.test(ui), '② ⭐⭐⭐ 面板真的把 UIImage 画出来');
  ok(ui.includes('TextField("验证码"'), '② 有输入框');
  ok(ui.includes('onDone(nil)') && ui.includes('onDone(code)'), '② 取消 / 确定 都要回调');
  ok(ui.includes('换一张'), '② 有「换一张」（站方给的是一次性图片 ⇒ 过期能重来）');
}

// ── ②之二 ⭐⭐⭐ **键盘必须是字母数字**（2026-12-12 用户实证）──────────
console.log('── ②之二 键盘必须是字母数字 ──');
{
  ok(!/\.keyboardType\(\.numberPad\)/.test(ui),
     '② ⭐⭐⭐ 验证码输入框**不许锁数字键盘**（验证码常常是数字 + 字母）');
  ok(ui.includes('.keyboardType(.asciiCapable)'),
     '② ⭐⭐⭐ 用字母数字键盘（带 123 键 ⇒ 能切数字）');
  ok(ui.includes('.autocorrectionDisabled(true)'),
     '② 验证码区分大小写 ⇒ 关自动纠正（否则会被改坏）');
  ok(ui.includes('.textInputAutocapitalization(.never)'), '② 关自动大写');
}

// ── ③ data: / http(s) 两条路都要有 ─────────────────────────────
console.log('── ③ 两条路都要有 ──');
{
  ok(ui.includes('VerificationImage.isDataURL(raw)'), '③ ⭐ data: 走纯函数解析');
  ok(ui.includes('VerificationImage.dataURLPayload(raw)'), '③ ⭐⭐⭐ data: 解出载荷再画');
  // ⚠️ 2026-12-12：改成带 UA/Referer 的 request ⇒ 断言跟着改（意图不变：http(s) 异步拉）⭐⭐⭐
  ok(/URLSession\.shared\.data\(for: req\)/.test(ui), '③ http(s) 异步拉（带 UA/Referer 的 request）');
  ok(ui.includes('failed = true'), '③ 失败要显式标记（UI 显示「加载失败」而不是空白）');
  ok(helper.includes('ignoreUnknownCharacters'), '③ 载荷夹换行/空格也能解');
  ok(helper.includes('removingPercentEncoding'), '③ percent-encode 的载荷也还原');
}

// ── ④ 引擎那边的 Promise 不许悬着 ──────────────────────────────
console.log('── ④ 回调不许丢 ──');
{
  ok(ui.includes('isModalInPresentation = true'),
     '④ ⭐⭐⭐ 禁止下滑关闭（下滑不回调 ⇒ 引擎的 getVerificationCode 永远悬着）');
  ok(/Task \{ @MainActor in[\s\S]{0,160}completion\(code\)/.test(ui),
     '④ ⭐⭐⭐ completion 是 @MainActor ⇒ 必须包 Task（CI 实锤过同类错误）');
}

// ── ⑤ 变异自检：把老写法放回去，① 必须红 ───────────────────────
console.log('── ⑤ 变异自检 ──');
{
  const mutated = ui.replace(
    'let host = UIHostingController',
    'let alert = UIAlertController(title: "请输入验证码", message: nil, preferredStyle: .alert)' + NL
    + '        alert.message = imageURL' + NL
    + '        let host = UIHostingController');
  ok(/alert\.message\s*=\s*imageURL/.test(mutated), '⑤ 变异：把老写法放回去 ⇒ ① 那条会红');
  ok(!/alert\.message\s*=\s*imageURL/.test(ui), '⑤ 变异对照：原实现确实没有那句');
  const m2 = ui.replace('VerificationImage.dataURLPayload(raw)', 'Data()');
  ok(!m2.includes('VerificationImage.dataURLPayload(raw)'), '⑤ 变异：不走 data: 解析 ⇒ ③ 会红');
}

console.log(NL + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + NL);
process.exit(fail === 0 ? 0 : 1);
