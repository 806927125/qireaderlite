#!/usr/bin/env node
/**
 * **发现页翻页 + 筛选栏玻璃**（2026-10-22 真机「发现页没有翻页功能」）
 *
 * 跑法：node test/explore-paging-glass.test.js
 *
 * 这两条是 **SwiftUI 层**的逻辑（沙盒 swiftc 编不了 SwiftUI），
 *    所以用**源码断言**锁住关键判据。
 *    断言前必须**剥掉注释** —— 否则注释里写一句「不要 xxx」就会被当成「有 xxx」⇒ 假红。
 */
const fs = require('fs');
const path = require('path');

let pass = 0, fail = 0;
const ok = (c, m) => { c ? pass++ : (fail++, console.log('  x ' + m)); };

const root = path.join(__dirname, '..');

/** 剥掉 Swift 注释（行注释 与 块注释） */
function stripComments(src) {
  return src
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .replace(/\/\/.*$/gm, '');
}

const exploreRaw = fs.readFileSync(
  path.join(root, 'QiReaderLite', 'Features', 'Explore', 'ExploreView.swift'), 'utf8');
const loginRaw = fs.readFileSync(
  path.join(root, 'QiReaderLite', 'Features', 'Sources', 'SourceLoginSheet.swift'), 'utf8');
const explore = stripComments(exploreRaw);
const login = stripComments(loginRaw);

console.log('=== 1. 默认选中的分类必须带 {{page}}（否则翻页拿回同一页）===');
ok(explore.indexOf('{{page}}') >= 0, 'ExploreView 里有 page 占位符的判据');
ok(/pageable\s*=\s*withURL\.filter/.test(explore), '有「可翻页分类」的筛选');
ok(/pageable\.isEmpty[\s\S]{0,300}?pageable\.first/.test(explore),
   '优先选 pageable.first（真正的分类）而不是列表第一个');

console.log('');
console.log('=== 2. 翻页成功时不能自增 loadMoreID（否则自动连翻到死）===');
const loadMoreBody = (explore.match(/private func loadMore\(\) async \{[\s\S]*?\n    \}/) || [''])[0];
ok(loadMoreBody.length > 0, '找到 loadMore() 实现');
ok(loadMoreBody.indexOf('loadMoreID += 1') < 0,
   'loadMore() 里没有 loadMoreID 自增（翻页成功不能自增）');
ok(/loadMoreID \+= 1/.test(explore), 'loadMoreID 仍在别处用（换分类时重置）');

console.log('');
console.log('=== 3. 底部要有看得见的「加载更多」按钮 ===');
ok(/Label\("加载更多"/.test(explore), '有「加载更多」按钮');

console.log('');
console.log('=== 4. 筛选键接入液态玻璃（别玻璃套玻璃）===');
ok(/\.glassCapsule\(\)/.test(explore), '筛选胶囊用 glassCapsule()');
const chipBlock = (explore.match(/private func filterChip[\s\S]*?\n    \}/) || [''])[0];
ok(chipBlock.length > 0, '找到 filterChip');
ok(chipBlock.indexOf('.background(') < 0, '筛选胶囊没有再叠 .background（玻璃套玻璃 = 一坨灰糊）');

console.log('');
console.log('=== 5. 分类页分组：组名用装饰行原文，空的叫「分类」（别用原始 JSON）===');
const picker = fs.readFileSync(
  path.join(root, 'QiReaderLite', 'Features', 'Explore', 'CategoryPickerView.swift'), 'utf8');
const pickerCode = stripComments(picker);
ok(/private var groups/.test(pickerCode),
   '分类页保留分组（栖阅同款：分类 / ○ *。☆ 排行榜 ☆*。* ○ / …）');
ok(/let g = k\.group/.test(pickerCode), '组名优先用 group（引擎从站方组标题行解析的）');
ok(!/k\.style/.test(pickerCode),
   '组名**不再回落到 style**（那会显示成 `{"layout_flexGrow":1,...}` 这种原始 JSON）');
ok(/var current = "分类"/.test(pickerCode),
   '没有组标题时兜底叫「分类」（跟栖阅那页一致：栖阅第一张卡片就叫「分类」）');
ok(/out\.filter \{ !\$0\.1\.isEmpty \}/.test(pickerCode),
   '空组不显示（站方数据里的「--」那类空组标题）');
ok(!/\.sorted/.test(pickerCode),
   '**不按名字排序** ⇒ 按站方给的顺序（栖阅是「分类 → 当前为: XX → 分类 → 图书」）');

console.log('');
console.log('=== 6. 登录页接入液态玻璃（柴阅那套玻璃表单）===');
// ⚠️⭐⭐⭐⭐⭐ **2026-12-01 陈旧断言修正**（这条门禁从 build340 起就一直红）⭐⭐⭐⭐⭐
//   ⇒ 老断言钉的是**轻阅自己那套**玻璃实现（`GlassActionButtonStyle` / `PageBackdrop` /
//     `glassCard`）⇒ 而 build339~343 把登录页换成了**柴阅的登录表单**（玻璃 sheet）⭐⭐⭐
//   ⇒ 玻璃没丢 ⇒ **丢的是「轻阅那套实现」** ⇒ 断言要改钉「柴阅玻璃 + 不铺不透明底」⭐⭐⭐
ok(/ChaiyueLoginFormBridge\(/.test(login), '⭐ 登录页整页用柴阅的登录表单（玻璃 sheet）');
ok(!/palette\.bg\.ignoresSafeArea/.test(login),
   '⭐⭐⭐ 登录页不铺不透明底（⇒ iOS 26 系统玻璃透得出来）');
ok(/palette\.fill/.test(login) && /palette\.separator/.test(login),
   '⭐⭐⭐ 卡片用柴阅的玻璃色（fill 半透明底 + separator 描边）');
// ⚠️⭐⭐⭐⭐⭐ **2026-12-02 陈旧断言修正**（这条门禁从 build347 起就一直红）⭐⭐⭐⭐⭐
//   ⇒ 老断言钉的是「登录页**强制浅色**」⇒ 但 build347 已按用户要求改成**跟随 App 主题**
//     （用户三次强调：浅色玻璃压深色底 ⇒ 不通透 ⇒ 「不像一块大玻璃」）⭐⭐⭐
//   ⇒ 真正要钉的是「**不强制浅色**」（跟随系统 ⇒ 深色 App 下就是深色玻璃）⭐⭐⭐⭐⭐
ok(!/preferredColorScheme\(\.light\)/.test(login),
   '⭐⭐⭐⭐⭐ 登录页**不强制浅色**（★ 柴阅的玻璃是动态色 ⇒ 浅色玻璃压深色底就不通透）');
const bordered = (login.match(/buttonStyle\(\.bordered\)/g) || []).length;
ok(bordered === 0, '登录页不该还有 .buttonStyle(.bordered)（那是描边实心，不是玻璃；实际 ' + bordered + ' 处）');
ok(!/PageBackdrop\(\)/.test(login),
   '⭐ 登录页不用轻阅的 PageBackdrop（⇒ 柴阅的 sheet 是直接呈现，不加背景）');
ok(/func glassField\(\)/.test(login), '有玻璃输入框');
ok(login.indexOf('Color.white.opacity(0.55), in: .rect(cornerRadius: 12)') < 0,
   '登录页不再有「半透明白背景」（已换成柴阅玻璃色）');

console.log('');
console.log((fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
