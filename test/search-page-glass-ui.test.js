#!/usr/bin/env node
/**
 * ===== 门禁：搜索页必须与发现页同一套玻璃设计 =====
 *
 * 起因（2026-12-10 用户：「搜索页面的 ui 没适配」⇒ 视觉不统一）
 *
 * 钉住的六条：
 *   ① 页面底用 `PageBackdrop()`（壁纸打底，跟其它页一致）
 *   ② 搜索框是**玻璃胶囊**且 **noMaterial: true**（Material 会打断输入法组合）
 *   ③ 结果用 `LazyVStack`（玻璃卡片放进 List 会被行背景压住 ⇒ 以前靠补丁硬压）
 *   ④ 书源选择是**带文字的胶囊**（Menu + 文字 + chevron），不许退回裸图标
 *   ⑤ 点卡片放大转场不许丢（pageZoomDestination / pickedBook）
 *   ⑥ 搜索框**只渲染一处** ⇒ 源码里 `TextField` 只能有一个
 *      （发现页踩过：两处各放一份 ⇒ 打字时 TextField 被销毁重建 ⇒ 键盘被关、字被清空）
 *
 * ⚠️ 断言一律打在**代码**上（先剥注释）：注释里出现代码原文会让门禁假绿（已踩过两次）
 *
 * 跑法：node test/search-page-glass-ui.test.js
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const FILE = 'QiReaderLite/Features/Search/SearchView.swift';
const raw = fs.readFileSync(path.join(ROOT, FILE), 'utf8');

/** 去掉行注释（只留代码）⇒ 注释里的代码原文不许被断言命中 */
const code = raw.split('\n').map((line) => {
  const i = line.indexOf('//');
  return i >= 0 ? line.slice(0, i) : line;
}).join('\n');

let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m, extra === undefined ? '' : '→ ' + extra); }
};

console.log('\n── ① 页面底 ──');
ok(/PageBackdrop\(\)/.test(code), '① 用了 PageBackdrop()（壁纸打底）');
ok(!/Divider\(\)/.test(code), '① 旧的分割线顶部条去掉了');

console.log('\n── ② 搜索框：玻璃 + 不许带 Material ──');
ok(/glassCapsule\(noMaterial: true\)/.test(code), '② 搜索框是 glassCapsule(noMaterial: true)');
ok(/submitLabel\(\.search\)/.test(code), '② 回车即搜（submitLabel(.search)）');
{
  // 搜索框那一段里必须出现 noMaterial ⇒ 别处（书源胶囊/按钮）用普通玻璃是允许的
  const field = code.split('private var searchField')[1] || '';
  const seg = field.split('private var sourceCapsule')[0] || '';
  ok(/glassCapsule\(noMaterial: true\)/.test(seg), '② 搜索框那一段用的就是 noMaterial 玻璃');
  ok(!/glassCapsule\(\)/.test(seg), '② 搜索框那一段不许出现不带 noMaterial 的玻璃');
}

console.log('\n── ③ 结果列表 ──');
ok(/LazyVStack/.test(code), '③ 结果用 LazyVStack');
ok(!/\bList\s*\(/.test(code), '③ 不再用 List（玻璃卡片跟 List 的行背景打架）');
ok(!/listRowBackground/.test(code) && !/listRowSeparator/.test(code), '③ 旧的 listRow* 补丁去掉了');
ok(/BookRow/.test(code), '③ 结果卡片仍是 BookRow（玻璃卡片）');
ok(/cardAppear\(/.test(code), '③ 卡片逐个入场（沿用发现页那套动效，不新增语言）');

console.log('\n── ④ 书源选择：带文字的胶囊 ──');
ok(/Menu \{/.test(code), '④ 书源选择是 Menu');
ok(/chevron\.down/.test(code), '④ 胶囊带 chevron.down（跟发现页的分类胶囊一致）');
ok(/currentSourceName/.test(code), '④ 胶囊上显示当前书源名（不是裸图标）');
ok(!/line\.3\.horizontal\.decrease\.circle/.test(code), '④ 裸图标的老写法去掉了');

console.log('\n── ⑤ 放大转场不许丢 ──');
ok(/pageZoomDestination/.test(code) && /pageZoomSource/.test(code), '⑤ 点卡片放大转场还在');
ok(/pickedBook/.test(code) && /navigationDestination\(item: \$pickedBook\)/.test(code), '⑤ pickedBook 导航还在');

console.log('\n── ⑥ 搜索框只渲染一处 ──');
{
  const n = (code.match(/TextField\(/g) || []).length;
  ok(n === 1, '⑥ 代码里 TextField 只出现 ' + n + ' 次（搜索框只渲染一处 ⇒ 打字不会被重建）');
}

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail === 0 ? 0 : 1);
